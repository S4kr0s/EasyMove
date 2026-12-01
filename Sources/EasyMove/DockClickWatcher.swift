import AppKit

/// Intercepts a special click on a Dock app icon and reports which app was clicked.
///
/// Gestures (both chosen because the Dock doesn't use them itself):
///   - middle-click on a Dock icon
///   - Control+Option+click on a Dock icon
final class DockClickWatcher {
    static let modifierGesture: CGEventFlags = [.maskControl, .maskAlternate]
    private static let relevantModifiers: CGEventFlags = [.maskControl, .maskAlternate, .maskCommand, .maskShift]

    private let onDockAppClick: (NSRunningApplication) -> Void
    private var tap: CFMachPort?
    private var source: CFRunLoopSource?
    private var swallowNextUp: CGEventType?

    init(onDockAppClick: @escaping (NSRunningApplication) -> Void) {
        self.onDockAppClick = onDockAppClick
    }

    /// Returns false if the tap couldn't be created (usually: Accessibility not granted yet).
    @discardableResult
    func start() -> Bool {
        if tap != nil { return true }
        let types: [CGEventType] = [.leftMouseDown, .leftMouseUp, .otherMouseDown, .otherMouseUp]
        let mask = types.reduce(CGEventMask(0)) { $0 | (1 << $1.rawValue) }
        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: mask,
            callback: { _, type, event, userInfo in
                let watcher = Unmanaged<DockClickWatcher>.fromOpaque(userInfo!).takeUnretainedValue()
                return watcher.handle(type: type, event: event)
            },
            userInfo: Unmanaged.passUnretained(self).toOpaque()
        ) else { return false }

        self.tap = tap
        let source = CFMachPortCreateRunLoopSource(nil, tap, 0)
        self.source = source
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        return true
    }

    /// Removes the tap, for example after Accessibility access was revoked. `start()` can create it again.
    func stop() {
        guard let tap else { return }
        CGEvent.tapEnable(tap: tap, enable: false)
        if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
        CFMachPortInvalidate(tap)
        self.tap = nil
        source = nil
        swallowNextUp = nil
    }

    private func handle(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        switch type {
        case .tapDisabledByTimeout, .tapDisabledByUserInput:
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            return Unmanaged.passUnretained(event)

        case .leftMouseUp, .otherMouseUp:
            if swallowNextUp == type {
                swallowNextUp = nil
                return nil
            }
            return Unmanaged.passUnretained(event)

        case .leftMouseDown, .otherMouseDown:
            let isMiddle = type == .otherMouseDown && event.getIntegerValueField(.mouseEventButtonNumber) == 2
            let isModifierClick = type == .leftMouseDown
                && event.flags.intersection(Self.relevantModifiers) == Self.modifierGesture
            guard isMiddle || isModifierClick,
                  let app = DockHitTester.app(at: event.location) else {
                return Unmanaged.passUnretained(event)
            }
            swallowNextUp = type == .leftMouseDown ? .leftMouseUp : .otherMouseUp
            DispatchQueue.main.async { [onDockAppClick] in onDockAppClick(app) }
            return nil

        default:
            return Unmanaged.passUnretained(event)
        }
    }
}

/// Finds the running app whose Dock icon is at a given screen point (CG/AX coordinates).
enum DockHitTester {
    static func app(at point: CGPoint) -> NSRunningApplication? {
        guard let dock = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock").first
        else { return nil }
        let dockElement = AXUIElementCreateApplication(dock.processIdentifier)
        var hit: AXUIElement?
        guard AXUIElementCopyElementAtPosition(dockElement, Float(point.x), Float(point.y), &hit) == .success,
              let item = hit,
              WindowMover.copyAttribute(item, kAXSubroleAttribute) as? String == "AXApplicationDockItem",
              let url = WindowMover.copyAttribute(item, kAXURLAttribute) as? URL
        else { return nil }

        let running = NSWorkspace.shared.runningApplications
        if let bundleID = Bundle(url: url)?.bundleIdentifier,
           let app = running.first(where: { $0.bundleIdentifier == bundleID }) {
            return app
        }
        let path = url.resolvingSymlinksInPath().standardizedFileURL.path
        return running.first { $0.bundleURL?.resolvingSymlinksInPath().standardizedFileURL.path == path }
    }
}
