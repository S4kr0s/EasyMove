import ApplicationServices
import CoreGraphics
import Foundation

/// Window placement math, Dock hit-band fast rejection, and crash-safe `AXValue` decoding.
public enum Placement {
    public struct Screen: Equatable, Sendable {
        public let frame: CGRect, visibleFrame: CGRect
        public init(frame: CGRect, visibleFrame: CGRect) { self.frame = frame; self.visibleFrame = visibleFrame }
    }

    public static func place(_ frame: CGRect, on target: Screen, screens: [Screen]) -> CGRect {
        let dst = target.visibleFrame
        let size = CGSize(width: max(min(frame.width, dst.width), 1), height: max(min(frame.height, dst.height), 1))
        var origin: CGPoint
        switch sourceScreen(for: frame, screens: screens) {
        case nil: origin = CGPoint(x: dst.midX - size.width / 2, y: dst.midY - size.height / 2)
        case target?: origin = frame.origin
        case let source?:
            let src = source.visibleFrame
            let fx = src.width > frame.width ? (frame.minX - src.minX) / (src.width - frame.width) : 0.5
            let fy = src.height > frame.height ? (frame.minY - src.minY) / (src.height - frame.height) : 0.5
            origin = CGPoint(x: dst.minX + min(max(fx, 0), 1) * (dst.width - size.width),
                             y: dst.minY + min(max(fy, 0), 1) * (dst.height - size.height))
        }
        origin.x = min(max(origin.x, dst.minX), dst.maxX - size.width)
        origin.y = min(max(origin.y, dst.minY), dst.maxY - size.height)
        return CGRect(origin: origin, size: size)
    }

    public static func sourceScreen(for frame: CGRect, screens: [Screen]) -> Screen? {
        screens.compactMap { s -> (Screen, CGFloat)? in
            let o = s.frame.intersection(frame); return o.isNull ? nil : (s, o.width * o.height)
        }.max { $0.1 < $1.1 }?.0
    }

    public static func axRect(_ rect: CGRect, primaryScreenHeight: CGFloat) -> CGRect {
        CGRect(x: rect.minX, y: primaryScreenHeight - rect.maxY, width: rect.width, height: rect.height)
    }

    public static func isPointInDockBand(_ point: CGPoint, screens: [Screen],
                                         magnificationMargin: CGFloat = 32, autoHideEdgeBand: CGFloat = 180) -> Bool {
        guard let screen = screens.first(where: { $0.frame.contains(point) }) else { return false }
        let f = screen.frame, v = screen.visibleFrame
        let hasDockInset = screens.contains { ($0.visibleFrame.minX - $0.frame.minX) > 1 || ($0.frame.maxX - $0.visibleFrame.maxX) > 1 || ($0.frame.maxY - $0.visibleFrame.maxY) > 1 }
        if hasDockInset {
            return (f.maxY - v.maxY > 1 && point.y >= v.maxY - magnificationMargin)
                || (v.minX - f.minX > 1 && point.x <= v.minX + magnificationMargin)
                || (f.maxX - v.maxX > 1 && point.x >= v.maxX - magnificationMargin)
        }
        return point.y >= f.maxY - autoHideEdgeBand || point.x <= f.minX + autoHideEdgeBand || point.x >= f.maxX - autoHideEdgeBand
    }

    public static func axCGPoint(_ value: AnyObject?) -> CGPoint? { decodeAXValue(value, .cgPoint, CGPoint.zero) }
    public static func axCGSize(_ value: AnyObject?) -> CGSize? { decodeAXValue(value, .cgSize, CGSize.zero) }

    private static func decodeAXValue<T: BitwiseCopyable>(_ value: AnyObject?, _ type: AXValueType, _ initial: T) -> T? {
        guard let value, CFGetTypeID(value) == AXValueGetTypeID() else { return nil }
        let ax = unsafeBitCast(value, to: AXValue.self)
        guard AXValueGetType(ax) == type else { return nil }
        var out = initial; return AXValueGetValue(ax, type, &out) ? out : nil
    }
}
