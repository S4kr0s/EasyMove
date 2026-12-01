import AppKit
import EasyMoveCore

/// Moves all windows of an app onto the screen that currently contains the mouse pointer.
enum WindowMover {
    static func moveWindows(of app: NSRunningApplication) {
        guard let target = screenUnderMouse() else { return }
        let axApp = AXUIElementCreateApplication(app.processIdentifier)
        let windows = (copyAttribute(axApp, kAXWindowsAttribute) as? [AXUIElement]) ?? []

        for window in windows {
            let subrole = copyAttribute(window, kAXSubroleAttribute) as? String
            guard subrole == kAXStandardWindowSubrole || subrole == kAXDialogSubrole else { continue }
            if copyAttribute(window, "AXFullScreen") as? Bool == true { continue }
            if copyAttribute(window, kAXMinimizedAttribute) as? Bool == true {
                AXUIElementSetAttributeValue(window, kAXMinimizedAttribute as CFString, kCFBooleanFalse)
            }
            guard let frame = frame(of: window) else { continue }
            let newFrame = place(frame, on: target)
            setSize(window, newFrame.size)
            setPosition(window, newFrame.origin)
            setSize(window, newFrame.size) // some apps clamp size against the old screen first
            AXUIElementPerformAction(window, kAXRaiseAction as CFString)
        }
        app.activate()
    }

    // MARK: - Geometry (AX coordinates: top-left origin of the primary screen)

    private static func place(_ frame: CGRect, on target: NSScreen) -> CGRect {
        Placement.place(frame, on: axScreen(target), screens: NSScreen.screens.map(axScreen))
    }

    static func screenUnderMouse() -> NSScreen? {
        let p = NSEvent.mouseLocation
        return NSScreen.screens.first { NSMouseInRect(p, $0.frame, false) } ?? NSScreen.main
    }

    private static func axScreen(_ screen: NSScreen) -> Placement.Screen {
        let primaryHeight = NSScreen.screens.first?.frame.height ?? 0
        return Placement.Screen(frame: Placement.axRect(screen.frame, primaryScreenHeight: primaryHeight),
                                visibleFrame: Placement.axRect(screen.visibleFrame, primaryScreenHeight: primaryHeight))
    }

    // MARK: - AX helpers

    static func copyAttribute(_ element: AXUIElement, _ attribute: String) -> AnyObject? {
        var value: AnyObject?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success else { return nil }
        return value
    }

    private static func frame(of window: AXUIElement) -> CGRect? {
        guard let posValue = copyAttribute(window, kAXPositionAttribute),
              let sizeValue = copyAttribute(window, kAXSizeAttribute) else { return nil }
        var pos = CGPoint.zero, size = CGSize.zero
        AXValueGetValue(posValue as! AXValue, .cgPoint, &pos)
        AXValueGetValue(sizeValue as! AXValue, .cgSize, &size)
        return CGRect(origin: pos, size: size)
    }

    private static func setPosition(_ window: AXUIElement, _ point: CGPoint) {
        var p = point
        if let v = AXValueCreate(.cgPoint, &p) {
            AXUIElementSetAttributeValue(window, kAXPositionAttribute as CFString, v)
        }
    }

    private static func setSize(_ window: AXUIElement, _ size: CGSize) {
        var s = size
        if let v = AXValueCreate(.cgSize, &s) {
            AXUIElementSetAttributeValue(window, kAXSizeAttribute as CFString, v)
        }
    }
}
