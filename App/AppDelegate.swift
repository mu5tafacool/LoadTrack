import AppKit
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let monitor = Monitor()
    private let menu = NSMenu()
    private var panel: NSPanel?
    private var statusItem: NSStatusItem?
    private var screenIsAsleep = false

    private let defaults = UserDefaults.standard
    private var showsPanel: Bool { defaults.bool(forKey: "showsPanel") }
    private var showsMenuBar: Bool { defaults.bool(forKey: "showsMenuBar") }
    private var size: PanelSize { PanelSize(rawValue: defaults.string(forKey: "size") ?? "") ?? .medium }

    func applicationDidFinishLaunching(_ notification: Notification) {
        defaults.register(defaults: ["showsPanel": true, "showsMenuBar": true])
        // With both displays off there would be no way to reach the app.
        if !showsPanel && !showsMenuBar { defaults.set(true, forKey: "showsMenuBar") }
        menu.delegate = self
        monitor.onUpdate = { [weak self] in self?.updateMenuBar() }

        let workspace = NSWorkspace.shared.notificationCenter
        workspace.addObserver(self, selector: #selector(screenSlept), name: NSWorkspace.screensDidSleepNotification, object: nil)
        workspace.addObserver(self, selector: #selector(screenWoke), name: NSWorkspace.screensDidWakeNotification, object: nil)
        applySettings()
    }

    /// Opening the app again brings the menu back when both displays are turned off.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        defaults.set(true, forKey: "showsMenuBar")
        applySettings()
        return false
    }

    // MARK: Displays

    private func applySettings() {
        if showsMenuBar, statusItem == nil {
            let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
            item.button?.font = .monospacedDigitSystemFont(ofSize: 10, weight: .regular)
            item.menu = menu
            // A fixed width: changing it makes macOS lay out the menu bar again.
            item.button?.title = menuTitle(cpu: 1, gpu: 1, memory: 1)
            item.length = ceil(item.button?.fittingSize.width ?? 130)
            statusItem = item
        } else if !showsMenuBar, let item = statusItem {
            NSStatusBar.system.removeStatusItem(item)
            statusItem = nil
        }

        if showsPanel {
            let panel = panel ?? makePanel()
            self.panel = panel
            // Keep the top left corner in place when the size changes.
            let top = panel.frame.maxY
            let view = PanelHostView(rootView: PanelView(monitor: monitor, size: size))
            view.menu = menu
            panel.contentView = view
            panel.setFrame(NSRect(x: panel.frame.minX, y: top - size.size.height, width: size.size.width, height: size.size.height), display: true)
            panel.orderFrontRegardless()
        } else {
            panel?.close()
            panel = nil
        }
        updateMenuBar()
        updateActivity()
    }

    private func makePanel() -> NSPanel {
        let panel = NSPanel(contentRect: NSRect(origin: .zero, size: size.size),
                            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isReleasedWhenClosed = false
        panel.isFloatingPanel = false
        panel.hidesOnDeactivate = false
        // Above the desktop icons, below all normal windows.
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.normal.rawValue - 1)
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        // Back to the corner if the saved place is on a display that is gone.
        let hasPlace = panel.setFrameUsingName("Panel") && NSScreen.screens.contains { $0.frame.intersects(panel.frame) }
        if !hasPlace, let screen = NSScreen.main?.visibleFrame {
            panel.setFrameOrigin(NSPoint(x: screen.maxX - size.size.width - 20, y: screen.maxY - size.size.height - 20))
        }
        panel.setFrameAutosaveName("Panel")
        NotificationCenter.default.addObserver(self, selector: #selector(updateActivity),
                                               name: NSWindow.didChangeOcclusionStateNotification, object: panel)
        return panel
    }

    private func updateMenuBar() {
        guard let button = statusItem?.button else { return }
        let title = menuTitle(cpu: monitor.cpu, gpu: monitor.gpu?.usage, memory: monitor.memory)
        if button.title != title { button.title = title }
    }

    private func menuTitle(cpu: Double, gpu: Double?, memory: Double) -> String {
        "CPU \(percent(cpu))  GPU \(gpu.map(percent) ?? "–")  RAM \(percent(memory))"
    }

    // MARK: Saving energy

    /// Reads nothing while nothing is visible, and the app list only while it is on screen.
    @objc private func updateActivity() {
        let panelIsVisible = panel?.occlusionState.contains(.visible) == true && !screenIsAsleep
        monitor.readsApps = panelIsVisible && size == .large
        monitor.setRunning(panelIsVisible || (showsMenuBar && !screenIsAsleep))
    }

    @objc private func screenSlept() { screenIsAsleep = true; updateActivity() }
    @objc private func screenWoke() { screenIsAsleep = false; updateActivity() }

    // MARK: Menu

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        add("Show on Desktop", #selector(togglePanel), isOn: showsPanel)
        add("Show in Menu Bar", #selector(toggleMenuBar), isOn: showsMenuBar)
        menu.addItem(.separator())
        add("Medium", #selector(useMedium), isOn: size == .medium)
        add("Large with Top Apps", #selector(useLarge), isOn: size == .large)
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit LoadTrack", action: #selector(NSApplication.terminate), keyEquivalent: "q")
    }

    private func add(_ title: String, _ action: Selector, isOn: Bool) {
        let item = menu.addItem(withTitle: title, action: action, keyEquivalent: "")
        item.target = self
        item.state = isOn ? .on : .off
    }

    @objc private func togglePanel() { set(!showsPanel, "showsPanel") }
    @objc private func toggleMenuBar() { set(!showsMenuBar, "showsMenuBar") }
    @objc private func useMedium() { set(PanelSize.medium.rawValue, "size") }
    @objc private func useLarge() { set(PanelSize.large.rawValue, "size") }

    private func set(_ value: Any, _ key: String) {
        defaults.set(value, forKey: key)
        applySettings()
    }
}
