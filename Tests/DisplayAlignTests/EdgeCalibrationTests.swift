import XCTest
@testable import DisplayAlignCore

final class EdgeCalibrationTests: XCTestCase {
    private let size = CGSize(width: 2560, height: 1440)

    private func displays(externalMain: Bool = false) -> (DisplayInfo, DisplayInfo) {
        let a = DisplayInfo(id: 1, name: "Mac", isBuiltIn: true, isMain: !externalMain,
                            bounds: CGRect(x: externalMain ? 2560 : 0, y: 0, width: 1728, height: 1117),
                            physicalSizeMM: CGSize(width: 344, height: 222))
        let b = DisplayInfo(id: 2, name: "External", isBuiltIn: false, isMain: externalMain,
                            bounds: CGRect(x: externalMain ? 0 : -2560, y: 0, width: 2560, height: 1440),
                            physicalSizeMM: CGSize(width: 599, height: 340))
        return (a, b)
    }

    func testEachTargetEdgeSelectsOppositeDirectionAndCorrectAxis() {
        var session = EdgeCalibration(size: size)
        for (point, edge) in [(CGPoint(x: 40, y: 360), RelativeEdge.right),
                              (CGPoint(x: 2550, y: 360), .left),
                              (CGPoint(x: 640, y: 10), .bottom),
                              (CGPoint(x: 640, y: 1430), .top)] {
            session.hover(point)
            XCTAssertEqual(session.hit, .edge(AlignmentSpec(edge: edge, referenceAnchor: 0.5, targetAnchor: 0.25)))
        }
    }

    func testCornersCenterAndOutOfScreenCannotCommit() {
        var session = EdgeCalibration(size: size)
        for x in [0.0, 2559] {
            for y in [0.0, 1439] {
                session.hover(CGPoint(x: x, y: y))
                XCTAssertEqual(session.hit, .corner)
            }
        }
        for point in [CGPoint(x: 1280, y: 720), CGPoint(x: -1, y: 400), CGPoint(x: 200, y: CGFloat.nan)] {
            session.hover(point)
            XCTAssertEqual(session.hit, .outside)
        }
        session.hover(nil)
        XCTAssertEqual(session.hit, .outside)
    }

    func testNoncentralReferenceAndScaleIndependentRestore() throws {
        var session = EdgeCalibration(size: size)
        session.hover(CGPoint(x: 10, y: 1080))
        session.moveReference(steps: -5)
        guard case .edge(let chosen) = session.hit else { return XCTFail("Expected side edge") }
        XCTAssertEqual(chosen.referenceAnchor, 0.25)
        session.moveReference(steps: 100)
        XCTAssertEqual(session.referenceAnchor, 0.95)
        session.moveReference(steps: -100)
        XCTAssertEqual(session.referenceAnchor, 0.05)
        let saved = try JSONDecoder().decode(AlignmentSpec.self, from: JSONEncoder().encode(chosen))
        var (a, b) = displays()
        b.bounds.size = CGSize(width: 1920, height: 1080)
        XCTAssertTrue(EdgeCalibration.canApply(saved, reference: a, target: b))
        let pair = VisualAlignment(reference: a, target: b, spec: saved)
        XCTAssertEqual(pair.positions.target, CGPoint(x: 1728, y: -531))
        a.bounds.origin = pair.positions.reference
        b.bounds.origin = pair.positions.target
        let mapping = try XCTUnwrap(SeamMapping(reference: a, target: b, spec: saved))
        let crossing = try XCTUnwrap(mapping.correctedCrossing(from: CGPoint(x: 1726, y: 335),
                                                               to: CGPoint(x: 1730, y: 335)))
        let expected = 279 + (335 - 279.25) * b.pointsPerMMY / a.pointsPerMMY
        XCTAssertEqual(crossing.y, expected, accuracy: 0.001)
    }

    func testOnlyValidClickCommitsAndDownPositionIsPreserved() {
        var session = EdgeCalibration(size: size)
        let start = CGPoint(x: 26, y: 720)
        XCTAssertFalse(session.release(at: start))
        session.press(at: start)
        XCTAssertTrue(session.release(at: CGPoint(x: 27, y: 722)))
        XCTAssertEqual(session.hit, .edge(AlignmentSpec(edge: .right)))
        XCTAssertFalse(session.release(at: start))
        for invalid in [nil, CGPoint(x: 28, y: 753), CGPoint(x: 25, y: 32)] {
            session.press(at: start)
            session.hover(invalid)
            XCTAssertFalse(session.release(at: start))
        }
        session.press(at: CGPoint(x: 95, y: 97))
        XCTAssertFalse(session.release(at: CGPoint(x: 97, y: 95)))
        session.press(at: start)
        session.moveReference(steps: 2)
        XCTAssertFalse(session.release(at: start))
        session.centerReference()
        XCTAssertEqual(session.referenceAnchor, 0.5)
    }

    func testExternalMainDoesNotMoveAndShortSeamIsNotClamped() {
        let (a, b) = displays(externalMain: true)
        let chosen = AlignmentSpec(edge: .right, referenceAnchor: 0.5, targetAnchor: 1100 / 1440)
        XCTAssertTrue(EdgeCalibration.canApply(chosen, reference: a, target: b))
        let pair = VisualAlignment(reference: a, target: b, spec: chosen)
        XCTAssertEqual(pair.positions.target, .zero)
        XCTAssertEqual(pair.positions.reference, CGPoint(x: -1728, y: 542))
        let unsafe = AlignmentSpec(edge: .left, referenceAnchor: 0.01, targetAnchor: 0.99)
        XCTAssertFalse(EdgeCalibration.canApply(unsafe, reference: a, target: b))
    }
}
