import AppKit
import ServiceManagement
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let monitor = Monitor()
    private let menu = NSMenu()
    private var panel: NSPanel?
    private var statusItem: NSStatusItem?
    /// The top apps below the menu bar text, while they are open.
    private var popup: NSPanel?
    private var outsideClicks: Any?
    private var lastClick = Date.distantPast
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

    func applicationWillTerminate(_ notification: Notification) { monitor.saveNetwork() }

    /// Opening the app again brings the menu back when both displays are turned off.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        defaults.set(true, forKey: "showsMenuBar")
        applySettings()
        return false
    }

    // MARK: Displays

    private func applySettings() {
        if showsMenuBar, statusItem == nil {
            let item = NSStatusBar.system.statusItem(withLength: MenuBarImage.width + 8)
            item.button?.target = self
            item.button?.action = #selector(menuBarClicked)
            item.button?.sendAction(on: [.leftMouseDown, .rightMouseDown])
            item.button?.toolTip = "Click for top apps, double-click for settings"
            statusItem = item
        } else if !showsMenuBar, let item = statusItem {
            closePopup()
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
        let rows = [("CPU", percent(monitor.cpu)), ("GPU", monitor.gpu.map { percent($0.usage) } ?? "–"),
                    ("RAM", percent(monitor.memory))]
        // The menu bar is higher on displays with a notch.
        let height = button.window?.frame.height ?? NSStatusBar.system.thickness
        let label = rows.map { "\($0) \($1)" }.joined(separator: ", ")
        guard label != button.accessibilityLabel() || height != button.image?.size.height else { return }
        button.image = MenuBarImage.make(rows: rows, height: height)
        button.setAccessibilityLabel(label)
    }

    // MARK: Menu bar clicks

    /// One click opens or closes the top apps, a double-click or right click opens the settings.
    @objc private func menuBarClicked() {
        let event = NSApp.currentEvent
        let isRightClick = event?.type == .rightMouseDown || event?.modifierFlags.contains(.control) == true
        // The first click acts at once, so there is no wait for a possible second one.
        let isDoubleClick = Date.now.timeIntervalSince(lastClick) < NSEvent.doubleClickInterval
        lastClick = isDoubleClick ? .distantPast : .now
        if isRightClick || isDoubleClick {
            closePopup()
            openMenu()
        } else if popup != nil {
            closePopup()
        } else {
            openPopup()
        }
    }

    private func openMenu() {
        // With a menu set, a click opens it at the right place. Without one, clicks come to the app.
        statusItem?.menu = menu
        statusItem?.button?.performClick(nil)
        statusItem?.menu = nil
    }

    private func openPopup() {
        guard let anchor = statusItem?.button?.window, let screen = anchor.screen ?? NSScreen.main else { return }
        let size = TopAppsView.size
        let area = screen.visibleFrame
        let x = max(area.minX + 8, min(anchor.frame.midX - size.width / 2, area.maxX - size.width - 8))
        let popup = NSPanel(contentRect: NSRect(x: x, y: anchor.frame.minY - size.height - 6, width: size.width, height: size.height),
                            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        popup.isReleasedWhenClosed = false
        popup.hidesOnDeactivate = false
        popup.level = .popUpMenu
        popup.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        popup.isOpaque = false
        popup.backgroundColor = .clear
        let view = TopAppsHostView(rootView: TopAppsView(monitor: monitor))
        view.toolTip = "Click to open Activity Monitor"
        view.onClick = { [weak self] in self?.openActivityMonitor() }
        popup.contentView = view
        popup.allowsToolTipsWhenApplicationIsInactive = true
        popup.orderFrontRegardless()
        self.popup = popup

        outsideClicks = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            MainActor.assumeIsolated {
                // A click on the menu bar text is handled by `menuBarClicked`.
                guard let self, self.statusItem?.button?.window?.frame.contains(NSEvent.mouseLocation) != true else { return }
                self.closePopup()
            }
        }
        updateActivity()
    }

    private func openActivityMonitor() {
        closePopup()
        guard let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.ActivityMonitor") else { return }
        NSWorkspace.shared.openApplication(at: app, configuration: .init())
    }

    private func closePopup() {
        guard let popup else { return }
        popup.close()
        self.popup = nil
        if let outsideClicks { NSEvent.removeMonitor(outsideClicks) }
        outsideClicks = nil
        updateActivity()
    }

    // MARK: Saving energy

    /// Reads only the network counters while nothing is visible, and the app list only while it is on screen.
    @objc private func updateActivity() {
        let panelIsVisible = panel?.occlusionState.contains(.visible) == true && !screenIsAsleep
        monitor.readsApps = (panelIsVisible && size == .large) || popup != nil
        monitor.setRunning(panelIsVisible || (showsMenuBar && !screenIsAsleep))
    }

    @objc private func screenSlept() { screenIsAsleep = true; closePopup(); updateActivity() }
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
        add("Reset Network Usage", #selector(resetNetwork), isOn: false)
        menu.addItem(.separator())
        add("Open at Login", #selector(toggleLogin), isOn: SMAppService.mainApp.status == .enabled)
        menu.addItem(withTitle: "Quit LoadTrack", action: #selector(NSApplication.terminate), keyEquivalent: "q")
    }

    private func add(_ title: String, _ action: Selector, isOn: Bool) {
        let item = menu.addItem(withTitle: title, action: action, keyEquivalent: "")
        item.target = self
        item.state = isOn ? .on : .off
    }

    @objc private func resetNetwork() { monitor.resetNetwork() }
    /// macOS keeps this setting, so it always matches System Settings.
    @objc private func toggleLogin() {
        let login = SMAppService.mainApp
        do {
            if login.status == .enabled { try login.unregister() } else { try login.register() }
        } catch {
            NSLog("Open at Login could not be changed: \(error.localizedDescription)")
        }
        // Once turned off in System Settings, it can only be turned on again there.
        if login.status == .requiresApproval { SMAppService.openSystemSettingsLoginItems() }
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
