import AppKit
import SwiftUI
import DisplayAlignCore

/// Borderless overlay panel capable of receiving keyboard shortcuts while floating across displays.
private final class KeyableOverlayWindow: NSWindow {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}

private final class OverlayHost<Content: View>: NSHostingView<Content> {
    override func resetCursorRects() { addCursorRect(bounds, cursor: .crosshair) }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// Manages synchronized borderless overlay NSWindows on the two displays.
@MainActor
final class CrossScreenOverlayController {
    private unowned let viewModel: AppViewModel
    private var windows: [KeyableOverlayWindow] = []
    private var windowDisplayIDs: [UInt32] = []
    private var eventMonitor: Any?
    private var scrollRemainder: CGFloat = 0
    private var pointerOrigin: (id: UInt32, local: CGPoint)?

    init(viewModel: AppViewModel) {
        self.viewModel = viewModel
    }

    func showOverlays() -> Bool {
        closeOverlays()

        let screens = NSScreen.screens
        guard let ref = viewModel.referenceDisplay, let target = viewModel.targetDisplay else { return false }

        guard screens.count >= 2, CGDisplayIsInMirrorSet(ref.id) == 0,
              CGDisplayIsInMirrorSet(target.id) == 0 else { return false }
        // Real multi-monitor overlays: one borderless window per screen
        for screen in screens {
            guard let screenNum = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else {
                continue
            }
            let displayID = screenNum.uint32Value
            let isRef = (displayID == ref.id)
            let isTarget = (displayID == target.id)
            guard isRef || isTarget else { continue }

            let win = makeOverlayWindow(for: screen)
            let host = OverlayHost(rootView: EdgeOverlayView(model: viewModel, reference: isRef))
            host.safeAreaRegions = []
            win.contentView = host
            win.acceptsMouseMovedEvents = true
            if isTarget {
                win.makeKeyAndOrderFront(nil)
            } else {
                win.orderFront(nil)
            }
            windows.append(win)
            windowDisplayIDs.append(displayID)
        }
        guard windows.count == 2 else { return false }
        guard let index = windowDisplayIDs.firstIndex(of: target.id) else { return false }
        let external = windows[index]
        if let location = CGEvent(source: nil)?.location,
           let source = viewModel.displays.first(where: { $0.bounds.contains(location) }) {
            pointerOrigin = (source.id, CGPoint(x: location.x - source.bounds.minX, y: location.y - source.bounds.minY))
        }
        NSApp.activate(ignoringOtherApps: true)
        guard CGWarpMouseCursorPosition(CGPoint(x: target.bounds.midX, y: target.bounds.midY)) == .success
        else { return false }
        eventMonitor = NSEvent.addLocalMonitorForEvents(
            matching: [.keyDown, .scrollWheel, .mouseMoved, .leftMouseDown, .leftMouseDragged, .leftMouseUp]
        ) { [weak self, weak external] event in
            guard let self, let external, self.viewModel.edgeCalibration != nil else { return event }
            return self.handleEdgeEvent(event, external: external) ? nil : event
        }
        return true
    }

    func closeOverlays(restorePointer: Bool = true) {
        if let eventMonitor { NSEvent.removeMonitor(eventMonitor) }
        eventMonitor = nil
        scrollRemainder = 0
        if restorePointer, let origin = pointerOrigin,
           let screen = viewModel.displays.first(where: { $0.id == origin.id }) {
            let point = CGPoint(x: screen.bounds.minX + origin.local.x, y: screen.bounds.minY + origin.local.y)
            if screen.bounds.contains(point) { CGWarpMouseCursorPosition(point) }
        }
        pointerOrigin = nil
        for win in windows {
            win.orderOut(nil)
            win.close()
        }
        windows.removeAll()
        windowDisplayIDs.removeAll()
    }

    private func makeOverlayWindow(for screen: NSScreen) -> KeyableOverlayWindow {
        let win = KeyableOverlayWindow(
            contentRect: screen.frame,
            styleMask: [.borderless],
            backing: .buffered,
            defer: false,
            screen: screen
        )
        win.setFrame(screen.frame, display: true)
        win.isReleasedWhenClosed = false
        win.level = .screenSaver
        win.isOpaque = false
        win.backgroundColor = NSColor.black.withAlphaComponent(0.32)
        win.hasShadow = false
        win.ignoresMouseEvents = false
        win.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        return win
    }

    private func handleEdgeEvent(_ event: NSEvent, external: NSWindow) -> Bool {
        guard var session = viewModel.edgeCalibration else { return false }
        switch event.type {
        case .keyDown:
            guard !event.modifierFlags.contains(.command) else { return false }
            switch event.keyCode {
            case 53: viewModel.cancelOverlayAndRestore(); return true
            case 123, 126: session.moveReference(steps: -1)
            case 124, 125: session.moveReference(steps: 1)
            case 49: session.centerReference()
            default: return true
            }
        case .scrollWheel:
            guard event.momentumPhase.isEmpty else { return true }
            let delta = abs(event.scrollingDeltaX) > abs(event.scrollingDeltaY)
                ? event.scrollingDeltaX : event.scrollingDeltaY
            scrollRemainder -= delta / (event.hasPreciseScrollingDeltas ? 30 : 1)
            let steps = Int(scrollRemainder)
            guard steps != 0 else { return true }
            scrollRemainder -= CGFloat(steps)
            session.moveReference(steps: steps)
        default:
            guard event.window === external else {
                if session.pointer != nil {
                    session.hover(nil)
                    viewModel.edgeCalibration = session
                }
                return false
            }
            // NSWindow is bottom-up; both SwiftUI and AlignmentSpec are top-down.
            let p = event.locationInWindow
            let point = CGPoint(x: p.x, y: external.frame.height - p.y)
            switch event.type {
            case .leftMouseDown:
                session.press(at: point)
            case .leftMouseUp:
                if session.release(at: point) {
                    viewModel.edgeCalibration = session
                    viewModel.confirmAndCloseOverlay()
                    return true
                }
            default:
                session.hover(point)
            }
        }
        viewModel.edgeCalibration = session
        return true
    }

}
