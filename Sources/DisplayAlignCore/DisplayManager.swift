import Foundation
import CoreGraphics
import AppKit

public enum DisplayManagerError: LocalizedError {
    case configurationBeginFailed(CGError)
    case configurationOriginFailed(CGError)
    case configurationCompleteFailed(CGError)
    case displayNotFound(UInt32)
    case changedConfiguration
    case simulatedDisplayCannotApplyToOS

    public var errorDescription: String? {
        switch self {
        case .configurationBeginFailed(let err):
            return "Could not start display configuration (CGError: \(err.rawValue))"
        case .configurationOriginFailed(let err):
            return "Could not set the display position (CGError: \(err.rawValue))"
        case .configurationCompleteFailed(let err):
            return "Could not apply the display layout (CGError: \(err.rawValue))"
        case .displayNotFound(let id):
            return "Display not found. ID \(id)"
        case .changedConfiguration:
            return "Displays changed. The previous layout could not be restored."
        case .simulatedDisplayCannotApplyToOS:
            return "Demo mode leaves your display settings unchanged."
        }
    }
}

/// Interfaces with macOS CoreGraphics Display Services to enumerate displays,
/// read logical/physical dimensions, apply exact origins, and manage Undo snapshots.
public final class DisplayManager {
    public private(set) var undoStack: [ArrangementSnapshot] = []
    public private(set) var simulatedExternalDisplay: DisplayInfo?

    public init() {}

    /// Enumerate all active physical displays via CoreGraphics + AppKit metadata.
    public func fetchPhysicalDisplays() -> [DisplayInfo] {
        var displayCount: UInt32 = 0
        guard CGGetActiveDisplayList(0, nil, &displayCount) == .success, displayCount > 0 else {
            return []
        }

        var displayIDs = [CGDirectDisplayID](repeating: 0, count: Int(displayCount))
        guard CGGetActiveDisplayList(displayCount, &displayIDs, &displayCount) == .success else {
            return []
        }

        let screensByID: [CGDirectDisplayID: NSScreen] = Dictionary(
            uniqueKeysWithValues: NSScreen.screens.compactMap { screen in
                guard let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else {
                    return nil
                }
                return (CGDirectDisplayID(number.uint32Value), screen)
            }
        )

        return displayIDs.prefix(Int(displayCount)).map { id in
            let bounds = CGDisplayBounds(id)
            let sizeMM = CGDisplayScreenSize(id)
            let isBuiltIn = CGDisplayIsBuiltin(id) != 0
            let isMain = CGDisplayIsMain(id) != 0
            let screen = screensByID[id]
            let scale = screen?.backingScaleFactor ?? 2.0
            let fallbackName = isBuiltIn ? "Built-in Display" : "External Display \(id)"
            let name = screen?.localizedName ?? fallbackName

            return DisplayInfo(
                id: id,
                name: name,
                isBuiltIn: isBuiltIn,
                isMain: isMain,
                bounds: bounds,
                physicalSizeMM: sizeMM,
                backingScaleFactor: scale,
                isSimulated: false
            )
        }
    }

    /// Fetch displays including a simulated external display when `enableDemoIfSingle` is true
    /// and only one physical monitor is attached.
    public func fetchDisplays(includeSimulatedIfSingle: Bool) -> [DisplayInfo] {
        var physical = fetchPhysicalDisplays()
        if physical.count >= 2 {
            simulatedExternalDisplay = nil
            return physical
        }
        guard includeSimulatedIfSingle, let builtIn = physical.first, builtIn.isBuiltIn else {
            simulatedExternalDisplay = nil
            return physical
        }

        if simulatedExternalDisplay == nil {
            let simWidth: CGFloat = 2560
            let simHeight: CGFloat = 1440
            let defaultOrigin = CGPoint(
                x: builtIn.bounds.maxX,
                y: builtIn.bounds.midY - simHeight / 2.0
            )
            simulatedExternalDisplay = DisplayInfo(
                id: 999_001,
                name: "Simulated External Display (27\" 4K Demo)",
                isBuiltIn: false,
                isMain: false,
                bounds: CGRect(origin: defaultOrigin, size: CGSize(width: simWidth, height: simHeight)),
                physicalSizeMM: CGSize(width: 597, height: 336),
                backingScaleFactor: 2.0,
                isSimulated: true
            )
        }

        if let sim = simulatedExternalDisplay {
            physical.append(sim)
        }
        return physical
    }

    /// Capture a snapshot of current display origins for Undo.
    public func captureSnapshot(from displays: [DisplayInfo], label: String) -> ArrangementSnapshot {
        let origins = Dictionary(uniqueKeysWithValues: displays.map { ($0.id, $0.bounds.origin) })
        return ArrangementSnapshot(label: label, origins: origins)
    }

    public func remember(_ snapshot: ArrangementSnapshot) {
        undoStack.append(snapshot)
        if undoStack.count > 20 { undoStack.removeFirst() }
    }

