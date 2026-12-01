import AppKit
import Combine
import Foundation
import ServiceManagement

/// Launch at login, read from SMAppService. The state can change in System Settings while EasyMove's
/// Settings window is open, so it is read again on each `refreshOn` notification (by default the app
/// becoming active or a window becoming key).
@MainActor
public final class LoginItem: ObservableObject {
    /// When the Settings window re-reads the state: coming back to EasyMove or to its window.
    public nonisolated static let refreshNotifications: [Notification.Name] = [
        NSApplication.didBecomeActiveNotification, NSWindow.didBecomeKeyNotification,
    ]

    @Published public private(set) var isEnabled: Bool
    /// Registered, but macOS waits for the user to allow it in System Settings → General → Login Items
    /// (after it was turned off there); EasyMove can't finish that itself, so Settings says how.
    @Published public private(set) var needsApproval: Bool
    /// What the Settings switch shows: on once requested, also while macOS waits for approval, so
    /// switching it off withdraws a pending request instead of registering again.
    public var isRequested: Bool { isEnabled || needsApproval }
    /// Why macOS refused the last change, until a change succeeds; Settings shows it.
    @Published public private(set) var lastFailure: String?
    private let status: () -> Bool
    private let approvalNeeded: () -> Bool
    private let apply: (Bool) throws -> Void
    private let center: NotificationCenter
    private var observers: [NSObjectProtocol] = []

    public init(status: @escaping () -> Bool = { SMAppService.mainApp.status == .enabled },
                apply: @escaping (Bool) throws -> Void = { enabled in
                    if enabled { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
                },
                approvalNeeded: @escaping () -> Bool = { SMAppService.mainApp.status == .requiresApproval },
                refreshOn names: [Notification.Name] = LoginItem.refreshNotifications,
                center: NotificationCenter = .default) {
        self.status = status
        self.approvalNeeded = approvalNeeded
        self.apply = apply
        self.center = center
        isEnabled = status()
        needsApproval = approvalNeeded()
        observers = names.map { name in
            center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.refresh() }
            }
        }
    }

    deinit {
        // NotificationCenter removal is thread-safe.
        for observer in observers { center.removeObserver(observer) }
    }

    /// Returns the error when macOS refused the change (the state is read back either way).
    @discardableResult
    public func set(_ enabled: Bool) -> Error? {
        var failure: Error?
        do {
            try apply(enabled)
        } catch {
            NSLog("EasyMove: launch-at-login change failed: \(error)")
            failure = error
        }
        lastFailure = failure.map { $0.localizedDescription }
        refresh()
        return failure
    }

    public enum TurnOnOutcome: Equatable {
        case enabled
        /// Registered, but macOS waits for the user's approval in System Settings.
        case needsApproval
        /// macOS refused it; the message says why, when macOS gave one.
        case failed(String?)
    }

    /// Turns Launch at login on and says what the user still has to do.
    public func turnOn() -> TurnOnOutcome {
        let failure = set(true)
        if isEnabled { return .enabled }
        if needsApproval { return .needsApproval }
        return .failed(failure?.localizedDescription)
    }

    public func refresh() {
        isEnabled = status()
        needsApproval = approvalNeeded()
    }

    /// Opens System Settings → General → Login Items, where a login item that needs approval is allowed.
    public static func openSystemSettings() { SMAppService.openSystemSettingsLoginItems() }
}
