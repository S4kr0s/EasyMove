import ApplicationServices
import CoreGraphics
import EasyMoveCore
import XCTest

/// Layouts in AX coordinates (top-left origin of the primary display, y grows downwards).
final class PlacementTests: XCTestCase {
    private func screen(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, menuBar: CGFloat = 25, dock: CGFloat = 0) -> Placement.Screen {
        Placement.Screen(frame: CGRect(x: x, y: y, width: w, height: h),
                         visibleFrame: CGRect(x: x, y: y + menuBar, width: w, height: h - menuBar - dock))
    }

    func testKeepsRelativePositionSideBySideMixedSizes() {
        let primary = screen(0, 0, 2560, 1440)
        let right = screen(2560, 0, 5120 / 2, 2880 / 2)
        // Top-left corner of the primary display.
        let window = CGRect(x: 0, y: 25, width: 800, height: 600)
        let placed = Placement.place(window, on: right, screens: [primary, right])
        XCTAssertEqual(placed, CGRect(x: 2560, y: 25, width: 800, height: 600))
        // Bottom-right corner keeps being bottom-right.
        let corner = CGRect(x: 2560 - 800, y: 1440 - 600, width: 800, height: 600)
        let placedCorner = Placement.place(corner, on: right, screens: [primary, right])
        XCTAssertEqual(placedCorner.maxX, right.visibleFrame.maxX, accuracy: 0.5)
        XCTAssertEqual(placedCorner.maxY, right.visibleFrame.maxY, accuracy: 0.5)
    }

    func testDisplayLeftOfAndAbovePrimaryUsesNegativeCoordinates() {
        let primary = screen(0, 0, 1512, 982)
        let left = screen(-1920, -200, 1920, 1080)
        let above = screen(0, -1440, 2560, 1440)
        let window = CGRect(x: 356, y: 200, width: 800, height: 500) // centered horizontally on the primary
        for target in [left, above] {
            let placed = Placement.place(window, on: target, screens: [primary, left, above])
            XCTAssertTrue(target.visibleFrame.contains(placed), "\(placed) not inside \(target.visibleFrame)")
            XCTAssertEqual(placed.midX, target.visibleFrame.midX, accuracy: 1)
            XCTAssertEqual(placed.size, window.size)
        }
    }

    func testOversizeWindowShrinksToTarget() {
        let big = screen(0, 0, 3840, 2160)
        let small = screen(3840, 0, 1280, 800, dock: 70)
        let window = CGRect(x: 100, y: 100, width: 3000, height: 2000)
        let placed = Placement.place(window, on: small, screens: [big, small])
        XCTAssertEqual(placed, small.visibleFrame)
    }

    func testOrphanedWindowIsCentered() {
        let primary = screen(0, 0, 1920, 1080)
        let window = CGRect(x: 5000, y: 3000, width: 400, height: 300) // display that held it is gone
        XCTAssertNil(Placement.sourceScreen(for: window, screens: [primary]))
        let placed = Placement.place(window, on: primary, screens: [primary])
        XCTAssertEqual(placed.midX, primary.visibleFrame.midX, accuracy: 0.5)
        XCTAssertEqual(placed.midY, primary.visibleFrame.midY, accuracy: 0.5)
    }

    func testWindowAlreadyOnTargetOnlyGetsClamped() {
        let only = screen(0, 0, 1920, 1080) // single display, no external hardware
        let window = CGRect(x: 300, y: 200, width: 600, height: 400)
        XCTAssertEqual(Placement.place(window, on: only, screens: [only]), window)
        let underMenuBar = CGRect(x: 300, y: 0, width: 600, height: 400)
        XCTAssertEqual(Placement.place(underMenuBar, on: only, screens: [only]).minY, 25)
    }