    /// Apply a new CoreGraphics origin to `targetDisplay` (either live via CoreGraphics or in Demo mode).
    @discardableResult
    public func applyOrigin(
        _ newOrigin: CGPoint,
        to target: DisplayInfo,
        allDisplays: [DisplayInfo],
        saveUndoLabel: String? = "Previous layout",
        temporary: Bool = false
    ) throws -> [DisplayInfo] {
        func recordSuccess() {
            if !temporary, let label = saveUndoLabel {
                remember(captureSnapshot(from: allDisplays, label: label))
            }
        }

        if target.isSimulated {
            if var sim = simulatedExternalDisplay, sim.id == target.id {
                sim.bounds.origin = CGPoint(x: newOrigin.x.rounded(), y: newOrigin.y.rounded())
                simulatedExternalDisplay = sim
                recordSuccess()
            }
            return fetchDisplays(includeSimulatedIfSingle: true)
        }

        return try applyOrigins([target.id: newOrigin], allDisplays: allDisplays,
                                saveUndoLabel: saveUndoLabel, temporary: temporary)
    }

    /// Move several physical displays in one configuration transaction.
    @discardableResult
    public func applyOrigins(
        _ origins: [UInt32: CGPoint],
        allDisplays: [DisplayInfo],
        saveUndoLabel: String? = "Previous layout",
        temporary: Bool = false
    ) throws -> [DisplayInfo] {
        var config: CGDisplayConfigRef?
        let beginErr = CGBeginDisplayConfiguration(&config)
        guard beginErr == .success, let cfg = config else {
            throw DisplayManagerError.configurationBeginFailed(beginErr)
        }

        for (id, origin) in origins {
            let originErr = CGConfigureDisplayOrigin(cfg, id, Int32(origin.x.rounded()), Int32(origin.y.rounded()))
            guard originErr == .success else {
                CGCancelDisplayConfiguration(cfg)
                throw DisplayManagerError.configurationOriginFailed(originErr)
            }
        }

        let completeErr = CGCompleteDisplayConfiguration(cfg, temporary ? .forAppOnly : .permanently)
        guard completeErr == .success else {
            throw DisplayManagerError.configurationCompleteFailed(completeErr)
        }

        if !temporary, let label = saveUndoLabel {
            remember(captureSnapshot(from: allDisplays, label: label))
        }
        return fetchPhysicalDisplays()
    }

    /// Apply an entire snapshot of display origins (e.g. Undo or saved preset).
    @discardableResult
    public func applySnapshot(_ snapshot: ArrangementSnapshot, includeSimulated: Bool,
                              temporary: Bool = false) throws -> [DisplayInfo] {
        let current = fetchDisplays(includeSimulatedIfSingle: includeSimulated)
        guard Set(current.map(\.id)) == Set(snapshot.origins.keys),
              current.allSatisfy({ !$0.isMain || snapshot.origins[$0.id] == .zero }) else {
            throw DisplayManagerError.changedConfiguration
        }
        let hasSimulated = current.contains(where: { $0.isSimulated })

        if hasSimulated {
            if var sim = simulatedExternalDisplay, let savedOrigin = snapshot.origins[sim.id] {
                sim.bounds.origin = savedOrigin
                simulatedExternalDisplay = sim
            }
            return fetchDisplays(includeSimulatedIfSingle: true)
        }

        var config: CGDisplayConfigRef?
        let beginErr = CGBeginDisplayConfiguration(&config)
        guard beginErr == .success, let cfg = config else {
            throw DisplayManagerError.configurationBeginFailed(beginErr)
        }

        for display in current {
            if let origin = snapshot.origins[display.id] {
                let err = CGConfigureDisplayOrigin(
                    cfg,
                    display.id,
                    Int32(origin.x.rounded()),
                    Int32(origin.y.rounded())
                )
                guard err == .success else {
                    CGCancelDisplayConfiguration(cfg)
                    throw DisplayManagerError.configurationOriginFailed(err)
                }
            }
        }

        let completeErr = CGCompleteDisplayConfiguration(cfg, temporary ? .forAppOnly : .permanently)
        guard completeErr == .success else {
            throw DisplayManagerError.configurationCompleteFailed(completeErr)
        }

        let restored = fetchPhysicalDisplays()
        guard restored.count == current.count,
              restored.allSatisfy({ snapshot.origins[$0.id] == $0.bounds.origin }) else {
            throw DisplayManagerError.changedConfiguration
        }
        return restored
    }

    /// Pop the latest snapshot from undo stack and restore it.
    @discardableResult
    public func undoLastChange(includeSimulated: Bool) throws -> [DisplayInfo]? {
        guard let last = undoStack.last else { return nil }
        let restored = try applySnapshot(last, includeSimulated: includeSimulated)
        undoStack.removeLast()
        return restored
    }
}
