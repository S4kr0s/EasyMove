import AppKit
import EasyKit
import EasyMoveCore
import EasyUpdater
import ServiceManagement

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private static let accessibilitySettingsURL =
        URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!

    private var statusItem: NSStatusItem!
    /// Sparkle updates. Without SUFeedURL and SUPublicEDKey (development builds) it stays off and its item is disabled.
    private let updater = AppUpdater()
    private lazy var settings = SettingsWindowController(updater: updater)
    private let watcher = DockClickWatcher { app in WindowMover.moveWindows(of: app) }
    private lazy var monitor = PermissionMonitor(
        isTrusted: { AXIsProcessTrusted() },
        startTap: { [watcher] in watcher.start() },
        stopTap: { [watcher] in watcher.stop() }
    )

    func applicationDidFinishLaunching(_ notification: Notification) {
        migrateFromLegacyBundleIDs()
        setUpStatusItem()

        monitor.onChange = { [weak self] _ in self?.updateStatusImage() }
        // Shows the system prompt on first launch; does nothing once the user has answered it.
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
        monitor.evaluate()
        updateStatusImage()

        // Follows grants and revocations without a relaunch. The notification arrives before TCC has
        // settled, so it re-checks a moment later; the timer covers cases where no notification arrives.
        DistributedNotificationCenter.default().addObserver(
            forName: Notification.Name("com.apple.accessibility.api"), object: nil, queue: .main
        ) { [weak self] _ in
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { self?.monitor.evaluate() }
        }
        monitor.poll(every: 1)

        // After launch finishes, so the status item and the tap are up while the notice is open.
        DispatchQueue.main.async { [weak self] in self?.showLegacyCopyNoticeIfNeeded() }
    }

    // MARK: - Migration

    private func migrateFromLegacyBundleIDs() {
        do {
            try Migration.migratePreferences()
        } catch {
            NSLog("EasyMove: preference migration failed: \(error)")
        }
    }

    /// SMAppService can't read or remove another bundle's login item, and two copies would both act on
    /// one click, so EasyMove tells the user once instead of touching the old copy itself.
    private func showLegacyCopyNoticeIfNeeded() {
        let copies = Migration.legacyCopiesToAnnounce(defaults: .standard) {
            Migration.legacyCopies(
                installed: { NSWorkspace.shared.urlsForApplications(withBundleIdentifier: $0) },
                running: { id in NSRunningApplication.runningApplications(withBundleIdentifier: id).compactMap(\.bundleURL) }
            )
        }
        if Migration.shouldOfferLaunchAtLogin(defaults: .standard, legacyCopiesFound: !copies.isEmpty,
                                              launchAtLoginEnabled: SMAppService.mainApp.status == .enabled) {
            offerLaunchAtLogin()
        }
        guard !copies.isEmpty else { return }

        let alert = NSAlert()
        alert.messageText = String(localized: "An older copy of EasyMove is installed")
        let paths = Migration.noticeLines(copies).map { line in
            switch line {
            case .trash(let url): "• " + url.path
            case .quitThenTrash(let url):
                "• " + String(format: String(localized: "%@ (still running: quit it from its menu bar icon or Activity Monitor first)"), url.path)
            case .quitAndKeep(let url):
                "• " + String(format: String(localized: "%@ (the older version is still running: quit it from its menu bar icon or Activity Monitor; keep the app now at this path)"), url.path)
            }
        }.joined(separator: "\n")
        let toTrash = Migration.copiesToTrash(copies)
        if toTrash.isEmpty {
            // Only an old process still running from where this app now is: nothing to trash.
            alert.messageText = String(localized: "An older version of EasyMove is still running")
            alert.informativeText = String(format: String(localized: "Quit it, so a Dock click isn’t handled twice. If it opened at login, turn on Launch at login in EasyMove’s settings: that setting doesn’t carry over.\n\n%@"), paths)
            alert.addButton(withTitle: String(localized: "OK"))
            NSApp.activate()
            alert.runModal()
            return
        }
        alert.informativeText = String(format: String(localized: "Quit the older copy and move it to the Trash, so a Dock click isn’t handled twice. If it opens at login, turn it off first in System Settings → General → Login Items, then turn on Launch at login in EasyMove’s settings.\n\n%@"), paths)
        alert.addButton(withTitle: String(localized: "Show in Finder"))
        alert.addButton(withTitle: String(localized: "OK"))
        NSApp.activate()
        if alert.runModal() == .alertFirstButtonReturn {
            NSWorkspace.shared.activateFileViewerSelecting(toTrash)
        }
    }

    private func offerLaunchAtLogin() {
        let alert = NSAlert()
        alert.messageText = String(localized: "Open EasyMove at login?")
        alert.informativeText = String(localized: "Then Dock clicks work right after you log in. If an earlier version opened at login, turn it on here again: that setting doesn’t carry over. You can change it any time in EasyMove’s settings.")
        alert.addButton(withTitle: String(localized: "Turn On"))
        alert.addButton(withTitle: String(localized: "Not Now"))
        NSApp.activate()
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        switch LoginItem().turnOn() {
        case .enabled:
            break
        case .needsApproval:
            // Settings says how to allow it in System Settings.
            settings.show()
        case .failed(let reason):
            let failed = NSAlert()
            failed.messageText = String(localized: "Launch at login couldn’t be turned on")
            failed.informativeText = String(format: String(localized: "%@\n\nTry again later in EasyMove’s settings."),
                                           reason ?? String(localized: "macOS didn’t turn it on."))
            failed.runModal()
        }
    }

    // MARK: - Status item

    private func setUpStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        let menu = NSMenu()
        menu.delegate = self
        statusItem.menu = menu
    }

    private func updateStatusImage() {
        let symbol = monitor.state == .needsPermission ? "exclamationmark.triangle" : "rectangle.portrait.and.arrow.forward"
        let image = NSImage(systemSymbolName: symbol, accessibilityDescription: "EasyMove")
        image?.isTemplate = true
        statusItem.button?.image = image
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        monitor.evaluate()
        menu.removeAllItems()
        switch monitor.state {
        case .needsPermission:
            menu.addItem(withTitle: String(localized: "Accessibility permission needed"), action: nil, keyEquivalent: "")
            menu.addItem(withTitle: String(localized: "EasyMove needs Accessibility access to see Dock clicks and move windows."),
                         action: nil, keyEquivalent: "")
            menu.addItem(withTitle: String(localized: "If EasyMove is already on, remove it with − and add it again."),
                         action: nil, keyEquivalent: "")
            let open = NSMenuItem(title: String(localized: "Open Accessibility Settings…"),
                                  action: #selector(openAccessibilitySettings), keyEquivalent: "")
            open.target = self
            menu.addItem(open)
        case .watching:
            menu.addItem(withTitle: String(localized: "Ready to move windows"), action: nil, keyEquivalent: "")
            menu.addItem(withTitle: String(localized: "Middle-click or ⌃⌥-click a Dock icon to move its windows here."),
                         action: nil, keyEquivalent: "")
        case .waitingForTap:
            menu.addItem(withTitle: String(localized: "Waiting for Dock gestures"), action: nil, keyEquivalent: "")
        }
        menu.addItem(.separator())

        menu.addItem(AboutWindow.menuItem { [unowned self] in self.about })
        menu.addItem(updater.makeMenuItem())
        menu.addItem(Diagnostics.menuItem { [unowned self] in self.diagnosticsFields })
        menu.addItem(.separator())
        let settingsItem = NSMenuItem(title: String(localized: "Settings…"), action: #selector(openSettings), keyEquivalent: ",")
        settingsItem.target = self
        menu.addItem(settingsItem)
        menu.addItem(NSMenuItem(title: String(localized: "Quit EasyMove"),
                                action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
    }

    private var about: AboutInfo {
        AboutInfo(license: "GPL-3.0",
                  repository: URL(string: "https://github.com/S4kr0s/EasyMove")!,
                  diagnosticsFields: { [unowned self] in self.diagnosticsFields })
    }

    private var diagnosticsFields: [DiagnosticsField] {
        let state: String
        switch monitor.state {
        case .needsPermission: state = "needs permission"
        case .waitingForTap: state = "waiting for event tap"
        case .watching: state = "watching"
        }
        return [DiagnosticsField("Displays", "\(NSScreen.screens.count)"),
                DiagnosticsField("Accessibility", state),
                DiagnosticsField("Launch at login", SMAppService.mainApp.status == .enabled ? "on" : "off")]
    }

    @objc private func openSettings() {
        settings.show()
    }

    @objc private func openAccessibilitySettings() {
        NSWorkspace.shared.open(Self.accessibilitySettingsURL)
    }

}

MainActor.assumeIsolated {
    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    app.setActivationPolicy(.accessory)
    app.run()
}
