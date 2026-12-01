import CoreGraphics

/// Where a moved window lands. All rects are in AX coordinates (top-left origin of the primary screen),
/// so the math has no AppKit dependency and can be tested with any display layout.
public enum Placement {
    public struct Screen: Equatable, Sendable {
        /// The whole display.
        public let frame: CGRect
        /// The display minus the menu bar and the Dock.
        public let visibleFrame: CGRect

        public init(frame: CGRect, visibleFrame: CGRect) {
            self.frame = frame
            self.visibleFrame = visibleFrame
        }
    }

    /// Keeps the window's relative position from its source screen, shrinks it if it doesn't fit,
    /// and centers windows that are on no screen (for example left behind by a disconnected display).
    public static func place(_ frame: CGRect, on target: Screen, screens: [Screen]) -> CGRect {
        let dst = target.visibleFrame
        var size = CGSize(width: min(frame.width, dst.width), height: min(frame.height, dst.height))
        size = CGSize(width: max(size.width, 1), height: max(size.height, 1))

        var origin: CGPoint
        switch sourceScreen(for: frame, screens: screens) {
        case nil:
            origin = CGPoint(x: dst.midX - size.width / 2, y: dst.midY - size.height / 2)
        case target?: // already there; just clamp below
            origin = frame.origin
        case let source?:
            let src = source.visibleFrame
            let fx = src.width > frame.width ? (frame.minX - src.minX) / (src.width - frame.width) : 0.5
            let fy = src.height > frame.height ? (frame.minY - src.minY) / (src.height - frame.height) : 0.5
            origin = CGPoint(x: dst.minX + clamp01(fx) * (dst.width - size.width),
                             y: dst.minY + clamp01(fy) * (dst.height - size.height))
        }
        origin.x = min(max(origin.x, dst.minX), dst.maxX - size.width)
        origin.y = min(max(origin.y, dst.minY), dst.maxY - size.height)
        return CGRect(origin: origin, size: size)
    }

    /// The screen with the largest overlap with the window, or nil if the window is on no screen.
    public static func sourceScreen(for frame: CGRect, screens: [Screen]) -> Screen? {
        var best: (screen: Screen, area: CGFloat)?
        for screen in screens {
            let overlap = screen.frame.intersection(frame)
            guard !overlap.isNull else { continue }
            let area = overlap.width * overlap.height
            if area > (best?.area ?? 0) { best = (screen, area) }
        }
        return best?.screen
    }

    /// Converts a Cocoa rect (bottom-left origin) to AX coordinates (top-left origin). The transform is its own inverse.
    public static func axRect(_ rect: CGRect, primaryScreenHeight: CGFloat) -> CGRect {
        CGRect(x: rect.minX, y: primaryScreenHeight - rect.maxY, width: rect.width, height: rect.height)
    }

    private static func clamp01(_ v: CGFloat) -> CGFloat { min(max(v, 0), 1) }
}
