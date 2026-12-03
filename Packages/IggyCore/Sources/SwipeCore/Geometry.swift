import Foundation

/// A 2D point. Float keeps the template table small enough for a keyboard
/// extension's memory budget.
public struct Point: Equatable, Sendable {
    public var x: Float
    public var y: Float

    public init(x: Float, y: Float) {
        self.x = x
        self.y = y
    }

    @inlinable
    public func distance(to other: Point) -> Float {
        let dx = x - other.x
        let dy = y - other.y
        return (dx * dx + dy * dy).squareRoot()
    }
}

enum PathMath {
    static func length(_ path: [Point]) -> Float {
        guard path.count > 1 else { return 0 }
        var total: Float = 0
        for i in 1..<path.count { total += path[i - 1].distance(to: path[i]) }
        return total
    }

    /// Resamples a polyline to `count` points spaced evenly along its length.
    static func resample(_ path: [Point], count: Int) -> [Point] {
        guard let first = path.first else { return [] }
        let total = length(path)
        guard total > 0, count > 1 else { return Array(repeating: first, count: count) }

        let step = total / Float(count - 1)
        var result: [Point] = [first]
        result.reserveCapacity(count)
        var carried: Float = 0
        var previous = first
        var index = 1
        while index < path.count, result.count < count {
            let current = path[index]
            let segment = previous.distance(to: current)
            if segment > 0, carried + segment >= step {
                let t = (step - carried) / segment
                let point = Point(x: previous.x + t * (current.x - previous.x),
                                  y: previous.y + t * (current.y - previous.y))
                result.append(point)
                previous = point
                carried = 0
            } else {
                carried += segment
                previous = current
                index += 1
            }
        }
        while result.count < count { result.append(path[path.count - 1]) }
        return result
    }

    /// Translates to the centroid and scales by the larger bounding-box side,
    /// so two paths can be compared by shape alone.
    static func normalizedShape(_ path: [Point]) -> [Point] {
        guard !path.isEmpty else { return [] }
        var minX = Float.greatestFiniteMagnitude, maxX = -Float.greatestFiniteMagnitude
        var minY = Float.greatestFiniteMagnitude, maxY = -Float.greatestFiniteMagnitude
        var sumX: Float = 0, sumY: Float = 0
        for p in path {
            minX = min(minX, p.x); maxX = max(maxX, p.x)
            minY = min(minY, p.y); maxY = max(maxY, p.y)
            sumX += p.x; sumY += p.y
        }
        let cx = sumX / Float(path.count), cy = sumY / Float(path.count)
        let scale = max(max(maxX - minX, maxY - minY), 0.5)
        return path.map { Point(x: ($0.x - cx) / scale, y: ($0.y - cy) / scale) }
    }
}
