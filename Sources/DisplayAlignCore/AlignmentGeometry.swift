import Foundation
import CoreGraphics

/// Pure mathematical engine for computing exact macOS CoreGraphics display origins.
///
/// CoreGraphics coordinate system notes:
/// - Origin (0, 0) is the top-left of the primary display.
/// - +X extends to the right; +Y extends downward.
/// - Adjacent displays share an exact edge with zero overlap.
public enum AlignmentGeometry {

    /// Compute the exact CoreGraphics origin `(x, y)` for `target` so that the physical point
    /// at `spec.targetAnchor` on `target`'s touching edge lines up exactly with `spec.referenceAnchor`
    /// on `reference`'s touching edge.
    ///
    /// Also guarantees that the two displays remain touching (at least `minOverlapPoints` of shared border)
    /// so macOS will never reject or detach the display configuration.
    public static func computeOrigin(
        reference: DisplayInfo,
        target: DisplayInfo,
        spec: AlignmentSpec,
        minSharedEdgePoints: CGFloat = 64
    ) -> CGPoint {
        let refRect = reference.bounds
        let targetSize = target.bounds.size

        switch spec.edge {
        case .left:
            let x = (refRect.minX - targetSize.width).rounded()
            let refY = refRect.minY + spec.referenceAnchor * refRect.height
            let rawY = refY - spec.targetAnchor * targetSize.height
            let clampedY = clampTouchingAxis(
                origin: rawY,
                targetSpan: targetSize.height,
                refMin: refRect.minY,
                refMax: refRect.maxY,
                minShared: minSharedEdgePoints
            )
            return CGPoint(x: x, y: clampedY.rounded())

        case .right:
            let x = refRect.maxX.rounded()
            let refY = refRect.minY + spec.referenceAnchor * refRect.height
            let rawY = refY - spec.targetAnchor * targetSize.height
            let clampedY = clampTouchingAxis(
                origin: rawY,
                targetSpan: targetSize.height,
                refMin: refRect.minY,
                refMax: refRect.maxY,
                minShared: minSharedEdgePoints
            )
            return CGPoint(x: x, y: clampedY.rounded())

        case .top:
            let y = (refRect.minY - targetSize.height).rounded()
            let refX = refRect.minX + spec.referenceAnchor * refRect.width
            let rawX = refX - spec.targetAnchor * targetSize.width
            let clampedX = clampTouchingAxis(
                origin: rawX,
                targetSpan: targetSize.width,
                refMin: refRect.minX,
                refMax: refRect.maxX,
                minShared: minSharedEdgePoints
            )
            return CGPoint(x: clampedX.rounded(), y: y)

        case .bottom:
            let y = refRect.maxY.rounded()
            let refX = refRect.minX + spec.referenceAnchor * refRect.width
            let rawX = refX - spec.targetAnchor * targetSize.width
            let clampedX = clampTouchingAxis(
                origin: rawX,
                targetSpan: targetSize.width,
                refMin: refRect.minX,
                refMax: refRect.maxX,
                minShared: minSharedEdgePoints
            )
            return CGPoint(x: clampedX.rounded(), y: y)
        }
    }

    /// Compute origin directly from a physical offset in millimeters.
    ///
    /// Example: If `edge == .right` and `physicalOffsetMM == 40`, the target display's physical
    /// center is 40 mm *below* the reference display's physical center (in CG +Y downward convention).
    /// This converts physical millimeters to each display's logical points using `CGDisplayScreenSize`.
    public static func computeOriginFromPhysicalCenterOffset(
        reference: DisplayInfo,
        target: DisplayInfo,
        edge: RelativeEdge,
        physicalCenterOffsetMM: CGFloat
    ) -> CGPoint {
        let refRect = reference.bounds
        let targetSize = target.bounds.size

        if edge.isHorizontalArrangement {
            // Convert mm offset between centers into logical points using average vertical density,
            // so the midpoint across the seam experiences zero vertical jump.
            let avgPtsPerMM = 0.5 * (reference.pointsPerMMY + target.pointsPerMMY)
            let targetCenterY = refRect.midY + physicalCenterOffsetMM * avgPtsPerMM
            let rawY = targetCenterY - targetSize.height / 2.0
            let clampedY = clampTouchingAxis(
                origin: rawY,
                targetSpan: targetSize.height,
                refMin: refRect.minY,
                refMax: refRect.maxY,
                minShared: 64
            )
            let x = (edge == .left) ? (refRect.minX - targetSize.width) : refRect.maxX
            return CGPoint(x: x.rounded(), y: clampedY.rounded())
        } else {
            let avgPtsPerMM = 0.5 * (reference.pointsPerMMX + target.pointsPerMMX)
            let targetCenterX = refRect.midX + physicalCenterOffsetMM * avgPtsPerMM
            let rawX = targetCenterX - targetSize.width / 2.0
            let clampedX = clampTouchingAxis(
                origin: rawX,
                targetSpan: targetSize.width,
                refMin: refRect.minX,
                refMax: refRect.maxX,
                minShared: 64
            )
            let y = (edge == .top) ? (refRect.minY - targetSize.height) : refRect.maxY
            return CGPoint(x: clampedX.rounded(), y: y.rounded())
        }
    }

