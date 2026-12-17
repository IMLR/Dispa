import SwiftUI
import AppKit

@main
struct DispaApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var delegate
    var body: some Scene {
        Settings { EmptyView() }
            .commands {
                CommandMenu("Alignment") {
                    Button("Show Alignment Window") { delegate.showPanel() }
                        .keyboardShortcut("a", modifiers: [.command, .shift])
                }
            }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let model = AppViewModel()
    private var item: NSStatusItem?
    private lazy var panel: NSWindow = {
        let window = NSWindow(contentViewController: NSHostingController(rootView: ContentView(model: model)))
        window.styleMask = [.titled, .closable, .miniaturizable]
        window.title = "Dispa"
        window.titlebarAppearsTransparent = true
        window.isReleasedWhenClosed = false
        window.collectionBehavior = [.moveToActiveSpace]
        window.center()
        return window
    }()

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let button = item?.button {
            button.image = NSImage(systemSymbolName: "scope", accessibilityDescription: "Dispa")
            button.image?.isTemplate = true
            button.toolTip = "Open Dispa"
            button.target = self
            button.action = #selector(showPanel)
        }
        showPanel()
    }

    @objc func showPanel() {
        model.refresh()
        guard model.edgeCalibration == nil else { return }
        NSApp.activate(ignoringOtherApps: true)
        if panel.isMiniaturized { panel.deminiaturize(nil) }
        if let screen = NSScreen.screens.first(where: { $0.frame.contains(NSEvent.mouseLocation) }),
           !screen.visibleFrame.contains(panel.frame) {
            let area = screen.visibleFrame
            panel.setFrameOrigin(NSPoint(x: area.midX - panel.frame.width / 2,
                                         y: area.midY - panel.frame.height / 2))
        }
        panel.makeKeyAndOrderFront(nil)
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showPanel()
        return false
    }

    func applicationDidChangeScreenParameters(_ notification: Notification) { model.refresh() }
    func applicationDidResignActive(_ notification: Notification) { model.cancelOverlayAndRestore() }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
}
