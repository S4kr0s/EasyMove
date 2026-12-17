import Foundation

/// Event-driven Accessibility monitor: polls only while waiting for permission/tap, stops immediately once `.watching`.
public final class PermissionMonitor {
    public enum State: Equatable, Sendable { case needsPermission, waitingForTap, watching }
    public private(set) var state: State = .needsPermission
    public var onChange: ((State) -> Void)?
    public var isPolling: Bool { timer?.isValid == true }

    private let isTrusted: () -> Bool, startTap: () -> Bool, stopTap: () -> Void
    private var timer: Timer?, pollInterval: TimeInterval?, pollRunLoop: RunLoop?

    public init(isTrusted: @escaping () -> Bool, startTap: @escaping () -> Bool, stopTap: @escaping () -> Void) {
        self.isTrusted = isTrusted; self.startTap = startTap; self.stopTap = stopTap
    }
    deinit { stopPolling() }

    @discardableResult
    public func poll(every interval: TimeInterval, on runLoop: RunLoop = .main) -> Timer {
        pollInterval = interval; pollRunLoop = runLoop; stopPolling()
        let t = Timer(timeInterval: interval, repeats: true) { [weak self] _ in self?.evaluate() }
        if state != .watching { runLoop.add(t, forMode: .common); timer = t } else { t.invalidate() }
        return t
    }

    public func stopPolling() { timer?.invalidate(); timer = nil }

    public func evaluate() {
        let next: State = isTrusted()
            ? (state == .watching || startTap() ? .watching : .waitingForTap)
            : { if state == .watching { stopTap() }; return .needsPermission }()
        if next == .watching { stopPolling() } else if timer == nil, let i = pollInterval, let rl = pollRunLoop {
            let t = Timer(timeInterval: i, repeats: true) { [weak self] _ in self?.evaluate() }
            rl.add(t, forMode: .common); timer = t
        }
        guard next != state else { return }
        state = next; onChange?(next)
    }
}
