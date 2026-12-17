import AppKit
import EasyMoveCore
import XCTest

@MainActor
final class LoginItemTests: XCTestCase {
    private let active = Notification.Name("test.easymove.active")

    func testReReadsTheStateWhenTheAppComesBack() {
        // Turned on in EasyMove, then off in System Settings while the Settings window stays open.
        var systemState = true
        let center = NotificationCenter()
        let item = LoginItem(status: { systemState }, apply: { systemState = $0 }, refreshOn: [active], center: center)
        XCTAssertTrue(item.isEnabled)
        systemState = false
        XCTAssertTrue(item.isEnabled, "nothing re-reads it before the app comes back")
        center.post(name: active, object: nil)
        XCTAssertFalse(item.isEnabled)
    }

    func testOtherNotificationsDontRefresh() {
        var systemState = false
        let center = NotificationCenter()
        let item = LoginItem(status: { systemState }, apply: { _ in }, refreshOn: [active], center: center)
        systemState = true
        center.post(name: Notification.Name("test.easymove.other"), object: nil)
        XCTAssertFalse(item.isEnabled)
    }

    func testSetAppliesAndReadsBack() {
        var systemState = false
        let item = LoginItem(status: { systemState }, apply: { systemState = $0 })
        item.set(true)
        XCTAssertTrue(systemState)
        XCTAssertTrue(item.isEnabled)
    }

    func testAFailedChangeShowsTheRealState() {
        struct Refused: Error {}
        let item = LoginItem(status: { false }, apply: { _ in throw Refused() })
        item.set(true)
        XCTAssertFalse(item.isEnabled)
    }

    func testTurnOnRegistersAndSaysWhatIsLeft() {
        // First-launch "Turn On": registers the app.
        var registered = false
        let on = LoginItem(status: { registered }, apply: { registered = $0 }, approvalNeeded: { false }, refreshOn: [])
        XCTAssertEqual(on.turnOn(), .enabled)
        XCTAssertTrue(registered)
        // Held for approval: Settings explains it.
        let held = LoginItem(status: { false }, apply: { _ in }, approvalNeeded: { true }, refreshOn: [])
        XCTAssertEqual(held.turnOn(), .needsApproval)
        // Refused: the reason reaches the user instead of only the log.
        struct Refused: LocalizedError { var errorDescription: String? { "The service is unavailable." } }
        let refused = LoginItem(status: { false }, apply: { _ in throw Refused() }, approvalNeeded: { false }, refreshOn: [])
        XCTAssertEqual(refused.turnOn(), .failed("The service is unavailable."))
        // The Settings toggle goes through set(_:): the reason stays for Settings to show.
        refused.set(true)
        XCTAssertEqual(refused.lastFailure, "The service is unavailable.")
        XCTAssertNil(on.lastFailure)
        // Turning it off can fail too; it stays on, and the reason is still there to show.
        let stuck = LoginItem(status: { true }, apply: { _ in throw Refused() }, approvalNeeded: { false }, refreshOn: [])
        stuck.set(false)
        XCTAssertTrue(stuck.isEnabled)
        XCTAssertEqual(stuck.lastFailure, "The service is unavailable.")
    }

    func testTurningOnWhenMacOSWantsApprovalSaysSo() {
        // Turned off in System Settings: registering again leaves it waiting for the user's approval there.
        var approved = false
        var registered = false
        let center = NotificationCenter()
        let item = LoginItem(status: { registered && approved }, apply: { registered = $0 },
                             approvalNeeded: { registered && !approved }, refreshOn: [active], center: center)
        XCTAssertFalse(item.needsApproval)
        item.set(true)
        XCTAssertFalse(item.isEnabled)
        XCTAssertTrue(item.needsApproval, "Settings must tell the user to approve it in System Settings")
        XCTAssertTrue(item.isRequested, "the switch shows the pending request as on")
        // Switching it off withdraws the pending request rather than registering again.
        item.set(!item.isRequested)
        XCTAssertFalse(registered)
        XCTAssertFalse(item.isRequested)
        item.set(true)
        approved = true
        center.post(name: active, object: nil)
        XCTAssertTrue(item.isEnabled)
        XCTAssertFalse(item.needsApproval)
    }

    func testTheDefaultRefreshesWhenEasyMoveOrItsWindowBecomesActive() {
        // What the Settings window uses: LoginItem() with the default notifications on the default center.
        for name in [NSApplication.didBecomeActiveNotification, NSWindow.didBecomeKeyNotification] {
            var systemState = true
            let item = LoginItem(status: { systemState }, apply: { systemState = $0 })
            systemState = false
            NotificationCenter.default.post(name: name, object: nil)
            XCTAssertFalse(item.isEnabled, "\(name.rawValue) should re-read Launch at login")
        }
    }

    func testDeinitRemovesNotificationObservers() {
        let center = NotificationCenter()
        var reads = 0
        do {
            let item = LoginItem(status: { reads += 1; return false }, apply: { _ in }, approvalNeeded: { false },
                                 refreshOn: [active], center: center)
            XCTAssertFalse(item.isEnabled)
            XCTAssertEqual(reads, 1)
            center.post(name: active, object: nil)
            XCTAssertEqual(reads, 2)
        }
        center.post(name: active, object: nil)
        XCTAssertEqual(reads, 2, "observers removed on deinit")
    }
}
