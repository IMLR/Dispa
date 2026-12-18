import Foundation
import CoreGraphics

/// Relative edge where the external display sits with respect to the reference (built-in) display.
public enum RelativeEdge: String, CaseIterable, Codable, Sendable, Identifiable {
    case left
    case right
    case top
    case bottom

    public var id: String { rawValue }

    public var displayName: String { shortLabel }

    public var shortLabel: String {
        switch self {
        case .left: return "Left"
        case .right: return "Right"
        case .top: return "Above"
        case .bottom: return "Below"
        }
    }

    public func positionLabel(of subject: String) -> String {
        switch self {
        case .left: return "\(subject) on the left"
        case .right: return "\(subject) on the right"
        case .top: return "\(subject) above the display"
        case .bottom: return "\(subject) below the display"
        }
    }

    public var opposite: RelativeEdge {
        switch self {
        case .left: return .right
        case .right: return .left
        case .top: return .bottom
        case .bottom: return .top
        }
    }

    /// True when the displays are arranged side-by-side horizontally (alignment shifts along Y).
    public var isHorizontalArrangement: Bool {
        self == .left || self == .right
    }
}

/// Complete snapshot of a single display's logical & physical geometry.
public struct DisplayInfo: Identifiable, Equatable, Codable, Sendable {
    public let id: UInt32
    public let name: String
    public let isBuiltIn: Bool
    public let isMain: Bool
    public var bounds: CGRect
    /// Physical size in millimeters (width, height), from CGDisplayScreenSize.
    public let physicalSizeMM: CGSize
    public let backingScaleFactor: CGFloat
    public let isSimulated: Bool

    public init(
        id: UInt32,
        name: String,
        isBuiltIn: Bool,
        isMain: Bool,
        bounds: CGRect,
        physicalSizeMM: CGSize,
        backingScaleFactor: CGFloat = 2.0,
        isSimulated: Bool = false
    ) {
        self.id = id
        self.name = name
        self.isBuiltIn = isBuiltIn
        self.isMain = isMain
        self.bounds = bounds
        self.physicalSizeMM = physicalSizeMM
        self.backingScaleFactor = backingScaleFactor
        self.isSimulated = isSimulated
    }

    /// Logical points per millimeter along X.
    public var pointsPerMMX: CGFloat {
        guard physicalSizeMM.width > 1 else { return 5.0 }
        return bounds.width / physicalSizeMM.width
    }

    /// Logical points per millimeter along Y.
    public var pointsPerMMY: CGFloat {
        guard physicalSizeMM.height > 1 else { return 5.0 }
        return bounds.height / physicalSizeMM.height
    }

    /// Approximate diagonal in inches.
    public var diagonalInches: Double {
        let diagMM = hypot(Double(physicalSizeMM.width), Double(physicalSizeMM.height))
        return diagMM / 25.4
    }
}

/// Specification for aligning a target (external) display relative to a reference (built-in) display.
public struct AlignmentSpec: Equatable, Codable, Sendable {
    public var edge: RelativeEdge
    /// Normalized anchor position [0.0, 1.0] along the touching edge of the reference display.
    /// - For left/right arrangements: 0 = top edge, 1 = bottom edge (CoreGraphics top-down coordinates).
    /// - For top/bottom arrangements: 0 = left edge, 1 = right edge.
    public var referenceAnchor: CGFloat
    /// Normalized anchor position [0.0, 1.0] along the touching edge of the target display
    /// that physically lines up with `referenceAnchor`.
    public var targetAnchor: CGFloat

    public init(
        edge: RelativeEdge,
        referenceAnchor: CGFloat = 0.5,
        targetAnchor: CGFloat = 0.5
    ) {
        self.edge = edge
        self.referenceAnchor = min(max(referenceAnchor, 0.0), 1.0)
        self.targetAnchor = min(max(targetAnchor, 0.0), 1.0)
    }
}

/// Saved snapshot of display origins so the user can Undo / Restore safely.
public struct ArrangementSnapshot: Identifiable, Equatable, Codable, Sendable {
    public let id: UUID
    public let timestamp: Date
    public let label: String
    /// Mapping from CGDirectDisplayID (UInt32) to CoreGraphics origin.
    public let origins: [UInt32: CGPoint]

    public init(
        id: UUID = UUID(),
        timestamp: Date = Date(),
        label: String,
        origins: [UInt32: CGPoint]
    ) {
        self.id = id
        self.timestamp = timestamp
        self.label = label
        self.origins = origins
    }
}
