import AppKit
import DisplayAlignCore

@MainActor
final class AppViewModel: ObservableObject {
    private let displayManager = DisplayManager()
    @Published private(set) var displays: [DisplayInfo] = []
    @Published private(set) var memory: LayoutMemory?
    @Published var edgeCalibration: EdgeCalibration?
    @Published var errorMessage: String?
    @Published var statusMessage = ""
    @Published private var calibratedSpec: AlignmentSpec?
    private var correctionTask: Task<Void, Never>?
    private lazy var controller = CrossScreenOverlayController(viewModel: self)
    private var pairKey: String?

    var referenceDisplay: DisplayInfo? { displays.first { $0.isBuiltIn } }
    var targetDisplay: DisplayInfo? { displays.first { !$0.isBuiltIn } }
    var canUndo: Bool { !displayManager.undoStack.isEmpty }
    var current: AlignmentSpec? {
        guard memory != nil, let a = referenceDisplay, let b = targetDisplay else { return nil }
        return calibratedSpec ?? AlignmentGeometry.inferSpec(reference: a, target: b)
    }

    func refresh() {
        let live = displayManager.fetchPhysicalDisplays()
        let key: String? = {
            guard live.count == 2, let a = live.first(where: { $0.isBuiltIn }),
                  let b = live.first(where: { !$0.isBuiltIn }), a.isMain != b.isMain,
                  live.allSatisfy({ CGDisplayIsInMirrorSet($0.id) == 0 }) else { return nil }
            return [a,b].map { screen in
                let id = screen.id
                return "\(CGDisplayVendorNumber(id))-\(CGDisplayModelNumber(id))-\(CGDisplaySerialNumber(id))-\(Int(CGDisplayRotation(id)))"
            }.joined(separator: ".")
        }()
        guard live != displays || key != pairKey else { return }
        let interrupted = edgeCalibration != nil
        if interrupted { cancelOverlayAndRestore() }
        stopCorrection()
        statusMessage = ""
        errorMessage = interrupted ? "Displays changed. Start alignment again." : nil
        displays = live
        pairKey = key
        memory = key.map { LayoutMemory(pair: $0) }
    }

    private func ready() -> Bool {
        let before = displays
        let key = pairKey
        refresh()
        return memory != nil && before == displays && key == pairKey
    }

    func save() {
        guard ready(), let spec = current, LayoutMemory.slots.contains(spec.macPosition),
              let a = referenceDisplay, let b = targetDisplay else { return }
        guard VisualAlignment(reference: a, target: b, spec: spec).matchesLayout else {
            errorMessage = "Align the displays with the crosshair first."
            return
        }
        do {
            try memory?.save(spec)
            errorMessage = nil
            statusMessage = "Saved · \(spec.macPosition.macPositionLabel)"
        } catch { errorMessage = error.localizedDescription }
    }

    func restore(_ edge: RelativeEdge) {
        guard ready(), let saved = memory?.layouts[edge] else { return }
        apply(saved)
    }

    func start() {
        guard edgeCalibration == nil, ready(), let target = targetDisplay else { return }
        errorMessage = nil
        correctionTask?.cancel()
        edgeCalibration = EdgeCalibration(size: target.bounds.size)
        if !controller.showOverlays() {
            cancelOverlayAndRestore()
            errorMessage = "Could not start alignment. Check the display connection."
        }
    }

    func cancelOverlayAndRestore() {
        guard edgeCalibration != nil else { return }
        controller.closeOverlays()
        edgeCalibration = nil
        errorMessage = nil
        setCorrection(true)
    }

    func confirmAndCloseOverlay() {
        guard case .edge(let spec) = edgeCalibration?.hit, ready() else { return }
        apply(spec)
    }

    private func apply(_ spec: AlignmentSpec) {
        guard let a = referenceDisplay, let b = targetDisplay,
              EdgeCalibration.canApply(spec, reference: a, target: b) else {
            errorMessage = "Too little overlap. Move the guide and try again."
            return
        }
        let positions = VisualAlignment(reference: a, target: b, spec: spec).positions
        let moving = b.isMain ? a : b
        let origin = b.isMain ? positions.reference : positions.target
        do {
            if moving.bounds.origin != origin {
                displays = try displayManager.applyOrigin(origin, to: moving, allDisplays: displays)
            }
            stopCorrection()
            cancelOverlayAndRestore()
            guard referenceDisplay?.bounds.origin == positions.reference,
                  targetDisplay?.bounds.origin == positions.target else {
                errorMessage = "macOS applied a different layout. Try again."
                return
            }
            calibratedSpec = spec
            setCorrection(true)
            errorMessage = nil
            statusMessage = "Aligned · \(spec.macPosition.macPositionLabel)"
        } catch { errorMessage = error.localizedDescription }
    }

    func undo() {
        guard ready() else { return }
        do {
            if let restored = try displayManager.undoLastChange(includeSimulated: false) {
                stopCorrection()
                displays = restored
                errorMessage = nil
                statusMessage = "Previous layout restored."
            }
        } catch { errorMessage = error.localizedDescription }
    }

    private func stopCorrection() {
        setCorrection(false)
        calibratedSpec = nil
    }

    func setCorrection(_ enabled: Bool) {
        correctionTask?.cancel()
        guard enabled, let ref = referenceDisplay, let target = targetDisplay, let aligned = calibratedSpec,
              let mapping = SeamMapping(reference: ref, target: target, spec: aligned) else { return }
        correctionTask = Task { [weak self] in
            var previous: CGPoint?
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(8))
                guard !Task.isCancelled, let self else { return }
                guard CGDisplayBounds(ref.id) == ref.bounds, CGDisplayBounds(target.id) == target.bounds else {
                    self.stopCorrection()
                    return
                }
                guard NSEvent.pressedMouseButtons == 0, let current = CGEvent(source: nil)?.location else {
                    previous = nil
                    continue
                }
                if let previousPoint = previous, let point = mapping.correctedCrossing(from: previousPoint, to: current) {
                    guard CGWarpMouseCursorPosition(point) == .success else {
                        self.errorMessage = "Could not move the pointer. Correction is off."
                        self.setCorrection(false)
                        return
                    }
                    previous = point
                } else { previous = current }
            }
        }
    }
}
