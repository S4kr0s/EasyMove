import Foundation

/// Keeps the Dock click tap in step with the Accessibility permission: starts it once the user grants access,
/// and stops it when access is revoked, so EasyMove recovers both ways without a relaunch.
public final class PermissionMonitor {
    public enum State: Equatable, Sendable {
        /// Accessibility isn't granted (or the grant belongs to an older signature of the app).
        case needsPermission
        /// Granted, but the event tap couldn't be created yet.
        case waitingForTap
        /// Granted and the tap is running.
        case watching
    }

    public private(set) var state: State = .needsPermission
    public var onChange: ((State) -> Void)?

    private let isTrusted: () -> Bool
    private let startTap: () -> Bool
    private let stopTap: () -> Void

    public init(isTrusted: @escaping () -> Bool, startTap: @escaping () -> Bool, stopTap: @escaping () -> Void) {
        self.isTrusted = isTrusted
        self.startTap = startTap
        self.stopTap = stopTap
    }

    /// Re-checks every `interval` seconds, also while a modal alert runs (common run-loop modes), so a
    /// grant made while EasyMove shows an alert starts the tap at once.
    @discardableResult
    public func poll(every interval: TimeInterval, on runLoop: RunLoop = .main) -> Timer {
        let timer = Timer(timeInterval: interval, repeats: true) { [weak self] _ in self?.evaluate() }
        runLoop.add(timer, forMode: .common)
        return timer
    }

    /// Re-checks the permission. Call it on launch, from a timer and when the system reports an Accessibility change.
    public func evaluate() {
        let next: State
        if isTrusted() {
            next = state == .watching || startTap() ? .watching : .waitingForTap
        } else {
            if state == .watching { stopTap() }
            next = .needsPermission
        }
        guard next != state else { return }
        state = next
        onChange?(next)
    }
}