    /// Given a current arrangement of `reference` and `target`, infer the nearest `RelativeEdge`
    /// and normalized anchors so the visual overlay initializes smoothly from the current OS layout.
    public static func inferSpec(reference: DisplayInfo, target: DisplayInfo) -> AlignmentSpec {
        let r = reference.bounds
        let t = target.bounds

        // Distance between centers normalized by sum of half-extents.
        let dx = t.midX - r.midX
        let dy = t.midY - r.midY
        let normX = dx / max(1, (r.width + t.width) * 0.5)
        let normY = dy / max(1, (r.height + t.height) * 0.5)

        let edge: RelativeEdge
        if abs(normX) >= abs(normY) {
            edge = dx < 0 ? .left : .right
        } else {
            edge = dy < 0 ? .top : .bottom
        }

        if edge.isHorizontalArrangement {
            // Pick midpoint of shared vertical seam as matching anchor pair
            let seamMin = max(r.minY, t.minY)
            let seamMax = min(r.maxY, t.maxY)
            let seamY = seamMax > seamMin ? 0.5 * (seamMin + seamMax) : r.midY
            let refAnchor = (seamY - r.minY) / max(1, r.height)
            let targetAnchor = (seamY - t.minY) / max(1, t.height)
            return AlignmentSpec(edge: edge, referenceAnchor: refAnchor, targetAnchor: targetAnchor)
        } else {
            let seamMin = max(r.minX, t.minX)
            let seamMax = min(r.maxX, t.maxX)
            let seamX = seamMax > seamMin ? 0.5 * (seamMin + seamMax) : r.midX
            let refAnchor = (seamX - r.minX) / max(1, r.width)
            let targetAnchor = (seamX - t.minX) / max(1, t.width)
            return AlignmentSpec(edge: edge, referenceAnchor: refAnchor, targetAnchor: targetAnchor)
        }
    }

    /// Compute physical millimeter mismatch at the seam between two anchors
    /// (useful for displaying physical offset feedback to the user).
    public static func physicalDeltaFromBottomOrLeftMM(
        reference: DisplayInfo,
        target: DisplayInfo,
        spec: AlignmentSpec
    ) -> CGFloat {
        if spec.edge.isHorizontalArrangement {
            // Distance from bottom physical edge of each screen to its anchor
            let refFromBottomMM = (1.0 - spec.referenceAnchor) * reference.physicalSizeMM.height
            let targetFromBottomMM = (1.0 - spec.targetAnchor) * target.physicalSizeMM.height
            // Positive => target sits higher above the desk than reference
            return refFromBottomMM - targetFromBottomMM
        } else {
            let refFromLeftMM = spec.referenceAnchor * reference.physicalSizeMM.width
            let targetFromLeftMM = spec.targetAnchor * target.physicalSizeMM.width
            return refFromLeftMM - targetFromLeftMM
        }
    }

    /// Compute the shared seam interval in global CoreGraphics coordinates for verifying cursor continuity.
    public static func sharedSeamSpan(reference: CGRect, target: CGRect, edge: RelativeEdge) -> ClosedRange<CGFloat>? {
        if edge.isHorizontalArrangement {
            let lo = max(reference.minY, target.minY)
            let hi = min(reference.maxY, target.maxY)
            return hi > lo ? lo...hi : nil
        } else {
            let lo = max(reference.minX, target.minX)
            let hi = min(reference.maxX, target.maxX)
            return hi > lo ? lo...hi : nil
        }
    }

    /// Convert a CoreGraphics top-down Y coordinate inside a display to AppKit bottom-up normalized [0, 1]
    /// (0 = top, 1 = bottom, matching SwiftUI's top-down coordinate space).
    public static func normalizedAnchorFromSwiftUIPosition(
        point: CGPoint,
        in size: CGSize,
        edge: RelativeEdge
    ) -> CGFloat {
        if edge.isHorizontalArrangement {
            return min(max(point.y / max(1, size.height), 0.0), 1.0)
        } else {
            return min(max(point.x / max(1, size.width), 0.0), 1.0)
        }
    }

    private static func clampTouchingAxis(
        origin: CGFloat,
        targetSpan: CGFloat,
        refMin: CGFloat,
        refMax: CGFloat,
        minShared: CGFloat
    ) -> CGFloat {
        let effectiveShared = min(minShared, min(targetSpan, refMax - refMin) * 0.5)
        let minOrigin = refMin - targetSpan + effectiveShared
        let maxOrigin = refMax - effectiveShared
        return min(max(origin, minOrigin), maxOrigin)
    }
}
