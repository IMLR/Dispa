import Foundation

/// CoreGraphics translates display origins but cannot scale one seam.
/// Translate a crossing's along-edge coordinate through the two calibrated
/// anchors in millimeters. Never clamp into a non-overlapping physical area.
public struct SeamMapping {
    private let reference: DisplayInfo
    private let target: DisplayInfo
    private let spec: AlignmentSpec

    public init?(reference: DisplayInfo, target: DisplayInfo, spec: AlignmentSpec) {
        guard !target.isSimulated, !reference.isSimulated,
              [reference, target].allSatisfy({ $0.physicalSizeMM.width > 1 && $0.physicalSizeMM.height > 1 }),
              VisualAlignment(reference: reference, target: target, spec: spec).matchesLayout
        else { return nil }
        self.reference = reference
        self.target = target
        self.spec = spec
    }

    public func correctedCrossing(from previous: CGPoint, to current: CGPoint) -> CGPoint? {
        let forward = reference.bounds.contains(previous) && target.bounds.contains(current)
        let backward = target.bounds.contains(previous) && reference.bounds.contains(current)
        guard forward || backward else { return nil }
        let source = forward ? reference : target
        let destination = forward ? target : reference
        let vertical = spec.edge.isHorizontalArrangement
        func anchor(_ display: DisplayInfo) -> CGFloat {
            let fraction = display.id == reference.id ? spec.referenceAnchor : spec.targetAnchor
            return vertical ? display.bounds.minY + fraction * display.bounds.height
                            : display.bounds.minX + fraction * display.bounds.width
        }
        func density(_ display: DisplayInfo) -> CGFloat {
            vertical ? display.pointsPerMMY : display.pointsPerMMX
        }
        let edge = forward ? spec.edge : spec.edge.opposite
        let boundary: CGFloat
        switch edge {
        case .left: boundary = source.bounds.minX
        case .right: boundary = source.bounds.maxX
        case .top: boundary = source.bounds.minY
        case .bottom: boundary = source.bounds.maxY
        }
        let start = vertical ? previous.x : previous.y
        let end = vertical ? current.x : current.y
        guard start != end, abs(end - start) <= 100 else { return nil }
        let fraction = (boundary - start) / (end - start)
        let before = vertical ? previous.y : previous.x
        let after = vertical ? current.y : current.x
        let crossing = before + (after - before) * fraction
        let mapped = anchor(destination) + (crossing - anchor(source)) * density(destination) / density(source)
        var result = current
        if vertical {
            result.y = mapped + after - crossing
        } else {
            result.x = mapped + after - crossing
        }
        return destination.bounds.contains(result) ? result : nil
    }
}
