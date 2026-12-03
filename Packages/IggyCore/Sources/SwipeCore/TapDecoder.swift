import Foundation

/// Spatial autocorrect for tapped words: scores words by how close each tap
/// landed to the word's letters, combined with word frequency.
public struct TapDecoder: Sendable {
    public let layout: KeyboardLayout
    private let lexicon: Lexicon
    private let sigma: Float
    private let frequencyWeight: Float
    private let maxKeyDistance: Float
    private var byLength: [Int: [Int32]] = [:]

    public init(lexicon: Lexicon, layout: KeyboardLayout,
                sigma: Float = 0.5, frequencyWeight: Float = 0.25, maxKeyDistance: Float = 1.5) {
        self.lexicon = lexicon
        self.layout = layout
        self.sigma = sigma
        self.frequencyWeight = frequencyWeight
        self.maxKeyDistance = maxKeyDistance
        for (index, entry) in lexicon.entries.enumerated() {
            byLength[entry.letters.count, default: []].append(Int32(index))
        }
    }

    /// Words with one letter per tap, best first.
    public func candidates(taps: [Point], limit: Int = 3) -> [Candidate] {
        guard !taps.isEmpty, limit > 0, let pool = byLength[taps.count] else { return [] }
        let normalized = taps.map(layout.normalize)
        var scored: [Candidate] = []
        candidateLoop: for index in pool {
            let entry = lexicon.entries[Int(index)]
            var sum: Float = 0
            for (i, letter) in entry.letters.enumerated() {
                guard let center = layout.centers[Int(letter)] else { continue candidateLoop }
                let d = center.distance(to: normalized[i])
                if d > maxKeyDistance { continue candidateLoop }
                sum += d * d
            }
            let score = -sum / (2 * sigma * sigma) + frequencyWeight * entry.logProbability
            scored.append(Candidate(word: entry.word, score: score))
        }
        scored.sort { $0.score > $1.score }
        return Array(scored.prefix(limit))
    }

    /// A replacement for `typed`, or nil if it is already a known word or
    /// nothing plausible was found.
    public func correction(typed: String, taps: [Point]) -> String? {
        let letterCount = typed.filter { KeyboardLayout.index(of: $0) != nil }.count
        guard typed.count >= 2, letterCount == typed.count, taps.count == typed.count,
              !lexicon.contains(typed) else { return nil }
        return candidates(taps: taps, limit: 1).first?.word
    }
}
