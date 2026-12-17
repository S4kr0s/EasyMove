import AppKit
import EasyMoveCore

/// Intercepts middle-click and ⌃⌥-click on Dock app icons with zero-IPC fast rejection outside the Dock band.
final class DockClickWatcher {
    static let modifierGesture: CGEventFlags = [.maskControl, .maskAlternate]
    private static let relevantModifiers: CGEventFlags = [.maskControl, .maskAlternate, .maskCommand, .maskShift]

    private let onDockAppClick: (NSRunningApplication) -> Void
    private var tap: CFMachPort?, source: CFRunLoopSource?, swallowNextUp: CGEventType?
    private var cachedScreens: [Placement.Screen]?, screenObserver: NSObjectProtocol?

    init(onDockAppClick: @escaping (NSRunningApplication) -> Void) {
        self.onDockAppClick = onDockAppClick
        screenObserver = NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in self?.cachedScreens = nil }
    }
    deinit { stop(); if let screenObserver { NotificationCenter.default.removeObserver(screenObserver) } }

    @discardableResult
    func start() -> Bool {
        if tap != nil { return true }
        let mask: CGEventMask = [CGEventType.leftMouseDown, .leftMouseUp, .otherMouseDown, .otherMouseUp].reduce(0) { $0 | (1 << $1.rawValue) }
        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap, eventsOfInterest: mask,
            callback: { _, type, event, userInfo in
                guard let userInfo else { return Unmanaged.passUnretained(event) }
                return Unmanaged<DockClickWatcher>.fromOpaque(userInfo).takeUnretainedValue().handle(type: type, event: event)
            },
            userInfo: Unmanaged.passUnretained(self).toOpaque()
        ) else { return false }
        self.tap = tap
        let source = CFMachPortCreateRunLoopSource(nil, tap, 0); self.source = source
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes); CGEvent.tapEnable(tap: tap, enable: true)
        return true
    }

    func stop() {
        guard let tap else { return }
        CGEvent.tapEnable(tap: tap, enable: false)
        if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
        CFMachPortInvalidate(tap); self.tap = nil; source = nil; swallowNextUp = nil
    }

    private func handle(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        switch type {
        case .tapDisabledByTimeout, .tapDisabledByUserInput:
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
        case .leftMouseUp, .otherMouseUp:
            if swallowNextUp == type { swallowNextUp = nil; return nil }
        case .leftMouseDown, .otherMouseDown:
            let isMiddle = type == .otherMouseDown && event.getIntegerValueField(.mouseEventButtonNumber) == 2
            let isMod = type == .leftMouseDown && event.flags.intersection(Self.relevantModifiers) == Self.modifierGesture
            let screens = cachedScreens ?? { let s = WindowMover.axScreens(); cachedScreens = s; return s }()
            if (isMiddle || isMod), Placement.isPointInDockBand(event.location, screens: screens),
               let app = DockHitTester.app(at: event.location) {
                swallowNextUp = type == .leftMouseDown ? .leftMouseUp : .otherMouseUp
                DispatchQueue.main.async { [onDockAppClick] in onDockAppClick(app) }
                return nil
            }
        default: break
        }
        return Unmanaged.passUnretained(event)
    }
}

enum DockHitTester {
    private static var dockPID: pid_t?, bundleIDCache: [URL: String] = [:]

    static func app(at point: CGPoint) -> NSRunningApplication? {
        let pid = dockPID.flatMap { kill($0, 0) == 0 ? $0 : nil }
            ?? NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock").first?.processIdentifier
        dockPID = pid; guard let pid else { return nil }
        var hit: AXUIElement?
        let err = AXUIElementCopyElementAtPosition(AXUIElementCreateApplication(pid), Float(point.x), Float(point.y), &hit)
        if err == .invalidUIElement || err == .cannotComplete { dockPID = nil }
        guard err == .success, let item = hit,
              WindowMover.copyAttribute(item, kAXSubroleAttribute) as? String == "AXApplicationDockItem",
              let url = WindowMover.copyAttribute(item, kAXURLAttribute) as? URL else { return nil }

        let running = NSWorkspace.shared.runningApplications
        if let direct = running.first(where: { $0.bundleURL == url }) { return direct }
        let id = bundleIDCache[url] ?? Bundle(url: url)?.bundleIdentifier.map {
            if bundleIDCache.count >= 128 { bundleIDCache.removeAll() }; bundleIDCache[url] = $0; return $0
        }
        if let id, let app = running.first(where: { $0.bundleIdentifier == id }) { return app }
        let path = url.resolvingSymlinksInPath().standardizedFileURL.path
        return running.first { $0.bundleURL?.resolvingSymlinksInPath().standardizedFileURL.path == path }
    }
}
