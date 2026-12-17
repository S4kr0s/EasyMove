import AppKit
import EasyMoveCore
import EasyUpdater
import SwiftUI

@MainActor
final class SettingsWindowController: NSObject, NSWindowDelegate {
    private let updater: AppUpdater
    private var window: NSWindow?
    init(updater: AppUpdater) { self.updater = updater }
    func windowWillClose(_ notification: Notification) { window = nil }

    func show() {
        if window == nil {
            let w = NSWindow(contentViewController: NSHostingController(rootView: SettingsView(updater: updater)))
            w.title = String(localized: "EasyMove Settings"); w.styleMask = [.titled, .closable]
            w.isReleasedWhenClosed = false; w.delegate = self; w.center()
            window = w
        }
        NSApp.activate(); window?.makeKeyAndOrderFront(nil)
    }
}

struct SettingsView: View {
    let updater: AppUpdater
    @StateObject private var loginItem = LoginItem()

    var body: some View {
        Form {
            Section {
                Toggle(String(localized: "Launch at login"), isOn: Binding(get: { loginItem.isRequested }, set: { loginItem.set($0) }))
                if let failure = loginItem.lastFailure {
                    Text(String(format: String(localized: "macOS refused the change: %@"), failure)).font(.callout).foregroundStyle(.secondary)
                }
                if loginItem.needsApproval {
                    Text(String(localized: "macOS needs your approval: turn on EasyMove in System Settings → General → Login Items.")).font(.callout).foregroundStyle(.secondary)
                    Button(String(localized: "Open Login Items")) { LoginItem.openSystemSettings() }
                }
            }
            Section(String(localized: "Updates")) { UpdateSettings(updater) }
        }
        .formStyle(.grouped).frame(width: 400).fixedSize().onAppear { loginItem.refresh() }
    }
}
