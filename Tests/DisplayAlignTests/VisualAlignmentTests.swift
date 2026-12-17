import XCTest
@testable import DisplayAlignCore

final class VisualAlignmentTests: XCTestCase {
    private func pair(_ spec: AlignmentSpec, externalMain: Bool = false, simulated: Bool = false) -> VisualAlignment {
        let mac = DisplayInfo(id: 1, name: "Mac", isBuiltIn: true, isMain: !externalMain,
            bounds: CGRect(x: externalMain ? -1728 : 0, y: externalMain ? 323 : 0, width: 1728, height: 1117),
            physicalSizeMM: CGSize(width: 344, height: 222))
        let screen = DisplayInfo(id: 3, name: "External", isBuiltIn: false, isMain: externalMain,
            bounds: CGRect(x: externalMain ? 0 : 1728, y: externalMain ? 0 : -323, width: 2560, height: 1440),
            physicalSizeMM: CGSize(width: 599, height: 340), isSimulated: simulated)
        return VisualAlignment(reference: mac, target: screen, spec: spec)
    }

    func testOnePointControlAndEdgeStopsOnAllSides() {
        for edge in RelativeEdge.allCases {
            let initial = pair(AlignmentSpec(edge: edge))
            let atZero = pair(initial.settingOffset(0))
            let moved = pair(atZero.movingGuide(by: 1))
            XCTAssertEqual(moved.spec.referenceAnchor, atZero.spec.referenceAnchor)
            XCTAssertEqual(moved.offset, -1)
            XCTAssertEqual(pair(moved.movingGuide(by: -1)).offset, 0)
            for requested: CGFloat in [-9999, -637, 0, 151, 9999] {
                let adjusted = pair(initial.settingOffset(requested))
                XCTAssertEqual(adjusted.offset, min(initial.referenceSpan - 64, max(64 - initial.targetSpan, requested)))
                let target = CGRect(origin: adjusted.positions.target, size: adjusted.target.bounds.size)
                let seam = AlignmentGeometry.sharedSeamSpan(reference: adjusted.reference.bounds, target: target, edge: edge)
                XCTAssertGreaterThanOrEqual(seam.map { $0.upperBound - $0.lowerBound } ?? 0, 64)
            }
        }
    }

    func testRemoteAndDirectPlacementAgree() {
        let original = pair(AlignmentSpec(edge: .right, referenceAnchor: 400 / 1117, targetAnchor: 400 / 1440))
        let direct = pair(original.placingGuide(at: 1037 / 1440, referenceLine: false))
        let remote = pair(original.movingGuide(by: 637))
        XCTAssertEqual(remote.positions.target, CGPoint(x: 1728, y: -637))
        XCTAssertEqual(remote.positions.target, direct.positions.target)
        let adjusted = pair(remote.placingGuide(at: 420 / 1117, referenceLine: true))
        XCTAssertEqual(adjusted.offset, -617)
        XCTAssertEqual(adjusted.spec.targetAnchor, remote.spec.targetAnchor, accuracy: 0.00001)
    }

    func testExternalPrimaryRemainsFixedAfterRepeatApply() {
        for edge in RelativeEdge.allCases {
            let spec = AlignmentSpec(edge: edge)
            let regular = pair(spec)
            let reversed = pair(spec, externalMain: true)
            let origins = reversed.positions
            XCTAssertEqual(origins.target, .zero)
            XCTAssertEqual(origins.reference, CGPoint(x: -regular.positions.target.x, y: -regular.positions.target.y))
            var placedMac = reversed.reference
            placedMac.bounds.origin = origins.reference
            XCTAssertTrue(VisualAlignment(reference: placedMac, target: reversed.target, spec: spec).matchesLayout)
        }
    }

    func testRecentsAreBoundedAndDeduplicatedByRelativePosition() throws {
        let base = pair(AlignmentSpec(edge: .right))
        var history: [AlignmentSpec] = []
        for i in 0..<8 {
            history = pair(base.settingOffset(CGFloat(i))).recording(in: history)
        }
        XCTAssertEqual(history.map { pair($0).offset }, [7, 6, 5, 4, 3])
        let replacement = pair(AlignmentSpec(edge: .right, referenceAnchor: 206 / 1117, targetAnchor: 200 / 1440))
        history = replacement.recording(in: history)
        XCTAssertEqual(history.map { pair($0).offset }, [6, 7, 5, 4, 3])
        XCTAssertEqual(history.first, replacement.spec)
        XCTAssertEqual(pair(base.spec, simulated: true).recording(in: history), history)
        XCTAssertEqual(try JSONDecoder().decode([AlignmentSpec].self, from: JSONEncoder().encode(history)), history)
    }

    func testStaleSnapshotFailsBeforeAnyDesktopWrite() {
        let manager = DisplayManager()
        let snapshot = ArrangementSnapshot(label: "disconnected", origins: [UInt32.max: .zero])
        manager.remember(snapshot)
        XCTAssertThrowsError(try manager.undoLastChange(includeSimulated: false))
        XCTAssertEqual(manager.undoStack.last, snapshot)
    }
}
