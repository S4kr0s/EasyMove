import ApplicationServices
import CoreGraphics
import Foundation

public enum Placement {
    public struct Screen: Equatable, Sendable {
        public let frame, visibleFrame: CGRect
        public init(frame: CGRect, visibleFrame: CGRect) { self.frame = frame; self.visibleFrame = visibleFrame }
    }

    public static func place(_ frame: CGRect, on target: Screen, screens: [Screen]) -> CGRect {
        let dst = target.visibleFrame, sz = CGSize(width: max(min(frame.width, dst.width), 1), height: max(min(frame.height, dst.height), 1))
        var o: CGPoint
        switch sourceScreen(for: frame, screens: screens) {
        case nil: o = CGPoint(x: dst.midX - sz.width / 2, y: dst.midY - sz.height / 2)
        case target?: o = frame.origin
        case let source?:
            let src = source.visibleFrame, fx = src.width > frame.width ? (frame.minX - src.minX) / (src.width - frame.width) : 0.5, fy = src.height > frame.height ? (frame.minY - src.minY) / (src.height - frame.height) : 0.5
            o = CGPoint(x: dst.minX + min(max(fx, 0), 1) * (dst.width - sz.width), y: dst.minY + min(max(fy, 0), 1) * (dst.height - sz.height))
        }
        return CGRect(origin: CGPoint(x: min(max(o.x, dst.minX), dst.maxX - sz.width), y: min(max(o.y, dst.minY), dst.maxY - sz.height)), size: sz)
    }

    public static func sourceScreen(for frame: CGRect, screens: [Screen]) -> Screen? {
        screens.compactMap { let o = $0.frame.intersection(frame); return o.isNull ? nil : ($0, o.width * o.height) }.max { $0.1 < $1.1 }?.0
    }
    public static func axRect(_ r: CGRect, primaryScreenHeight h: CGFloat) -> CGRect { CGRect(x: r.minX, y: h - r.maxY, width: r.width, height: r.height) }

    public static func isPointInDockBand(_ p: CGPoint, screens: [Screen], magnificationMargin m: CGFloat = 32, autoHideEdgeBand b: CGFloat = 180) -> Bool {
        guard let s = screens.first(where: { $0.frame.contains(p) }) else { return false }
        let f = s.frame, v = s.visibleFrame
        if screens.contains(where: { ($0.visibleFrame.minX - $0.frame.minX) > 1 || ($0.frame.maxX - $0.visibleFrame.maxX) > 1 || ($0.frame.maxY - $0.visibleFrame.maxY) > 1 }) {
            return (f.maxY - v.maxY > 1 && p.y >= v.maxY - m) || (v.minX - f.minX > 1 && p.x <= v.minX + m) || (f.maxX - v.maxX > 1 && p.x >= v.maxX - m)
        }
        return p.y >= f.maxY - b || p.x <= f.minX + b || p.x >= f.maxX - b
    }

    public static func axCGPoint(_ value: AnyObject?) -> CGPoint? { decodeAX(value, .cgPoint, CGPoint.zero) }
    public static func axCGSize(_ value: AnyObject?) -> CGSize? { decodeAX(value, .cgSize, CGSize.zero) }
    private static func decodeAX<T: BitwiseCopyable>(_ value: AnyObject?, _ type: AXValueType, _ initial: T) -> T? {
        guard let value, CFGetTypeID(value) == AXValueGetTypeID() else { return nil }
        let ax = unsafeBitCast(value, to: AXValue.self); guard AXValueGetType(ax) == type else { return nil }
        var out = initial; return AXValueGetValue(ax, type, &out) ? out : nil
    }
}
