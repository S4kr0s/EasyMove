import AppKit
import EasyMoveCore

enum WindowMover {
    static func moveWindows(of app: NSRunningApplication) {
        let screens = NSScreen.screens, primaryHeight = screens.first?.frame.height ?? 0, mouse = NSEvent.mouseLocation
        guard let target = screens.first(where: { NSMouseInRect(mouse, $0.frame, false) }) ?? NSScreen.main else { return }
        let axScreens = screens.map { axScreen($0, primaryHeight) }, axTarget = axScreen(target, primaryHeight)
        let windows = (copyAttribute(AXUIElementCreateApplication(app.processIdentifier), kAXWindowsAttribute) as? [AXUIElement]) ?? []

        for window in windows {
            let subrole = copyAttribute(window, kAXSubroleAttribute) as? String
            guard subrole == kAXStandardWindowSubrole || subrole == kAXDialogSubrole,
                  copyAttribute(window, "AXFullScreen") as? Bool != true else { continue }
            if copyAttribute(window, kAXMinimizedAttribute) as? Bool == true {
                AXUIElementSetAttributeValue(window, kAXMinimizedAttribute as CFString, kCFBooleanFalse)
            }
            guard let pos = Placement.axCGPoint(copyAttribute(window, kAXPositionAttribute)),
                  let size = Placement.axCGSize(copyAttribute(window, kAXSizeAttribute)) else { continue }
            let f = Placement.place(CGRect(origin: pos, size: size), on: axTarget, screens: axScreens)
            setAX(window, kAXSizeAttribute, .cgSize, f.size)
            setAX(window, kAXPositionAttribute, .cgPoint, f.origin)
            setAX(window, kAXSizeAttribute, .cgSize, f.size)
            AXUIElementPerformAction(window, kAXRaiseAction as CFString)
        }
        app.activate()
    }

    static func axScreens() -> [Placement.Screen] {
        let screens = NSScreen.screens, h = screens.first?.frame.height ?? 0
        return screens.map { axScreen($0, h) }
    }

    private static func axScreen(_ s: NSScreen, _ h: CGFloat) -> Placement.Screen {
        Placement.Screen(frame: Placement.axRect(s.frame, primaryScreenHeight: h),
                         visibleFrame: Placement.axRect(s.visibleFrame, primaryScreenHeight: h))
    }

    static func copyAttribute(_ element: AXUIElement, _ attribute: String) -> AnyObject? {
        var value: AnyObject?
        return AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success ? value : nil
    }

    private static func setAX<T: BitwiseCopyable>(_ window: AXUIElement, _ attr: String, _ type: AXValueType, _ val: T) {
        var copy = val
        if let v = AXValueCreate(type, &copy) { AXUIElementSetAttributeValue(window, attr as CFString, v) }
    }
}
