import Foundation

/// A decoded word and its score (higher is better; only comparable within one
/// decode call).
public struct Candidate: Equatable, Sendable {
    public let word: String
    public let score: Float
}

/// Turns a finger trace across the letter keys into ranked words.
///
/// Each word has an ideal trace: the polyline through its letters' key
/// centres. A gesture is compared with those traces on two channels (where it
/// went, and what shape it drew) and the result is combined with how common the
/// word is.
public final class SwipeDecoder: @unchecked Sendable {
    public struct Config: Sendable {
        /// Points each trace is resampled to.
        public var sampleCount = 24
        /// Tolerance, in key widths, for the trace's position.
        public var locationSigma: Float = 0.4
        /// Tolerance for the size-normalized shape.
        public var shapeSigma: Float = 0.18
        /// Weight of the word-frequency prior.
        public var frequencyWeight: Float = 0.25
        /// Tolerance, in key widths, for where the finger went down and came
        /// up relative to the word's first and last letters.
        public var endpointSigma: Float = 0.7
        /// How far, in key widths, the first and last letter may be from where
        /// the finger went down and came up.
        public var endpointRadius: Float = 1.35

        public init() {}
    }

    public let layout: KeyboardLayout
    /// Scoring weights. `sampleCount` is fixed once the decoder is built.
    public var config: Config
    private let n: Int
    private let lexicon: Lexicon

    // One row per swipeable word; rows are `sampleCount * 2` floats (x, y).
    private var templates: [Float] = []
    private var templateLengths: [Float] = []
    private var templateEntries: [Int32] = []
    // Template rows indexed by first letter * 26 + last letter.
    private var buckets: [[Int32]] = Array(repeating: [], count: 26 * 26)

    public init(lexicon: Lexicon, layout: KeyboardLayout, config: Config = Config()) {
        self.lexicon = lexicon
        self.layout = layout
        self.config = config
        self.n = config.sampleCount
        buildTemplates()
    }

    /// Number of words that can be swiped on this layout.
    public var templateCount: Int { templateEntries.count }

    /// The ideal trace for a word in key-width units, or nil if the layout
    /// lacks one of its letters.
    public func idealPath(for letters: [UInt8]) -> [Point]? {
        var path: [Point] = []
        path.reserveCapacity(letters.count)
        for letter in letters {
            guard let center = layout.centers[Int(letter)] else { return nil }
            path.append(center)
        }
        return path
    }

    private func buildTemplates() {
        templates.reserveCapacity(lexicon.entries.count * n * 2)
        for (entryIndex, entry) in lexicon.entries.enumerated() {
            guard entry.letters.count >= 2, let path = idealPath(for: entry.letters) else { continue }
            let length = PathMath.length(path)
            guard length > 0.01 else { continue } // e.g. "mm": a tap, not a swipe
            let row = Int32(templateEntries.count)
            for point in PathMath.resample(path, count: n) {
                templates.append(point.x)
                templates.append(point.y)
            }
            templateLengths.append(length)
            templateEntries.append(Int32(entryIndex))
            buckets[Int(entry.letters[0]) * 26 + Int(entry.letters[entry.letters.count - 1])].append(row)
        }
    }

    /// Decodes a gesture.
    /// - Parameters:
    ///   - path: touch points in the same coordinates the layout was built from.
    ///   - limit: maximum candidates returned.
    ///   - boost: optional per-word bonus added to the score, e.g. from words
    ///     the user picks often.
    public func decode(path: [Point], limit: Int = 4, boost: ((String) -> Float)? = nil) -> [Candidate] {
        guard path.count >= 2, limit > 0 else { return [] }
        let normalized = path.map(layout.normalize)
        let gestureLength = PathMath.length(normalized)
        guard gestureLength > 0.3 else { return [] }
        let gesture = PathMath.resample(normalized, count: n)
        let gestureShape = PathMath.normalizedShape(gesture)

        let starts = layout.keys(near: normalized[0], radius: config.endpointRadius)
        let ends = layout.keys(near: normalized[normalized.count - 1], radius: config.endpointRadius)
        let locationCutoff = config.locationSigma * 3.5

        var scored: [Candidate] = []
        var row = [Point](repeating: Point(x: 0, y: 0), count: n)
        templates.withUnsafeBufferPointer { table in
            for start in starts {
                for end in ends {
                    for template in buckets[start * 26 + end] {
                        let length = templateLengths[Int(template)]
                        if length > gestureLength * 1.9 + 1.5 || length < gestureLength * 0.4 - 1.5 { continue }

                        let base = Int(template) * n * 2
                        var locationSum: Float = 0
                        for i in 0..<n {
                            let point = Point(x: table[base + i * 2], y: table[base + i * 2 + 1])
                            row[i] = point
                            locationSum += point.distance(to: gesture[i])
                        }
                        let location = locationSum / Float(n)
                        if location > locationCutoff { continue }

                        let shapeRow = PathMath.normalizedShape(row)
                        var shapeSum: Float = 0
                        for i in 0..<n { shapeSum += shapeRow[i].distance(to: gestureShape[i]) }
                        let shape = shapeSum / Float(n)

                        let entry = lexicon.entries[Int(templateEntries[Int(template)])]
                        let l = location / config.locationSigma
                        let s = shape / config.shapeSigma
                        let startError = row[0].distance(to: gesture[0]) / config.endpointSigma
                        let endError = row[n - 1].distance(to: gesture[n - 1]) / config.endpointSigma
                        var score = -0.5 * (l * l + s * s + startError * startError + endError * endError)
                            + config.frequencyWeight * entry.logProbability
                        if let boost { score += boost(entry.word) }
                        scored.append(Candidate(word: entry.word, score: score))
                    }
                }
            }
        }

        scored.sort { $0.score > $1.score }
        var seen = Set<String>()
        var result: [Candidate] = []
        for candidate in scored where seen.insert(candidate.word).inserted {
            result.append(candidate)
            if result.count == limit { break }
        }
        return result
    }
}
