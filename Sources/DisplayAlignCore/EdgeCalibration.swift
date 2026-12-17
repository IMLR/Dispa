import Foundation

/// All hit testing uses target-local logical points, with the origin at the
/// top left. The current macOS arrangement is deliberately not an input.
public struct EdgeCalibration: Equatable, Sendable {
    public enum Hit: Equatable, Sendable {
        case outside, corner
        case edge(AlignmentSpec)
    }

    public let size: CGSize
    public private(set) var referenceAnchor: CGFloat = 0.5
    public private(set) var pointer: CGPoint?
    private var pressedAt: CGPoint?

    public init(size: CGSize) {
        self.size = size
    }

    public var band: CGFloat { min(96, min(size.width, size.height) * 0.09) }

    public var hit: Hit {
        guard let p = pointer, p.x.isFinite, p.y.isFinite, size.width > 0, size.height > 0,
              (0...size.width).contains(p.x), (0...size.height).contains(p.y) else { return .outside }
        let side = min(p.x, size.width - p.x) <= band
        let end = min(p.y, size.height - p.y) <= band
        if side && end { return .corner }
        guard side || end else { return .outside }
        // Clicking the left edge of the external panel means it is on the right.
        let edge: RelativeEdge = side ? (p.x < size.width / 2 ? .right : .left)
                                      : (p.y < size.height / 2 ? .bottom : .top)
        return .edge(AlignmentSpec(edge: edge, referenceAnchor: referenceAnchor,
                                   targetAnchor: side ? p.y / size.height : p.x / size.width))
    }

    public mutating func hover(_ position: CGPoint?) {
        pointer = position
        if let down = pressedAt {
            guard let position, hypot(down.x - position.x, down.y - position.y) <= 5,
                  case .edge = hit else { pressedAt = nil; return }
        }
    }

    public mutating func press(at point: CGPoint) {
        hover(point)
        pressedAt = nil
        if case .edge = hit { pressedAt = point }
    }

    public mutating func release(at point: CGPoint) -> Bool {
        hover(point)
        defer { pressedAt = nil }
        guard let down = pressedAt, case .edge(let release) = hit else { return false }
        // Use the intended down position, not small motion during a click.
        pointer = down
        guard case .edge(let start) = hit, start.edge == release.edge else {
            pointer = point
            return false
        }
        return true
    }

    public mutating func moveReference(steps: Int) {
        pressedAt = nil
        let tick = Int((referenceAnchor * 20).rounded())
        referenceAnchor = CGFloat(min(19, max(1, tick + min(20, max(-20, steps))))) / 20
    }

    public mutating func centerReference() {
        pressedAt = nil
        referenceAnchor = 0.5
    }

    /// Fractions are invariant to logical resolution changes. Refuse a layout
    /// if the system's minimum shared edge would silently move the chosen line.
    public static func canApply(_ spec: AlignmentSpec, reference: DisplayInfo, target: DisplayInfo) -> Bool {
        guard reference.isBuiltIn, !target.isBuiltIn, reference.id != target.id,
              !reference.isSimulated, !target.isSimulated, reference.isMain != target.isMain,
              (0...1).contains(spec.referenceAnchor), (0...1).contains(spec.targetAnchor),
              [reference, target].allSatisfy({ $0.bounds.width > 0 && $0.bounds.height > 0 }) else { return false }
        let pair = VisualAlignment(reference: reference, target: target, spec: spec)
        let points = pair.positions
        let offset = spec.edge.isHorizontalArrangement
            ? points.target.y - points.reference.y : points.target.x - points.reference.x
        return offset == pair.offset
    }
}
