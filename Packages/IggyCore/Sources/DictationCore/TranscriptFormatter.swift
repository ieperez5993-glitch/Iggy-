import Foundation

/// Rule-based clean-up applied to every transcript, with or without AI
/// polishing: voice commands, filler removal, the personal dictionary,
/// snippets, spacing and capitalization. Runs offline.
public enum TranscriptFormatter {
    public static func format(_ raw: String, settings: DictationSettings) -> String {
        var text = raw.replacingOccurrences(of: "\r", with: "")
        text = collapseSpaces(text).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return "" }

        if settings.voiceCommands {
            text = applyScratchThat(text)
            text = replace(text, pattern: #"[,.]?\s*\bnew paragraph\b[,.]?\s*"#, with: "\n\n")
            text = replace(text, pattern: #"[,.]?\s*\bnew line\b[,.]?\s*"#, with: "\n")
        }
        if settings.removeFillers {
            text = removeFillers(text)
        }
        for snippet in settings.snippets where !snippet.trigger.trimmingCharacters(in: .whitespaces).isEmpty {
            text = replacePhrase(text, phrase: snippet.trigger, with: snippet.expansion, absorbPeriod: true)
        }
        for entry in settings.dictionary where !entry.written.isEmpty {
            let heard = entry.heard.trimmingCharacters(in: .whitespaces)
            // An entry with nothing in "heard" still fixes the casing of its own spelling.
            text = replacePhrase(text, phrase: heard.isEmpty ? entry.written : heard, with: entry.written, absorbPeriod: false)
        }
        return tidy(text)
    }

    // MARK: - Steps

    /// "scratch that" deletes the sentence being spoken, back to the previous
    /// sentence end.
    static func applyScratchThat(_ text: String) -> String {
        var result = text
        while let range = result.range(of: #"[,.!?]?\s*\bscratch that\b[,.!?]?"#,
                                       options: [.regularExpression, .caseInsensitive]) {
            let before = result[result.startIndex..<range.lowerBound]
            let cut = before.lastIndex(where: { ".!?\n".contains($0) }).map { before.index(after: $0) } ?? before.startIndex
            result.replaceSubrange(cut..<range.upperBound, with: "")
        }
        return result
    }

    static func removeFillers(_ text: String) -> String {
        // A filler, an optional comma after it, and the space before it.
        var result = replace(text, pattern: #"(^|[ \t])(?:u+m+|u+h+|e+r+m*|u+h+m+|h+m+)\b[,]?"#, with: "$1")
        result = replace(result, pattern: #"[ \t]+,"#, with: ",")
        return replace(result, pattern: #",\s*,"#, with: ",")
    }

    static func tidy(_ text: String) -> String {
        var result = collapseSpaces(text)
        result = replace(result, pattern: #"[ \t]*\n[ \t]*"#, with: "\n")
        result = replace(result, pattern: #"\n{3,}"#, with: "\n\n")
        result = replace(result, pattern: #"[ \t]+([,.!?;:])"#, with: "$1")
        result = replace(result, pattern: #"(^|\n)[,;:]\s*"#, with: "$1")
        result = result.trimmingCharacters(in: .whitespacesAndNewlines)
        return capitalizeSentences(result)
    }

    static func capitalizeSentences(_ text: String) -> String {
        var result = ""
        result.reserveCapacity(text.count)
        var capitalizeNext = true
        var previous: Character = "\n"
        for character in text {
            if capitalizeNext, character.isLetter {
                result.append(contentsOf: String(character).uppercased())
                capitalizeNext = false
            } else {
                result.append(character)
                if character.isNumber { capitalizeNext = false }
            }
            if character == "\n" {
                capitalizeNext = true
            } else if character == " ", ".!?".contains(previous) {
                capitalizeNext = true
            }
            previous = character
        }
        return result
    }

    // MARK: - Helpers

    private static func collapseSpaces(_ text: String) -> String {
        replace(text, pattern: #"[ \t]{2,}"#, with: " ")
    }

    private static func replace(_ text: String, pattern: String, with template: String) -> String {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return text }
        let range = NSRange(text.startIndex..., in: text)
        return regex.stringByReplacingMatches(in: text, range: range, withTemplate: template)
    }

    /// Whole-phrase, case-insensitive replacement with literal replacement text.
    private static func replacePhrase(_ text: String, phrase: String, with replacement: String, absorbPeriod: Bool) -> String {
        let words = phrase.split(whereSeparator: { $0 == " " }).map { NSRegularExpression.escapedPattern(for: String($0)) }
        guard !words.isEmpty else { return text }
        var pattern = #"(?<![\p{L}\p{N}])"# + words.joined(separator: #"\s+"#) + #"(?![\p{L}\p{N}])"#
        // Recognizers often end a spoken trigger with a full stop.
        if absorbPeriod, let last = replacement.last, ".!?\n".contains(last) { pattern += #"\.?"# }
        return replace(text, pattern: pattern, with: NSRegularExpression.escapedTemplate(for: replacement))
    }
}
