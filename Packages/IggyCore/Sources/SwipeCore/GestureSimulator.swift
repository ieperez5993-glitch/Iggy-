import Foundation

/// Produces synthetic finger traces for a word: sloppy aim at each key, cut
/// corners, and jitter. Used to measure decoder accuracy without a device.
public struct GestureSimulator {
    /// Standard deviation, in key widths, of the aim error at each letter.
    public var aimSigma: Float
    /// Sample-to-sample noise in key widths.
    public var jitter: Float
    /// Width of the smoothing window, in samples. Larger cuts corners more.
    public var smoothing: Int
    private var state: UInt64

    public init(seed: UInt64, aimSigma: Float = 0.22, jitter: Float = 0.03, smoothing: Int = 9) {
        self.state = seed
        self.aimSigma = aimSigma
        self.jitter = jitter
        self.smoothing = smoothing
    }

    private mutating func nextUniform() -> Float {
        state &+= 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        z ^= z >> 31
        return Float(z >> 40) / Float(1 << 24)
    }

    private mutating func nextGaussian() -> Float {
        let u1 = max(nextUniform(), 1e-7), u2 = nextUniform()
        return (-2 * Float(log(Double(u1)))).squareRoot() * Float(cos(Double(2 * Float.pi * u2)))
    }

    /// - Parameter ideal: key centres for the word, in key-width units.
    /// - Returns: a trace in the layout's point coordinates.
    public mutating func trace(ideal: [Point], layout: KeyboardLayout) -> [Point] {
        let waypoints = ideal.map {
            Point(x: $0.x + nextGaussian() * aimSigma, y: $0.y + nextGaussian() * aimSigma)
        }
        var dense: [Point] = []
        for i in 1..<waypoints.count {
            let a = waypoints[i - 1], b = waypoints[i]
            let steps = max(2, Int(a.distance(to: b) * 8))
            for s in 0..<steps {
                let t = Float(s) / Float(steps)
                dense.append(Point(x: a.x + t * (b.x - a.x), y: a.y + t * (b.y - a.y)))
            }
        }
        dense.append(waypoints[waypoints.count - 1])

        var smooth: [Point] = []
        let half = smoothing / 2
        for i in dense.indices {
            let lo = max(0, i - half), hi = min(dense.count - 1, i + half)
            var x: Float = 0, y: Float = 0
            for j in lo...hi { x += dense[j].x; y += dense[j].y }
            let count = Float(hi - lo + 1)
            smooth.append(Point(x: (x / count + nextGaussian() * jitter) * layout.keyWidth,
                                y: (y / count + nextGaussian() * jitter) * layout.keyWidth))
        }
        return smooth
    }
}
