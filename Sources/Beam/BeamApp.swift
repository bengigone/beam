import AppKit
import BeamCore
import SwiftUI

@main
struct BeamMain {
    static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        let delegate = BeamAppDelegate()
        app.delegate = delegate
        app.run()
    }
}

@MainActor
final class BeamAppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem?
    private var updateMenuItem: NSMenuItem?
    private var panel: FloatingPanel?
    private var settingsWindow: NSWindow?
    private var keyMonitor: Any?
    private var previousApp: NSRunningApplication?
    private var clipboardTimer: Timer?
    private var updateCheckTimer: Timer?
    private var lastPasteboardChangeCount: Int = NSPasteboard.general.changeCount
    private var lastPasteboardChangedAt: Date?

    private let viewModel = BeamViewModel()
    private let hotkeyManager = HotkeyManager()
    private let toastController = ToastController()

    func applicationDidFinishLaunching(_ notification: Notification) {
        setupStatusItem()
        setupCallbacks()
        registerGlobalHotkey()
        startClipboardFreshnessTracker()
        startBackgroundUpdateChecks()
        viewModel.warmCacheInBackground()

        // Show subtle ready indicator in menu bar; open HUD if launched with --open.
        if CommandLine.arguments.contains("--open") {
            toggleHUD()
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        clipboardTimer?.invalidate()
        updateCheckTimer?.invalidate()
        hotkeyManager.unregister()
        if let keyMonitor {
            NSEvent.removeMonitor(keyMonitor)
        }
    }

    private func startBackgroundUpdateChecks() {
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(5))
            self?.viewModel.checkForUpdates(userInitiated: false)
        }
        updateCheckTimer = Timer.scheduledTimer(withTimeInterval: 1800, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.viewModel.checkForUpdates(userInitiated: false)
            }
        }
    }

    private func startClipboardFreshnessTracker() {
        lastPasteboardChangeCount = NSPasteboard.general.changeCount
        clipboardTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                let current = NSPasteboard.general.changeCount
                if current != self.lastPasteboardChangeCount {
                    self.lastPasteboardChangeCount = current
                    self.lastPasteboardChangedAt = Date()
                }
            }
        }
    }

    private func isClipboardRecent(windowSeconds: TimeInterval = 180) -> Bool {
        let current = NSPasteboard.general.changeCount
        if current != lastPasteboardChangeCount {
            lastPasteboardChangeCount = current
            lastPasteboardChangedAt = Date()
            return true
        }
        guard let changedAt = lastPasteboardChangedAt else { return false }
        return Date().timeIntervalSince(changedAt) <= windowSeconds
    }

    private func setupStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = item.button {
            button.image = BeamIcons.menuBarImage()
            button.image?.accessibilityDescription = "Beam"
        }

        let menu = NSMenu()
        let openItem = NSMenuItem(
            title: "Beam to Agent (\(viewModel.settings.hotkey.displayString))",
            action: #selector(openFromMenu),
            keyEquivalent: ""
        )
        openItem.target = self
        menu.addItem(openItem)

        let updateItem = NSMenuItem(
            title: "Update Available — Install & Relaunch",
            action: #selector(installUpdateFromMenu),
            keyEquivalent: ""
        )
        updateItem.target = self
        updateItem.isHidden = true
        menu.addItem(updateItem)
        self.updateMenuItem = updateItem

        let refreshItem = NSMenuItem(
            title: "Refresh Active Threads",
            action: #selector(refreshThreadsFromMenu),
            keyEquivalent: "r"
        )
        refreshItem.target = self
        menu.addItem(refreshItem)

        let checkUpdatesItem = NSMenuItem(
            title: "Check for Updates…",
            action: #selector(checkForUpdatesFromMenu),
            keyEquivalent: ""
        )
        checkUpdatesItem.target = self
        menu.addItem(checkUpdatesItem)

        menu.addItem(.separator())

        let settingsItem = NSMenuItem(
            title: "Settings…",
            action: #selector(openSettings),
            keyEquivalent: ","
        )
        settingsItem.target = self
        menu.addItem(settingsItem)

        menu.addItem(.separator())

        let quitItem = NSMenuItem(
            title: "Quit Beam",
            action: #selector(quitApp),
            keyEquivalent: "q"
        )
        quitItem.target = self
        menu.addItem(quitItem)

        item.menu = menu
        self.statusItem = item
    }

    private func updateMenuHotkeyLabel() {
        statusItem?.menu?.items.first?.title = "Beam to Agent (\(viewModel.settings.hotkey.displayString))"
    }

    private func setupCallbacks() {
        viewModel.onRequestDismiss = { [weak self] in
            self?.hideHUD()
        }
        viewModel.onRequestOpenSettings = { [weak self] in
            self?.hideHUD()
            self?.openSettings()
        }
        viewModel.onDispatchComplete = { [weak self] result in
            self?.handleDispatchComplete(result)
        }
        viewModel.onDispatchError = { [weak self] message in
            self?.toastController.show(message: message, isError: true)
        }
        viewModel.onHotkeyChanged = { [weak self] newHotkey in
            self?.registerGlobalHotkey(config: newHotkey)
            self?.updateMenuHotkeyLabel()
        }
        viewModel.onUpdateStateChanged = { [weak self] update in
            self?.applyUpdateIndicator(update)
        }
        viewModel.onNotifyUser = { [weak self] message, isError, url in
            let action: (() -> Void)? = url.map { targetURL in
                { NSWorkspace.shared.open(targetURL) }
            }
            self?.toastController.show(message: message, isError: isError, action: action)
        }
        viewModel.onRequestTerminateForUpdate = {
            NSApp.terminate(nil)
        }
    }

    private func applyUpdateIndicator(_ update: AvailableUpdate?) {
        let hasUpdate = update != nil
        statusItem?.button?.image = BeamIcons.menuBarImage(hasUpdate: hasUpdate)
        if let update {
            let verb = viewModel.buildInfo.canSelfUpdateFromSource ? "Install & Relaunch" : "Open Release"
            updateMenuItem?.title = "Update to \(update.displayLabel) — \(verb)"
            updateMenuItem?.isHidden = false
        } else {
            updateMenuItem?.isHidden = true
        }
    }

    private func handleDispatchComplete(_ result: DispatchResult) {
        if result.autoOpen {
            openResultTarget(result)
        }
        let hasTarget = result.openURL != nil || result.openAppBundleId != nil
        toastController.show(
            message: result.summary,
            isError: false,
            action: hasTarget ? { [weak self] in self?.openResultTarget(result) } : nil
        )
    }

    private func openResultTarget(_ result: DispatchResult) {
        let config = NSWorkspace.OpenConfiguration()
        if let bundleId = result.openAppBundleId,
           let appURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleId) {
            if let url = result.openURL {
                NSWorkspace.shared.open([url], withApplicationAt: appURL, configuration: config)
            } else {
                NSWorkspace.shared.openApplication(at: appURL, configuration: config)
            }
        } else if let url = result.openURL {
            NSWorkspace.shared.open(url)
        }
    }

    private func registerGlobalHotkey(config: HotkeyConfig? = nil) {
        let hotkey = config ?? viewModel.settings.hotkey
        hotkeyManager.register(config: hotkey) { [weak self] in
            self?.toggleHUD()
        }
    }

    @objc private func openFromMenu() {
        showHUD()
    }

    @objc private func refreshThreadsFromMenu() {
        viewModel.refreshDestinations()
    }

    @objc private func checkForUpdatesFromMenu() {
        viewModel.checkForUpdates(userInitiated: true)
    }

    @objc private func installUpdateFromMenu() {
        viewModel.installAvailableUpdate()
    }

    @objc private func openSettings() {
        if let settingsWindow {
            settingsWindow.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 540, height: 420),
            styleMask: [.titled, .closable, .miniaturizable],
            backing: .buffered,
            defer: false
        )
        window.title = "Beam Settings"
        window.center()
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: SettingsView(viewModel: viewModel))
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        self.settingsWindow = window
    }

    @objc private func quitApp() {
        NSApp.terminate(nil)
    }

    private func toggleHUD() {
        if let panel, panel.isVisible {
            hideHUD()
        } else {
            showHUD()
        }
    }

    private func showHUD() {
        // Snapshot frontmost app and clipboard BEFORE activating Beam's panel.
        let runningFront = NSWorkspace.shared.frontmostApplication
        let isSelf = runningFront?.bundleIdentifier == Bundle.main.bundleIdentifier
        if !isSelf {
            previousApp = runningFront
        }
        let targetApp = isSelf ? previousApp : runningFront
        let frontmost = targetApp.map {
            FrontmostAppSnapshot(
                name: $0.localizedName ?? "App",
                bundleIdentifier: $0.bundleIdentifier,
                pid: $0.processIdentifier
            )
        }
        let clipboard = ContextCapture.readClipboardString()
        let clipboardIsRecent = isClipboardRecent()

        if panel == nil {
            let hudView = BeamHUDView(viewModel: viewModel)
            let created = FloatingPanel(rootView: hudView)
            created.onDismiss = { [weak self] in
                self?.hideHUD(restorePreviousApp: false)
            }
            self.panel = created
        }

        viewModel.prepareForShow(
            frontmost: frontmost,
            clipboard: clipboard,
            clipboardIsRecent: clipboardIsRecent
        )

        guard let panel else { return }
        panel.positionOnActiveScreen()
        panel.alphaValue = 0
        panel.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)

        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.12
            panel.animator().alphaValue = 1
        }

        installKeyMonitor()
    }

    private func hideHUD(restorePreviousApp: Bool = true) {
        removeKeyMonitor()
        panel?.orderOut(nil)
        if restorePreviousApp, let previousApp, !previousApp.isTerminated {
            previousApp.activate()
        }
    }

    private func installKeyMonitor() {
        removeKeyMonitor()
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, let panel = self.panel, panel.isKeyWindow else {
                return event
            }
            let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)

            // Esc -> close HUD
            if event.keyCode == 53 {
                self.hideHUD()
                return nil
            }
            // Up / Down arrows -> navigate destinations when searching (keep normal cursor movement inside multiline note)
            if event.keyCode == 126 && self.viewModel.focusedField == .search {
                self.viewModel.moveSelection(delta: -1)
                return nil
            }
            if event.keyCode == 125 && self.viewModel.focusedField == .search {
                self.viewModel.moveSelection(delta: 1)
                return nil
            }
            // Tab -> toggle between Search and Instruction composer
            if event.keyCode == 48 && flags.isEmpty {
                self.viewModel.toggleFocusField()
                return nil
            }
            // Return -> Beam (Cmd+Return sends and opens; Shift+Return / Option+Return inserts a newline in the composer)
            if event.keyCode == 36 || event.keyCode == 76 {
                if flags.contains(.shift) || flags.contains(.option) {
                    if self.viewModel.focusedField == .instruction {
                        return event
                    }
                    self.viewModel.sendSelected(openAfterSend: true)
                    return nil
                }
                let openAfter = flags.contains(.command)
                self.viewModel.sendSelected(openAfterSend: openAfter ? true : nil)
                return nil
            }
            // Cmd+, -> Settings
            if flags == .command && event.charactersIgnoringModifiers == "," {
                self.hideHUD()
                self.openSettings()
                return nil
            }
            // Cmd+1..4 -> Target filter tabs
            if flags == .command {
                switch event.charactersIgnoringModifiers {
                case "1": self.viewModel.activeFilter = .all; return nil
                case "2": self.viewModel.activeFilter = .t3Code; return nil
                case "3": self.viewModel.activeFilter = .claudeCode; return nil
                case "4": self.viewModel.activeFilter = .claudeDesktop; return nil
                default: break
                }
            }
            // Option+1..5 -> Quick-pick recent Slack message (hardware keyCodes work across keyboard layouts)
            if flags == .option {
                let numberKeyCodes: [UInt16: Int] = [18: 0, 19: 1, 20: 2, 21: 3, 23: 4]
                if let idx = numberKeyCodes[event.keyCode], idx < self.viewModel.slackMessages.count {
                    self.viewModel.selectSlackMessage(self.viewModel.slackMessages[idx])
                    return nil
                }
            }
            return event
        }
    }

    private func removeKeyMonitor() {
        if let keyMonitor {
            NSEvent.removeMonitor(keyMonitor)
            self.keyMonitor = nil
        }
    }
}
