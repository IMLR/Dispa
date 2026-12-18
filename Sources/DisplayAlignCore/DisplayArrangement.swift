import CoreGraphics

/// Two displays that share an edge in the macOS layout. The reference is the
/// one closer to the built-in display, so a chain is aligned outwards from the Mac.
public struct DisplayPair: Identifiable, Equatable, Sendable {
    public let reference: DisplayInfo
    public let target: DisplayInfo
    public var id: String { "\(reference.id)-\(target.id)" }
}

public enum DisplayArrangement {
    public static func touching(_ a: CGRect, _ b: CGRect) -> Bool {
        let sideBySide = (a.maxX == b.minX || b.maxX == a.minX) && min(a.maxY, b.maxY) > max(a.minY, b.minY)
        let stacked = (a.maxY == b.minY || b.maxY == a.minY) && min(a.maxX, b.maxX) > max(a.minX, b.minX)
        return sideBySide || stacked
    }

    public static func pairs(in displays: [DisplayInfo]) -> [DisplayPair] {
        let root = displays.first(where: \.isBuiltIn) ?? displays.first(where: \.isMain)
        var distance: [UInt32: Int] = root.map { [$0.id: 0] } ?? [:]
        var queue = root.map { [$0] } ?? []
        while !queue.isEmpty {
            let current = queue.removeFirst()
            for next in displays where distance[next.id] == nil && touching(current.bounds, next.bounds) {
                distance[next.id] = distance[current.id]! + 1
                queue.append(next)
            }
        }
        var result: [DisplayPair] = []
        for (i, a) in displays.enumerated() {
            for b in displays[(i + 1)...] where touching(a.bounds, b.bounds) {
                let aFirst = distance[a.id, default: .max] <= distance[b.id, default: .max]
                result.append(aFirst ? DisplayPair(reference: a, target: b) : DisplayPair(reference: b, target: a))
            }
        }
        return result.sorted { distance[$0.target.id, default: .max] < distance[$1.target.id, default: .max] }
    }

    /// Displays still connected to `start` once the seam between `start` and
    /// `other` is ignored. Nil when they are also joined through another display.
    static func side(of start: DisplayInfo, awayFrom other: DisplayInfo, in displays: [DisplayInfo]) -> Set<UInt32>? {
        var seen: Set<UInt32> = [start.id]
        var queue = [start]
        while !queue.isEmpty {
            let current = queue.removeFirst()
            for next in displays where !seen.contains(next.id) && touching(current.bounds, next.bounds) {
                if current.id == start.id && next.id == other.id { continue }
                if next.id == other.id { return nil }
                seen.insert(next.id)
                queue.append(next)
            }
        }
        return seen
    }

    /// New origins for the displays that must move so `alignment` holds. The
    /// side without the main display shifts as one piece, which keeps every
    /// other seam where the user left it and the main display at (0, 0).
    public static func moves(for alignment: VisualAlignment, in displays: [DisplayInfo]) -> [UInt32: CGPoint] {
        let reference = alignment.reference, target = alignment.target
        let relative = alignment.relativeOrigin
        let dx = reference.bounds.minX + relative.x - target.bounds.minX
        let dy = reference.bounds.minY + relative.y - target.bounds.minY
        guard dx != 0 || dy != 0 else { return [:] }

        let far = side(of: target, awayFrom: reference, in: displays)
        let mainOnFar = displays.contains { $0.isMain && (far?.contains($0.id) ?? ($0.id == target.id)) }
        let group: Set<UInt32>
        if let far {
            group = mainOnFar ? Set(displays.map(\.id)).subtracting(far) : far
        } else {
            group = mainOnFar ? [reference.id] : [target.id]
        }
        let sign: CGFloat = mainOnFar ? -1 : 1
        var result: [UInt32: CGPoint] = [:]
        for display in displays where group.contains(display.id) {
            result[display.id] = CGPoint(x: display.bounds.minX + sign * dx, y: display.bounds.minY + sign * dy)
        }
        return result
    }
}
