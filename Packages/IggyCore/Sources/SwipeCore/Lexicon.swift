import Foundation

/// A frequency-ranked word list.
public struct Lexicon: Sendable {
    public struct Entry: Sendable {
        /// What gets inserted, e.g. "don't" or "I'm".
        public let word: String
        /// Letters a...z as 0...25, with apostrophes and other marks removed.
        public let letters: [UInt8]
        /// Natural log of the word's probability.
        public let logProbability: Float
    }

    /// Sorted most frequent first.
    public private(set) var entries: [Entry]
    private var known: Set<String>

    /// Parses lines of `word<TAB>zipf`, where zipf is log10 of occurrences per
    /// billion words.
    public init(text: String) {
        var entries: [Entry] = []
        var known = Set<String>()
        for line in text.split(separator: "\n") {
            let parts = line.split(separator: "\t")
            guard parts.count == 2, let zipf = Float(parts[1]) else { continue }
            let raw = String(parts[0])
            guard let entry = Lexicon.makeEntry(raw, zipf: zipf) else { continue }
            entries.append(entry)
            known.insert(raw.lowercased())
        }
        entries.sort { $0.logProbability > $1.logProbability }
        self.entries = entries
        self.known = known
    }

    /// The English list bundled with the package.
    public static func bundled() throws -> Lexicon {
        guard let url = Bundle.module.url(forResource: "en_words", withExtension: "txt") else {
            throw CocoaError(.fileNoSuchFile)
        }
        return Lexicon(text: try String(contentsOf: url, encoding: .utf8))
    }

    /// Returns a copy that also knows the given words (names, jargon) with a
    /// moderate prior. Words already present are left alone.
    public func adding(words: [String], zipf: Float = 4.5) -> Lexicon {
        var copy = self
        for word in words {
            let trimmed = word.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty, !trimmed.contains(" "), !copy.known.contains(trimmed.lowercased()),
                  let entry = Lexicon.makeEntry(trimmed, zipf: zipf, preserveCase: true) else { continue }
            copy.entries.append(entry)
            copy.known.insert(trimmed.lowercased())
        }
        copy.entries.sort { $0.logProbability > $1.logProbability }
        return copy
    }

    public func contains(_ word: String) -> Bool {
        known.contains(word.lowercased())
    }

    /// Most frequent words starting with `prefix` (case-insensitive).
    public func completions(prefix: String, limit: Int) -> [String] {
        let needle = prefix.lowercased()
        guard !needle.isEmpty, limit > 0 else { return [] }
        var result: [String] = []
        for entry in entries where entry.word.count > needle.count && entry.word.lowercased().hasPrefix(needle) {
            result.append(entry.word)
            if result.count == limit { break }
        }
        return result
    }

    private static func makeEntry(_ raw: String, zipf: Float, preserveCase: Bool = false) -> Entry? {
        var letters: [UInt8] = []
        for character in raw {
            if let index = KeyboardLayout.index(of: character) {
                letters.append(UInt8(index))
            } else if character != "'" && character != "\u{2019}" && character != "-" {
                return nil
            }
        }
        guard !letters.isEmpty else { return nil }
        let word = preserveCase ? raw : displayForm(raw)
        return Entry(word: word, letters: letters, logProbability: (zipf - 9) * 2.302585)
    }

    /// The source list is lowercase; restore the pronoun "I".
    static func displayForm(_ word: String) -> String {
        if word == "i" { return "I" }
        if word.hasPrefix("i'") { return "I" + word.dropFirst() }
        return word
    }
}
