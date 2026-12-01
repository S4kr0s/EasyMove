import AppKit
import EasyMoveCore
import EasyUpdater
import SwiftUI

/// EasyMove's Settings window: Launch at login and the updates section (automatic checks, version,
/// Check for Updates). The menu keeps only everyday commands, as the Mac Utility Line native menu asks.
@MainActor
final class SettingsWindowController {
    private let updater: AppUpdater
    private var window: NSWindow?

    init(updater: AppUpdater) { self.updater = updater }

    func show() {
        if window == nil {
            let window = NSWindow(contentViewController: NSHostingController(rootView: SettingsView(updater: updater)))
            window.title = String(localized: "EasyMove Settings")
            window.styleMask = [.titled, .closable]
            window.isReleasedWhenClosed = false
            window.center()
            self.window = window
        }
        NSApp.activate()
        window?.makeKeyAndOrderFront(nil)
    }
}

struct SettingsView: View {
    let updater: AppUpdater
    // Launch at login can change in System Settings while this window stays open; coming back re-reads it
    // (LoginItem.refreshNotifications).
    @StateObject private var loginItem = LoginItem()

    var body: some View {
        Form {
            Section {
                Toggle(String(localized: "Launch at login"),
                       isOn: Binding(get: { loginItem.isRequested }, set: { loginItem.set($0) }))
                if let failure = loginItem.lastFailure {
                    Text(String(format: String(localized: "macOS refused the change: %@"), failure))
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                if loginItem.needsApproval {
                    Text(String(localized: "macOS needs your approval: turn on EasyMove in System Settings → General → Login Items."))
                        .font(.callout)
                        .foregroundStyle(.secondary)
                    Button(String(localized: "Open Login Items")) { LoginItem.openSystemSettings() }
                }
            }
            Section(String(localized: "Updates")) {
                UpdateSettings(updater)
            }
        }
        .formStyle(.grouped)
        .frame(width: 400)
        .fixedSize()
        .onAppear { loginItem.refresh() }
    }
}
