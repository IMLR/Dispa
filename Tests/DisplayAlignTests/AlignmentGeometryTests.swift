import XCTest
import CoreGraphics
@testable import DisplayAlignCore

final class AlignmentGeometryTests: XCTestCase {

    private var macBook: DisplayInfo {
        DisplayInfo(
            id: 1,
            name: "Built-in Display",
            isBuiltIn: true,
            isMain: true,
            bounds: CGRect(x: 0, y: 0, width: 1728, height: 1117),
            physicalSizeMM: CGSize(width: 344.2, height: 222.5),
            backingScaleFactor: 2.0
        )
    }

    private var external27: DisplayInfo {
        DisplayInfo(
            id: 2,
            name: "27\" 4K Monitor",
            isBuiltIn: false,
            isMain: false,
            bounds: CGRect(x: 1728, y: 0, width: 2560, height: 1440),
            physicalSizeMM: CGSize(width: 597.0, height: 336.0),
            backingScaleFactor: 2.0
        )
    }

    func testRightEdgeCenterAlignment() {
        let spec = AlignmentSpec(edge: .right, referenceAnchor: 0.5, targetAnchor: 0.5)
        let origin = AlignmentGeometry.computeOrigin(reference: macBook, target: external27, spec: spec)

        XCTAssertEqual(origin.x, 1728, accuracy: 0.5)
        // macBook midY = 558.5, target half height = 720 -> y = -161.5 -> rounded -162
        XCTAssertEqual(origin.y, -162, accuracy: 1.0)
    }

    func testLeftEdgeBottomAligned() {
        let spec = AlignmentSpec(edge: .left, referenceAnchor: 1.0, targetAnchor: 1.0)
        let origin = AlignmentGeometry.computeOrigin(reference: macBook, target: external27, spec: spec)

        // Placed directly to the left of macBook: x = -2560
        XCTAssertEqual(origin.x, -2560, accuracy: 0.5)
        // Bottom edge aligned: ref maxY (1117) - target height (1440) = -323
        XCTAssertEqual(origin.y, -323, accuracy: 0.5)
    }

    func testTopEdgeCenterAligned() {
        let spec = AlignmentSpec(edge: .top, referenceAnchor: 0.5, targetAnchor: 0.5)
        let origin = AlignmentGeometry.computeOrigin(reference: macBook, target: external27, spec: spec)

        XCTAssertEqual(origin.y, -1440, accuracy: 0.5)
        // ref midX = 864, target half width = 1280 -> x = -416
        XCTAssertEqual(origin.x, -416, accuracy: 0.5)
    }

    func testBottomEdgeLeftAligned() {
        let spec = AlignmentSpec(edge: .bottom, referenceAnchor: 0.0, targetAnchor: 0.0)
        let origin = AlignmentGeometry.computeOrigin(reference: macBook, target: external27, spec: spec)

        XCTAssertEqual(origin.x, 0, accuracy: 0.5)
        XCTAssertEqual(origin.y, 1117, accuracy: 0.5)
    }

    func testExtremeAnchorStillPreservesMinimumSharedBorder() {
        // refAnchor at very top (0.0), targetAnchor at very bottom (1.0) would detach displays unless clamped
        let spec = AlignmentSpec(edge: .right, referenceAnchor: 0.0, targetAnchor: 1.0)
        let origin = AlignmentGeometry.computeOrigin(
            reference: macBook,
            target: external27,
            spec: spec,
            minSharedEdgePoints: 64
        )

        let targetRect = CGRect(origin: origin, size: external27.bounds.size)
        let shared = AlignmentGeometry.sharedSeamSpan(reference: macBook.bounds, target: targetRect, edge: .right)
        XCTAssertNotNil(shared)
        if let span = shared {
            XCTAssertGreaterThanOrEqual(span.upperBound - span.lowerBound, 63.5)
        }
    }

    func testPhysicalOffsetCalculation() {
        let origin = AlignmentGeometry.computeOriginFromPhysicalCenterOffset(
            reference: macBook,
            target: external27,
            edge: .right,
            physicalCenterOffsetMM: 0
        )
        XCTAssertEqual(origin.x, 1728, accuracy: 0.5)
        XCTAssertEqual(origin.y, -162, accuracy: 1.5)

        let lowered = AlignmentGeometry.computeOriginFromPhysicalCenterOffset(
            reference: macBook,
            target: external27,
            edge: .right,
            physicalCenterOffsetMM: 50
        )
        XCTAssertGreaterThan(lowered.y, origin.y + 150)
    }

    func testInferSpecRoundTrip() {
        for edge in RelativeEdge.allCases {
            let inputSpec = AlignmentSpec(edge: edge, referenceAnchor: 0.4, targetAnchor: 0.6)
            let origin = AlignmentGeometry.computeOrigin(reference: macBook, target: external27, spec: inputSpec)
            var placed = external27
            placed.bounds.origin = origin

            let inferred = AlignmentGeometry.inferSpec(reference: macBook, target: placed)
            XCTAssertEqual(inferred.edge, edge)

            // Re-applying inferred spec must yield the exact same origin
            let recomputed = AlignmentGeometry.computeOrigin(reference: macBook, target: external27, spec: inferred)
            XCTAssertEqual(recomputed.x, origin.x, accuracy: 1.0)
            XCTAssertEqual(recomputed.y, origin.y, accuracy: 1.0)
        }
    }

    func testDisplayManagerUndoInDemoMode() throws {
        let manager = DisplayManager()
        let displays = manager.fetchDisplays(includeSimulatedIfSingle: true)
        guard let ref = displays.first(where: { $0.isBuiltIn }) ?? displays.first,
              let target = displays.first(where: { $0.id != ref.id }) else {
            // Skip if running on headless CI with zero displays
            return
        }
        guard target.isSimulated else {
            // Don't mutate live physical display arrangement during automated unit tests
            return
        }

        let originalOrigin = target.bounds.origin
        let newOrigin = AlignmentGeometry.computeOrigin(
            reference: ref,
            target: target,
            spec: AlignmentSpec(edge: .left, referenceAnchor: 0.5, targetAnchor: 0.5)
        )
        let afterApply = try manager.applyOrigin(newOrigin, to: target, allDisplays: displays)
        let movedTarget = afterApply.first(where: { $0.id == target.id })
        XCTAssertEqual(movedTarget?.bounds.origin.x ?? 0, newOrigin.x, accuracy: 1.0)

        let afterUndo = try manager.undoLastChange(includeSimulated: true)
        let restoredTarget = afterUndo?.first(where: { $0.id == target.id })
        XCTAssertEqual(restoredTarget?.bounds.origin.x ?? 0, originalOrigin.x, accuracy: 1.0)
    }
}
