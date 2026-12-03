import XCTest
@testable import SwipeCore

final class SwipeCoreTests: XCTestCase {
    static let lexicon = try! Lexicon.bundled()
    static let layout = KeyboardLayout.qwerty(keyWidth: 39)
    static let decoder = SwipeDecoder(lexicon: lexicon, layout: layout)

    private func cleanTrace(_ word: String) -> [Point] {
        let letters = word.compactMap { KeyboardLayout.index(of: $0).map(UInt8.init) }
        let ideal = Self.decoder.idealPath(for: letters)!
        return ideal.map { Point(x: $0.x * Self.layout.keyWidth, y: $0.y * Self.layout.keyWidth) }
    }

    func testLexiconLoads() {
        XCTAssertGreaterThan(Self.lexicon.entries.count, 40_000)
        XCTAssertEqual(Self.lexicon.entries.first?.word, "the")
        XCTAssertTrue(Self.lexicon.contains("Hello"))
        XCTAssertFalse(Self.lexicon.contains("qzxv"))
    }

    func testPronounIsCapitalized() {
        XCTAssertTrue(Self.lexicon.entries.contains { $0.word == "I'm" })
        XCTAssertFalse(Self.lexicon.entries.contains { $0.word == "i" })
    }

    func testResampleIsEvenlySpaced() {
        let path = [Point(x: 0, y: 0), Point(x: 10, y: 0), Point(x: 10, y: 10)]
        let out = PathMath.resample(path, count: 21)
        XCTAssertEqual(out.count, 21)
        XCTAssertEqual(out[10].x, 10, accuracy: 0.01)
        XCTAssertEqual(out[10].y, 0, accuracy: 0.01)
        XCTAssertEqual(out[20].y, 10, accuracy: 0.01)
    }

    func testCleanTracesDecode() {
        for word in ["hello", "world", "keyboard", "people", "because", "through", "don't", "tomorrow"] {
            let top = Self.decoder.decode(path: cleanTrace(word), limit: 3).map(\.word)
            XCTAssertEqual(top.first, word, "\(word) decoded as \(top)")
        }
    }

    func testEmptyAndTinyGesturesReturnNothing() {
        XCTAssertTrue(Self.decoder.decode(path: []).isEmpty)
        XCTAssertTrue(Self.decoder.decode(path: [Point(x: 5, y: 5), Point(x: 6, y: 5)]).isEmpty)
    }

    func testBoostChangesRanking() {
        // p, o, i, u, t share a row, so "pit", "put" and "pot" are the same
        // straight line; only frequency or a boost can separate them.
        let trace = cleanTrace("pit")
        let plain = Self.decoder.decode(path: trace, limit: 4).map(\.word)
        XCTAssertTrue(plain.contains("pit"))
        XCTAssertGreaterThan(plain.count, 1)
        let runnerUp = plain[1]
        let boosted = Self.decoder.decode(path: trace, limit: 4) { $0 == runnerUp ? 50 : 0 }.map(\.word)
        XCTAssertEqual(boosted.first, runnerUp)
    }

    func testCustomWordsAreSwipeable() {
        let lexicon = Self.lexicon.adding(words: ["Zyxomma", "Kubernetes"])
        let decoder = SwipeDecoder(lexicon: lexicon, layout: Self.layout)
        let letters = "zyxomma".compactMap { KeyboardLayout.index(of: $0).map(UInt8.init) }
        let trace = decoder.idealPath(for: letters)!.map { Point(x: $0.x * 39, y: $0.y * 39) }
        XCTAssertEqual(decoder.decode(path: trace).first?.word, "Zyxomma")
    }

    func testCompletions() {
        let out = Self.lexicon.completions(prefix: "keyb", limit: 3)
        XCTAssertEqual(out.first, "keyboard")
    }

    func testTapCorrection() {
        let taps = TapDecoder(lexicon: Self.lexicon, layout: Self.layout)
        // "hwllo": the second tap landed on w instead of e.
        let points = "hwllo".map { ch -> Point in
            let c = Self.layout.centers[KeyboardLayout.index(of: ch)!]!
            return Point(x: c.x * 39, y: c.y * 39)
        }
        XCTAssertEqual(taps.correction(typed: "hwllo", taps: points), "hello")
        XCTAssertNil(taps.correction(typed: "hello", taps: points))
    }

    /// Accuracy on noisy synthetic traces of the most common words.
    func testSimulatedAccuracy() {
        var simulator = GestureSimulator(seed: 42)
        var top1 = 0, top3 = 0, total = 0
        let clock = Date()
        for entry in Self.lexicon.entries.prefix(3000) where entry.letters.count >= 2 {
            guard let ideal = Self.decoder.idealPath(for: entry.letters), PathMath.length(ideal) > 0.01 else { continue }
            let trace = simulator.trace(ideal: ideal, layout: Self.layout)
            let words = Self.decoder.decode(path: trace, limit: 3).map(\.word)
            total += 1
            if words.first == entry.word { top1 += 1 }
            if words.contains(entry.word) { top3 += 1 }
        }
        let ms = Date().timeIntervalSince(clock) * 1000 / Double(total)
        print("SIM words=\(total) top1=\(Double(top1) / Double(total)) top3=\(Double(top3) / Double(total)) msPerDecode=\(ms) templates=\(Self.decoder.templateCount)")
        XCTAssertGreaterThan(Double(top1) / Double(total), 0.85)
        XCTAssertGreaterThan(Double(top3) / Double(total), 0.95)
    }

    func testTemplateBuildTime() {
        let clock = Date()
        let decoder = SwipeDecoder(lexicon: Self.lexicon, layout: .qwerty(keyWidth: 60))
        print("BUILD ms=\(Date().timeIntervalSince(clock) * 1000) templates=\(decoder.templateCount)")
    }
}
