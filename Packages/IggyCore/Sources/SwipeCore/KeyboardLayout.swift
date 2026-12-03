import Foundation

/// Letter-key centres, stored in key-width units so decoding is independent of
/// screen size and orientation.
public struct KeyboardLayout: Sendable, Equatable {
    /// Index 0...25 for a...z. `nil` if the layout has no key for that letter.
    public let centers: [Point?]
    /// Width of one letter key in the caller's coordinate space (points).
    public let keyWidth: Float

    /// - Parameters:
    ///   - centersInPoints: centre of each letter key in view coordinates.
    ///   - keyWidth: width of a letter key in the same coordinates.
    public init(centersInPoints: [Character: Point], keyWidth: Float) {
        var table = [Point?](repeating: nil, count: 26)
        let width = max(keyWidth, 0.0001)
        for (character, point) in centersInPoints {
            guard let index = KeyboardLayout.index(of: character) else { continue }
            table[index] = Point(x: point.x / width, y: point.y / width)
        }
        self.centers = table
        self.keyWidth = width
    }

    /// Standard QWERTY geometry. `rowHeightRatio` is row pitch / key pitch.
    public static func qwerty(keyWidth: Float = 1, rowHeightRatio: Float = 1.4) -> KeyboardLayout {
        let rows: [(String, Float)] = [("qwertyuiop", 0), ("asdfghjkl", 0.5), ("zxcvbnm", 1.5)]
        var centers: [Character: Point] = [:]
        for (rowIndex, row) in rows.enumerated() {
            for (column, character) in row.0.enumerated() {
                centers[character] = Point(x: (Float(column) + row.1 + 0.5) * keyWidth,
                                           y: (Float(rowIndex) + 0.5) * rowHeightRatio * keyWidth)
            }
        }
        return KeyboardLayout(centersInPoints: centers, keyWidth: keyWidth)
    }

    public static func index(of character: Character) -> Int? {
        guard let ascii = character.asciiValue else { return nil }
        switch ascii {
        case 97...122: return Int(ascii - 97)
        case 65...90: return Int(ascii - 65)
        default: return nil
        }
    }

    /// Converts a point from view coordinates into key-width units.
    public func normalize(_ point: Point) -> Point {
        Point(x: point.x / keyWidth, y: point.y / keyWidth)
    }

    /// Letter indices whose keys lie within `radius` key widths of `point`
    /// (already normalized). Always includes the nearest key.
    func keys(near point: Point, radius: Float) -> [Int] {
        var result: [Int] = []
        var nearest = -1
        var nearestDistance = Float.greatestFiniteMagnitude
        for (index, center) in centers.enumerated() {
            guard let center else { continue }
            let d = center.distance(to: point)
            if d <= radius { result.append(index) }
            if d < nearestDistance { nearestDistance = d; nearest = index }
        }
        if result.isEmpty, nearest >= 0 { result.append(nearest) }
        return result
    }
}
