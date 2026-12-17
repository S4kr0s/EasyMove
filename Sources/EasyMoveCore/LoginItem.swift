import AppKit
import Combine
import Foundation
import ServiceManagement

@MainActor
public final class LoginItem: ObservableObject {
    public nonisolated static let refreshNotifications: [Notification.Name] = [
        NSApplication.didBecomeActiveNotification, NSWindow.didBecomeKeyNotification,
    ]
    public enum TurnOnOutcome: Equatable { case enabled, needsApproval, failed(String?) }

    @Published public private(set) var isEnabled = false
    @Published public private(set) var needsApproval = false
    @Published public private(set) var lastFailure: String?
    public var isRequested: Bool { isEnabled || needsApproval }

    private let readState: () -> (Bool, Bool), apply: (Bool) throws -> Void, center: NotificationCenter
    private var observers: [NSObjectProtocol] = []

    public init(status: (() -> Bool)? = nil,
                apply: @escaping (Bool) throws -> Void = { $0 ? try SMAppService.mainApp.register() : try SMAppService.mainApp.unregister() },
                approvalNeeded: (() -> Bool)? = nil,
                refreshOn names: [Notification.Name] = LoginItem.refreshNotifications,
                center: NotificationCenter = .default) {
        self.apply = apply; self.center = center
        if status == nil && approvalNeeded == nil {
            readState = { let s = SMAppService.mainApp.status; return (s == .enabled, s == .requiresApproval) }
        } else {
            let s = status ?? { SMAppService.mainApp.status == .enabled }
            let a = approvalNeeded ?? { SMAppService.mainApp.status == .requiresApproval }
            readState = { (s(), a()) }
        }
        refresh()
        observers = names.map { name in
            center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in MainActor.assumeIsolated { self?.refresh() } }
        }
    }

    deinit { observers.forEach(center.removeObserver) }

    @discardableResult
    public func set(_ enabled: Bool) -> Error? {
        var failure: Error?
        do { try apply(enabled) } catch { NSLog("EasyMove: launch-at-login change failed: \(error)"); failure = error }
        lastFailure = failure?.localizedDescription; refresh(); return failure
    }

    public func turnOn() -> TurnOnOutcome {
        let failure = set(true)
        return isEnabled ? .enabled : (needsApproval ? .needsApproval : .failed(failure?.localizedDescription))
    }

    public func refresh() { (isEnabled, needsApproval) = readState() }
    public static func openSystemSettings() { SMAppService.openSystemSettingsLoginItems() }
}
