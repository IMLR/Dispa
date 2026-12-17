import XCTest
@testable import DisplayAlignCore

final class LayoutMemoryTests: XCTestCase {
    func testReconnectAndReplaceOneSlot() throws {
        let suite = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        var memory = LayoutMemory(pair: "A", defaults: defaults)
        XCTAssertEqual(LayoutMemory.slots, [.left, .bottom, .right])
        for edge in RelativeEdge.allCases {
            try memory.save(AlignmentSpec(edge: edge, referenceAnchor: 0.5, targetAnchor: 0.4))
        }
        let replacement = AlignmentSpec(edge: .top, referenceAnchor: 0.7, targetAnchor: 0.3)
        try memory.save(replacement)
        let loaded = LayoutMemory(pair: "A", defaults: defaults).layouts
        XCTAssertEqual(loaded.count, 3)
        XCTAssertEqual(loaded[.bottom], replacement)
        XCTAssertNil(loaded[.top])
        XCTAssertTrue(LayoutMemory(pair: "B", defaults: defaults).layouts.isEmpty)
        for externalMain in [true, false] {
            let a = DisplayInfo(id: 12, name: "Mac", isBuiltIn: true, isMain: !externalMain,
                bounds: CGRect(x: 0, y: 0, width: 1440, height: 932), physicalSizeMM: .zero)
            let b = DisplayInfo(id: 34, name: "Display", isBuiltIn: false, isMain: externalMain,
                bounds: CGRect(x: 0, y: 0, width: 2560, height: 1440), physicalSizeMM: .zero)
            for edge in LayoutMemory.slots {
                let saved = try XCTUnwrap(loaded[edge])
                XCTAssertEqual(saved.edge, edge.opposite)
                XCTAssertTrue(EdgeCalibration.canApply(saved, reference: a, target: b))
                let positions = VisualAlignment(reference: a, target: b, spec: saved).positions
                XCTAssertEqual(externalMain ? positions.target : positions.reference, .zero)
                let expected: CGPoint = edge == .bottom ? CGPoint(x: 240, y: -1440)
                    : CGPoint(x: edge == .left ? 1440 : -2560, y: -110)
                XCTAssertEqual(positions.target.x - positions.reference.x, expected.x)
                XCTAssertEqual(positions.target.y - positions.reference.y, expected.y)
            }
        }
    }
}
