import AppKit
import EasyKit
import EasyMoveCore
import EasyUpdater
import ServiceManagement

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private static let accessibilityURL = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!
    private static let repoURL = URL(string: "https://github.com/S4kr0s/EasyMove")!

    private var statusItem: NSStatusItem!, axObserver: NSObjectProtocol?
    private lazy var updater = AppUpdater()
    private lazy var settings = SettingsWindowController(updater: updater)
    private let watcher = DockClickWatcher { WindowMover.moveWindows(of: $0) }
    private lazy var monitor = PermissionMonitor(isTrusted: { AXIsProcessTrusted() },
                                                 startTap: { [watcher] in watcher.start() },
                                                 stopTap: { [watcher] in watcher.stop() })

    deinit { if let axObserver { DistributedNotificationCenter.default().removeObserver(axObserver) } }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let migrated = (try? Migration.migratePreferences()) ?? []
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        let menu = NSMenu(); menu.delegate = self; statusItem.menu = menu

        monitor.onChange = { [weak self] _ in self?.updateStatusImage() }
        _ = AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary)
        monitor.evaluate(); updateStatusImage()

        axObserver = DistributedNotificationCenter.default().addObserver(
            forName: Notification.Name("com.apple.accessibility.api"), object: nil, queue: .main
        ) { [weak self] _ in DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { self?.monitor.evaluate() } }
        monitor.poll(every: 1)

        DispatchQueue.main.async { [weak self] in self?.checkLegacyAndLoginAsync(migrated: !migrated.isEmpty) }
    }

    private func runAlert(_ title: String, _ info: String, buttons: [String]) -> NSApplication.ModalResponse {
        let a = NSAlert(); a.messageText = title; a.informativeText = info
        buttons.forEach { a.addButton(withTitle: $0) }
        NSApp.activate(); return a.runModal()
    }

    private func checkLegacyAndLoginAsync(migrated: Bool) {
        let runningLegacy = Migration.legacyDomains.contains { !NSRunningApplication.runningApplications(withBundleIdentifier: $0).isEmpty }
        guard !UserDefaults.standard.bool(forKey: Migration.launchAtLoginOfferedKey) || migrated || runningLegacy else { return }
        Task.detached(priority: .utility) {
            let copies = Migration.legacyCopiesToAnnounce(defaults: .standard) {
                Migration.legacyCopies(
                    installed: { NSWorkspace.shared.urlsForApplications(withBundleIdentifier: $0) },
                    running: { NSRunningApplication.runningApplications(withBundleIdentifier: $0).compactMap(\.bundleURL) }
                )
            }
            await MainActor.run { [weak self] in self?.presentNotices(copies) }
        }
    }

    private func presentNotices(_ copies: [Migration.LegacyCopy]) {
        if Migration.shouldOfferLaunchAtLogin(defaults: .standard, legacyCopiesFound: !copies.isEmpty,
                                              launchAtLoginEnabled: SMAppService.mainApp.status == .enabled) {
            if runAlert(String(localized: "Open EasyMove at login?"),
                        String(localized: "Then Dock clicks work right after you log in. If an earlier version opened at login, turn it on here again: that setting doesn’t carry over. You can change it any time in EasyMove’s settings."),
                        buttons: [String(localized: "Turn On"), String(localized: "Not Now")]) == .alertFirstButtonReturn {
                switch LoginItem().turnOn() {
                case .enabled: break
                case .needsApproval: settings.show()
                case .failed(let reason):
                    _ = runAlert(String(localized: "Launch at login couldn’t be turned on"),
                                 String(format: String(localized: "%@\n\nTry again later in EasyMove’s settings."), reason ?? String(localized: "macOS didn’t turn it on.")),
                                 buttons: [])
                }
            }
        }
        guard !copies.isEmpty else { return }
        let paths = Migration.noticeLines(copies).map { line in
            switch line {
            case .trash(let u): "• " + u.path
            case .quitThenTrash(let u): "• " + String(format: String(localized: "%@ (still running: quit it from its menu bar icon or Activity Monitor first)"), u.path)
            case .quitAndKeep(let u): "• " + String(format: String(localized: "%@ (the older version is still running: quit it from its menu bar icon or Activity Monitor; keep the app now at this path)"), u.path)
            }
        }.joined(separator: "\n")

        let toTrash = Migration.copiesToTrash(copies)
        if toTrash.isEmpty {
            _ = runAlert(String(localized: "An older version of EasyMove is still running"),
                         String(format: String(localized: "Quit it, so a Dock click isn’t handled twice. If it opened at login, turn on Launch at login in EasyMove’s settings: that setting doesn’t carry over.\n\n%@"), paths),
                         buttons: [String(localized: "OK")])
        } else if runAlert(String(localized: "An older copy of EasyMove is installed"),
                           String(format: String(localized: "Quit the older copy and move it to the Trash, so a Dock click isn’t handled twice. If it opens at login, turn it off first in System Settings → General → Login Items, then turn on Launch at login in EasyMove’s settings.\n\n%@"), paths),
                           buttons: [String(localized: "Show in Finder"), String(localized: "OK")]) == .alertFirstButtonReturn {
            NSWorkspace.shared.activateFileViewerSelecting(toTrash)
        }
    }

    private func updateStatusImage() {
        let image = NSImage(systemSymbolName: monitor.state == .needsPermission ? "exclamationmark.triangle" : "rectangle.portrait.and.arrow.forward",
                            accessibilityDescription: "EasyMove")
        image?.isTemplate = true; statusItem.button?.image = image
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        monitor.evaluate(); menu.removeAllItems()
        func add(_ title: String, _ action: Selector? = nil, _ key: String = "", target: AnyObject? = nil) {
            let item = NSMenuItem(title: title, action: action, keyEquivalent: key); item.target = target; menu.addItem(item)
        }
        switch monitor.state {
        case .needsPermission:
            [String(localized: "Accessibility permission needed"),
             String(localized: "EasyMove needs Accessibility access to see Dock clicks and move windows."),
             String(localized: "If EasyMove is already on, remove it with − and add it again.")].forEach { add($0) }
            add(String(localized: "Open Accessibility Settings…"), #selector(openAccessibilitySettings), target: self)
        case .watching:
            add(String(localized: "Ready to move windows"))
            add(String(localized: "Middle-click or ⌃⌥-click a Dock icon to move its windows here."))
        case .waitingForTap:
            add(String(localized: "Waiting for Dock gestures"))
        }
        menu.addItem(.separator())
        menu.addItem(AboutWindow.menuItem { [weak self] in self?.about ?? AboutInfo(license: "GPL-3.0", repository: Self.repoURL) })
        menu.addItem(updater.makeMenuItem())
        menu.addItem(Diagnostics.menuItem { [weak self] in self?.diagnosticsFields ?? [] })
        menu.addItem(.separator())
        add(String(localized: "Settings…"), #selector(openSettings), ",", target: self)
        add(String(localized: "Quit EasyMove"), #selector(NSApplication.terminate(_:)), "q")
    }

    private var about: AboutInfo { AboutInfo(license: "GPL-3.0", repository: Self.repoURL, diagnosticsFields: { [weak self] in self?.diagnosticsFields ?? [] }) }
    private var diagnosticsFields: [DiagnosticsField] {
        let s = switch monitor.state { case .needsPermission: "needs permission"; case .waitingForTap: "waiting for event tap"; case .watching: "watching" }
        return [DiagnosticsField("Displays", "\(NSScreen.screens.count)"), DiagnosticsField("Accessibility", s),
                DiagnosticsField("Launch at login", SMAppService.mainApp.status == .enabled ? "on" : "off")]
    }

    @objc private func openSettings() { settings.show() }
    @objc private func openAccessibilitySettings() { NSWorkspace.shared.open(Self.accessibilityURL) }
}

MainActor.assumeIsolated {
    let app = NSApplication.shared, delegate = AppDelegate()
    app.delegate = delegate; app.setActivationPolicy(.accessory); app.run()
}