    func testSourceScreenIsTheLargestOverlap() {
        let a = screen(0, 0, 1000, 1000)
        let b = screen(1000, 0, 1000, 1000)
        let straddling = CGRect(x: 900, y: 100, width: 300, height: 300) // 100 on a, 200 on b
        XCTAssertEqual(Placement.sourceScreen(for: straddling, screens: [a, b]), b)
    }

    func testAXRectFlipsAroundPrimaryHeight() {
        // A 1080-high display above a 1440-high primary in Cocoa coordinates.
        let cocoa = CGRect(x: 0, y: 1440, width: 1920, height: 1080)
        XCTAssertEqual(Placement.axRect(cocoa, primaryScreenHeight: 1440), CGRect(x: 0, y: -1080, width: 1920, height: 1080))
        XCTAssertEqual(Placement.axRect(Placement.axRect(cocoa, primaryScreenHeight: 1440), primaryScreenHeight: 1440), cocoa)
    }

    func testAXValueDecodingRejectsMalformedAndMismatchedAttributesSafely() {
        XCTAssertNil(Placement.axCGPoint(nil))
        XCTAssertNil(Placement.axCGSize(nil))
        XCTAssertNil(Placement.axCGPoint(NSNull()))
        XCTAssertNil(Placement.axCGSize(NSNull()))
        XCTAssertNil(Placement.axCGPoint("bad" as NSString))
        XCTAssertNil(Placement.axCGSize(NSNumber(value: 123)))

        var pt = CGPoint(x: 120, y: 340)
        var sz = CGSize(width: 800, height: 600)
        let axPt = AXValueCreate(.cgPoint, &pt)!
        let axSz = AXValueCreate(.cgSize, &sz)!
        XCTAssertEqual(Placement.axCGPoint(axPt), pt)
        XCTAssertEqual(Placement.axCGSize(axSz), sz)
        // Cross-type mismatch must return nil instead of corrupting memory or crashing.
        XCTAssertNil(Placement.axCGPoint(axSz))
        XCTAssertNil(Placement.axCGSize(axPt))
    }

    func testDockBandFastPathRejectsContentClicksAndAcceptsDockEdges() {
        // Bottom Dock (70pt tall) on primary display.
        let bottomDock = screen(0, 0, 1920, 1080, menuBar: 25, dock: 70)
        XCTAssertFalse(Placement.isPointInDockBand(CGPoint(x: 960, y: 500), screens: [bottomDock]), "center content click rejected")
        XCTAssertFalse(Placement.isPointInDockBand(CGPoint(x: 500, y: 40), screens: [bottomDock]), "browser tab bar rejected")
        XCTAssertTrue(Placement.isPointInDockBand(CGPoint(x: 960, y: 1040), screens: [bottomDock]), "bottom Dock hit")
        XCTAssertTrue(Placement.isPointInDockBand(CGPoint(x: 960, y: 990), screens: [bottomDock]), "magnification zone hit")
        XCTAssertFalse(Placement.isPointInDockBand(CGPoint(x: -50, y: 500), screens: [bottomDock]), "off-screen rejected")

        // Left Dock (64pt wide).
        let leftDock = Placement.Screen(frame: CGRect(x: 0, y: 0, width: 1920, height: 1080),
                                        visibleFrame: CGRect(x: 64, y: 25, width: 1856, height: 1055))
        XCTAssertTrue(Placement.isPointInDockBand(CGPoint(x: 30, y: 500), screens: [leftDock]))
        XCTAssertFalse(Placement.isPointInDockBand(CGPoint(x: 500, y: 1060), screens: [leftDock]))

        // Auto-hidden Dock (no visibleFrame inset on bottom/left/right): center rejected, edge band accepted.
        let autoHide = screen(0, 0, 1920, 1080, menuBar: 25, dock: 0)
        XCTAssertFalse(Placement.isPointInDockBand(CGPoint(x: 960, y: 500), screens: [autoHide]))
        XCTAssertTrue(Placement.isPointInDockBand(CGPoint(x: 960, y: 1050), screens: [autoHide]))
    }
}
