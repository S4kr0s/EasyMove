import EasyMoveCore
import XCTest

final class PermissionMonitorTests: XCTestCase {
    private var trusted = false
    private var tapWorks = true
    private var starts = 0
    private var stops = 0
    private var changes: [PermissionMonitor.State] = []

    private func makeMonitor() -> PermissionMonitor {
        let monitor = PermissionMonitor(
            isTrusted: { [unowned self] in trusted },
            startTap: { [unowned self] in starts += 1; return tapWorks },
            stopTap: { [unowned self] in stops += 1 }
        )
        monitor.onChange = { [unowned self] in changes.append($0) }
        return monitor
    }

    func testPollingRunsWhileAModalAlertIsOpen() {
        let monitor = makeMonitor()
        let timer = monitor.poll(every: 0.01, on: .current)
        defer { timer.invalidate() }
        trusted = true
        // NSAlert.runModal runs the run loop in the modal-panel mode, which AppKit makes a common mode;
        // a mode set up the same way stands in for it (no NSApplication runs in tests).
        let modal = RunLoop.Mode("test.modalPanel")
        CFRunLoopAddCommonMode(CFRunLoopGetCurrent(), CFRunLoopMode(modal.rawValue as CFString))
        let end = Date().addingTimeInterval(0.3)
        while monitor.state != .watching, Date() < end { RunLoop.current.run(mode: modal, before: end) }
        XCTAssertEqual(monitor.state, .watching)
    }

    func testStaysBlockedUntilGrantedThenStartsWithoutRelaunch() {
        let monitor = makeMonitor()
        monitor.evaluate()
        monitor.evaluate()
        XCTAssertEqual(monitor.state, .needsPermission)
        XCTAssertEqual(starts, 0)
        trusted = true
        monitor.evaluate()
        XCTAssertEqual(monitor.state, .watching)
        monitor.evaluate()
        XCTAssertEqual(starts, 1, "a running tap must not be started again")
        XCTAssertEqual(changes, [.watching])
    }

    func testRevocationStopsTheTapAndRegrantRecovers() {
        trusted = true
        let monitor = makeMonitor()
        monitor.evaluate()
        trusted = false
        monitor.evaluate()
        XCTAssertEqual(monitor.state, .needsPermission)
        XCTAssertEqual(stops, 1)
        trusted = true
        monitor.evaluate()
        XCTAssertEqual(monitor.state, .watching)
        XCTAssertEqual(starts, 2)
        XCTAssertEqual(changes, [.watching, .needsPermission, .watching])
    }

    func testRetriesWhenTheTapCannotBeCreatedYet() {
        trusted = true
        tapWorks = false
        let monitor = makeMonitor()
        monitor.evaluate()
        XCTAssertEqual(monitor.state, .waitingForTap)
        monitor.evaluate()
        XCTAssertEqual(starts, 2)
        tapWorks = true
        monitor.evaluate()
        XCTAssertEqual(monitor.state, .watching)
        XCTAssertEqual(stops, 0, "a tap that never started is not stopped")
    }

    func testPollingStopsImmediatelyOnceWatchingAndResumesOnRevocation() {
        let monitor = makeMonitor()
        let timer = monitor.poll(every: 1, on: .current)
        XCTAssertTrue(monitor.isPolling)
        XCTAssertTrue(timer.isValid)

        trusted = true
        monitor.evaluate()
        XCTAssertEqual(monitor.state, .watching)
        XCTAssertFalse(monitor.isPolling, "zero idle wakeups once trusted and watching")
        XCTAssertFalse(timer.isValid)

        // Revoking access resumes polling automatically until re-granted.
        trusted = false
        monitor.evaluate()
        XCTAssertEqual(monitor.state, .needsPermission)
        XCTAssertTrue(monitor.isPolling)

        trusted = true
        monitor.evaluate()
        XCTAssertEqual(monitor.state, .watching)
        XCTAssertFalse(monitor.isPolling)
    }

    func testPollWhenAlreadyWatchingStartsNoIdleTimer() {
        trusted = true
        let monitor = makeMonitor()
        monitor.evaluate()
        XCTAssertEqual(monitor.state, .watching)
        let timer = monitor.poll(every: 1, on: .current)
        XCTAssertFalse(monitor.isPolling)
        XCTAssertFalse(timer.isValid)
    }
}
