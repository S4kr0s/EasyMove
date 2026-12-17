import AppKit
import EasyMoveCore

enum WindowMover {
    static func moveWindows(of app: NSRunningApplication) {
        let screens = NSScreen.screens, h = screens.first?.frame.height ?? 0, mouse = NSEvent.mouseLocation
        guard let target = screens.first(where: { NSMouseInRect(mouse, $0.frame, false) }) ?? NSScreen.main else { return }
        let axScreens = screens.map { axScreen($0, h) }, axTarget = axScreen(target, h)
        for w in (copyAttribute(AXUIElementCreateApplication(app.processIdentifier), kAXWindowsAttribute) as? [AXUIElement]) ?? [] {
            let sub = copyAttribute(w, kAXSubroleAttribute) as? String
            guard sub == kAXStandardWindowSubrole || sub == kAXDialogSubrole, copyAttribute(w, "AXFullScreen") as? Bool != true else { continue }
            if copyAttribute(w, kAXMinimizedAttribute) as? Bool == true { AXUIElementSetAttributeValue(w, kAXMinimizedAttribute as CFString, kCFBooleanFalse) }
            guard let pos = Placement.axCGPoint(copyAttribute(w, kAXPositionAttribute)), let size = Placement.axCGSize(copyAttribute(w, kAXSizeAttribute)) else { continue }
            let f = Placement.place(CGRect(origin: pos, size: size), on: axTarget, screens: axScreens)
            setAX(w, kAXSizeAttribute, .cgSize, f.size); setAX(w, kAXPositionAttribute, .cgPoint, f.origin); setAX(w, kAXSizeAttribute, .cgSize, f.size)
            AXUIElementPerformAction(w, kAXRaiseAction as CFString)
        }
        app.activate()
    }
    static func axScreens() -> [Placement.Screen] { let s = NSScreen.screens, h = s.first?.frame.height ?? 0; return s.map { axScreen($0, h) } }
    private static func axScreen(_ s: NSScreen, _ h: CGFloat) -> Placement.Screen { Placement.Screen(frame: Placement.axRect(s.frame, primaryScreenHeight: h), visibleFrame: Placement.axRect(s.visibleFrame, primaryScreenHeight: h)) }
    static func copyAttribute(_ el: AXUIElement, _ attr: String) -> AnyObject? { var v: AnyObject?; return AXUIElementCopyAttributeValue(el, attr as CFString, &v) == .success ? v : nil }
    private static func setAX<T: BitwiseCopyable>(_ w: AXUIElement, _ attr: String, _ type: AXValueType, _ val: T) { var copy = val; if let v = AXValueCreate(type, &copy) { AXUIElementSetAttributeValue(w, attr as CFString, v) } }
}
