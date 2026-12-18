import Foundation

/// One degree of freedom along a shared edge. The two local guide positions
/// encode a single desktop offset, regardless of which display is primary.
public struct VisualAlignment {
    public let reference: DisplayInfo
    public let target: DisplayInfo
    public let spec: AlignmentSpec

    public init(reference: DisplayInfo, target: DisplayInfo, spec: AlignmentSpec) {
        self.reference = reference
        self.target = target
        self.spec = spec
    }

    private var vertical: Bool { spec.edge.isHorizontalArrangement }
    public var referenceSpan: CGFloat { vertical ? reference.bounds.height : reference.bounds.width }
    public var targetSpan: CGFloat { vertical ? target.bounds.height : target.bounds.width }
    public var offset: CGFloat {
        (referenceSpan * spec.referenceAnchor - targetSpan * spec.targetAnchor).rounded()
    }

    /// Preserve the reference line when possible. When the moving line reaches
    /// an end, shift the reference instead, so a short screen never traps it.
    public func settingOffset(_ requested: CGFloat) -> AlignmentSpec {
        let shared = min(64, min(referenceSpan, targetSpan) / 2)
        let value = min(referenceSpan - shared, max(shared - targetSpan, requested.rounded()))
        let low = max(0, value)
        let high = min(referenceSpan, targetSpan + value)
        let anchor = min(high, max(low, spec.referenceAnchor * referenceSpan))
        return AlignmentSpec(edge: spec.edge, referenceAnchor: anchor / referenceSpan,
                             targetAnchor: (anchor - value) / targetSpan)
    }

    /// Positive motion moves the target guide down/right, so its desktop
    /// origin moves up/left by the same number of logical points.
    public func movingGuide(by points: CGFloat) -> AlignmentSpec {
        settingOffset(offset - points)
    }

    public func placingGuide(at fraction: CGFloat, referenceLine: Bool) -> AlignmentSpec {
        let selected = AlignmentSpec(edge: spec.edge,
            referenceAnchor: referenceLine ? fraction : spec.referenceAnchor,
            targetAnchor: referenceLine ? spec.targetAnchor : fraction)
        let next = VisualAlignment(reference: reference, target: target, spec: selected)
        return next.settingOffset(next.offset)
    }

    /// Target origin relative to the reference origin.
    public var relativeOrigin: CGPoint {
        // Round the relative offset once, independently of desktop origin.
        // This keeps half-point centre presets stable when the external is main.
        var local = reference
        local.bounds.origin = .zero
        return AlignmentGeometry.computeOrigin(reference: local, target: target, spec: spec)
    }

    public var positions: (reference: CGPoint, target: CGPoint) {
        let point = relativeOrigin
        if target.isMain {
            return (CGPoint(x: -point.x, y: -point.y), .zero)
        }
        return (reference.bounds.origin, CGPoint(x: reference.bounds.minX + point.x, y: reference.bounds.minY + point.y))
    }

    public var matchesLayout: Bool {
        let result = positions
        return result.reference == reference.bounds.origin && result.target == target.bounds.origin
    }

    public func recording(in history: [AlignmentSpec]) -> [AlignmentSpec] {
        guard !reference.isSimulated, !target.isSimulated else { return history }
        let older = history.filter {
            $0.edge != spec.edge || VisualAlignment(reference: reference, target: target, spec: $0).offset != offset
        }
        return [spec] + older.prefix(4)
    }
}
