import AppKit
import DisplayAlignCore

@MainActor
final class AppViewModel: ObservableObject {
    private let displayManager = DisplayManager()
    @Published private(set) var displays: [DisplayInfo] = []
    @Published private(set) var pairs: [DisplayPair] = []
    @Published private(set) var pair: DisplayPair?
    @Published private(set) var memory: LayoutMemory?
    @Published var edgeCalibration: EdgeCalibration?
    @Published var errorMessage: String?
    @Published var statusMessage = ""
    @Published private var calibratedSpec: AlignmentSpec?
    private lazy var controller = CrossScreenOverlayController(viewModel: self)
    private var pairKey: String?

    var referenceDisplay: DisplayInfo? { pair?.reference }
    var targetDisplay: DisplayInfo? { pair?.target }
    var referenceName: String {
        guard let reference = referenceDisplay, !reference.isBuiltIn else { return "Mac" }
        return reference.name
    }
    var canUndo: Bool { !displayManager.undoStack.isEmpty }
    var current: AlignmentSpec? {
        guard memory != nil, let a = referenceDisplay, let b = targetDisplay else { return nil }
        return calibratedSpec ?? AlignmentGeometry.inferSpec(reference: a, target: b)
    }

    func refresh() { load(selecting: pair?.id) }

    func select(_ id: String) {
        guard edgeCalibration == nil, id != pair?.id else { return }
        load(selecting: id)
    }

    private func load(selecting id: String?) {
        let live = displayManager.fetchPhysicalDisplays()
        let extended = live.allSatisfy { CGDisplayIsInMirrorSet($0.id) == 0 }
        let found = extended ? DisplayArrangement.pairs(in: live) : []
        let chosen = found.first { $0.id == id } ?? found.first
        let key = chosen.map { [$0.reference, $0.target].map { screen in
            let id = screen.id
            return "\(CGDisplayVendorNumber(id))-\(CGDisplayModelNumber(id))-\(CGDisplaySerialNumber(id))-\(Int(CGDisplayRotation(id)))"
        }.joined(separator: ".") }
        guard live != displays || chosen != pair || key != pairKey else { return }
        let interrupted = edgeCalibration != nil
        if interrupted { cancelOverlayAndRestore() }
        calibratedSpec = nil
        statusMessage = ""
        errorMessage = interrupted ? "Displays changed. Start alignment again." : nil
        displays = live
        pairs = found
        pair = chosen
        pairKey = key
        memory = key.map { LayoutMemory(pair: $0) }
    }

    private func ready() -> Bool {
        let before = displays
        let selected = pair
        refresh()
        return memory != nil && before == displays && selected == pair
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
            statusMessage = "Saved · \(spec.macPosition.positionLabel(of: referenceName))"
        } catch { errorMessage = error.localizedDescription }
    }

    func restore(_ edge: RelativeEdge) {
        guard ready(), let saved = memory?.layouts[edge] else { return }
        apply(saved)
    }

    func start() {
        guard edgeCalibration == nil, ready(), let target = targetDisplay else { return }
        errorMessage = nil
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
        let moves = DisplayArrangement.moves(for: VisualAlignment(reference: a, target: b, spec: spec), in: displays)
        var expected = Dictionary(uniqueKeysWithValues: displays.map { ($0.id, $0.bounds.origin) })
        expected.merge(moves) { $1 }
        do {
            if !moves.isEmpty {
                try displayManager.applyOrigins(moves, allDisplays: displays)
            }
            // A successful alignment only changes the display origins. Leave
            // pointer movement to macOS, including when the overlay closes.
            if edgeCalibration != nil {
                controller.closeOverlays(restorePointer: false)
                edgeCalibration = nil
            }
            refresh()
            guard displays.allSatisfy({ expected[$0.id] == $0.bounds.origin }) else {
                calibratedSpec = nil
                errorMessage = "macOS applied a different layout. Try again."
                return
            }
            calibratedSpec = spec
            errorMessage = nil
            statusMessage = "Aligned · \(spec.macPosition.positionLabel(of: referenceName))"
        } catch { errorMessage = error.localizedDescription }
    }

    func undo() {
        guard ready() else { return }
        do {
            if try displayManager.undoLastChange(includeSimulated: false) != nil {
                refresh()
                calibratedSpec = nil
                errorMessage = nil
                statusMessage = "Previous layout restored."
            }
        } catch { errorMessage = error.localizedDescription }
    }
}
