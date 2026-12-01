import EasyMoveCore
import XCTest

@MainActor
final class MigrationTests: XCTestCase {
    private var domains: [String] = []

    private func domain(_ name: String) -> String {
        let d = "test.easymove.\(name).\(UUID().uuidString)"
        domains.append(d)
        return d
    }

    override func tearDown() async throws {
        await MainActor.run {
            for d in domains { UserDefaults.standard.removePersistentDomain(forName: d) }
            domains = []
        }
    }

    private func prefs(_ d: String) -> [String: Any] { UserDefaults.standard.persistentDomain(forName: d) ?? [:] }

    func testNewerLegacyDomainWinsACollision() throws {
        let new = domain("new"), newer = domain("newer"), older = domain("older")
        UserDefaults.standard.setPersistentDomain(["shared": "newer", "onlyNewer": 1], forName: newer)
        UserDefaults.standard.setPersistentDomain(["shared": "older", "onlyOlder": 2], forName: older)

        let merged = try Migration.migratePreferences(newDomain: new, legacyDomains: [newer, older])

        XCTAssertEqual(merged, [newer, older])
        XCTAssertEqual(prefs(new)["shared"] as? String, "newer")
        XCTAssertEqual(prefs(new)["onlyNewer"] as? Int, 1)
        XCTAssertEqual(prefs(new)["onlyOlder"] as? Int, 2)
    }

    func testLegacyFeedURLIsNotCarriedOver() throws {
        let new = domain("new"), older = domain("older")
        UserDefaults.standard.setPersistentDomain(["SUFeedURL": "https://example.com/appcast.xml",
                                                   "SUEnableAutomaticChecks": true], forName: older)

        try Migration.migratePreferences(newDomain: new, legacyDomains: [older])

        XCTAssertNil(prefs(new)["SUFeedURL"])
        XCTAssertEqual(prefs(new)["SUEnableAutomaticChecks"] as? Bool, true)
    }

    func testOwnFeedURLIsKept() throws {
        let new = domain("new"), older = domain("older")
        UserDefaults.standard.setPersistentDomain(["SUFeedURL": "https://example.com/mine.xml"], forName: new)
        UserDefaults.standard.setPersistentDomain(["SUFeedURL": "https://example.com/old.xml"], forName: older)

        try Migration.migratePreferences(newDomain: new, legacyDomains: [older])
        XCTAssertEqual(prefs(new)["SUFeedURL"] as? String, "https://example.com/mine.xml")
        try Migration.migratePreferences(newDomain: new, legacyDomains: [older])
        XCTAssertEqual(prefs(new)["SUFeedURL"] as? String, "https://example.com/mine.xml")
    }

    func testFreshInstallMergesNothing() throws {
        let new = domain("new"), newer = domain("newer"), older = domain("older")

        let merged = try Migration.migratePreferences(newDomain: new, legacyDomains: [newer, older])

        XCTAssertEqual(merged, [], "no legacy preferences, so no upgrade notice")
    }

    private func freshDefaults() -> UserDefaults {
        let name = domain("offer")
        return UserDefaults(suiteName: name)!
    }

    func testLaunchAtLoginIsOfferedOnceWhenOff() {
        let d = freshDefaults()
        XCTAssertTrue(Migration.shouldOfferLaunchAtLogin(defaults: d, legacyCopiesFound: false, launchAtLoginEnabled: false))
        XCTAssertFalse(Migration.shouldOfferLaunchAtLogin(defaults: d, legacyCopiesFound: false, launchAtLoginEnabled: false))
    }

    func testLaunchAtLoginIsNotOfferedWhenOnOrCoveredByTheLegacyNotice() {
        let on = freshDefaults()
        XCTAssertFalse(Migration.shouldOfferLaunchAtLogin(defaults: on, legacyCopiesFound: false, launchAtLoginEnabled: true))
        XCTAssertFalse(Migration.shouldOfferLaunchAtLogin(defaults: on, legacyCopiesFound: false, launchAtLoginEnabled: false), "offered at most once")
        let copies = freshDefaults()
        XCTAssertFalse(Migration.shouldOfferLaunchAtLogin(defaults: copies, legacyCopiesFound: true, launchAtLoginEnabled: false))
        XCTAssertFalse(Migration.shouldOfferLaunchAtLogin(defaults: copies, legacyCopiesFound: false, launchAtLoginEnabled: false))
    }

    func testExistingEasyMoveValueIsKept() throws {
        let new = domain("new"), newer = domain("newer"), older = domain("older")
        UserDefaults.standard.setPersistentDomain(["shared": "mine"], forName: new)
        UserDefaults.standard.setPersistentDomain(["shared": "newer"], forName: newer)
        UserDefaults.standard.setPersistentDomain(["shared": "older"], forName: older)

        try Migration.migratePreferences(newDomain: new, legacyDomains: [newer, older])

        XCTAssertEqual(prefs(new)["shared"] as? String, "mine")
    }

    func testSecondRunIsANoOp() throws {
        let new = domain("new"), newer = domain("newer"), older = domain("older")
        UserDefaults.standard.setPersistentDomain(["a": 1], forName: older)
        try Migration.migratePreferences(newDomain: new, legacyDomains: [newer, older])
        // A value that appears later in a legacy domain must not come back over the user's own change.
        UserDefaults.standard.setPersistentDomain(["a": 1, "b": 2], forName: older)
        var current = prefs(new); current["a"] = 9; UserDefaults.standard.setPersistentDomain(current, forName: new)

        let merged = try Migration.migratePreferences(newDomain: new, legacyDomains: [newer, older])

        XCTAssertEqual(merged, [])
        XCTAssertEqual(prefs(new)["a"] as? Int, 9)
        XCTAssertNil(prefs(new)["b"])
    }

    func testDefaultsListTheRealLegacyIDsNewestFirst() {
        XCTAssertEqual(Migration.newDomain, "de.sakros.EasyMove")
        XCTAssertEqual(Migration.legacyDomains, ["com.s4kr0s.EasyMove", "dev.philipp.AppMover"])
    }
}

final class LegacyCopyTests: XCTestCase {
    private let own = URL(fileURLWithPath: "/Applications/EasyMove.app")

    /// What each path holds on disk in these tests; anything else holds this app.
    private func disk(_ apps: [URL: String]) -> (URL) -> String? {
        { url in apps.first { $0.key.path == url.path }?.value ?? "de.sakros.EasyMove" }
    }

    func testFindsInstalledAndRunningLegacyCopies() {
        let old = URL(fileURLWithPath: "/Applications/AppMover.app")
        let built = URL(fileURLWithPath: "/Users/me/Easy Move/build/EasyMove.app")
        let copies = Migration.legacyCopies(
            identifierOnDisk: disk([old: "dev.philipp.AppMover", built: "com.s4kr0s.EasyMove"]),
            installed: { $0 == "dev.philipp.AppMover" ? [old] : $0 == "com.s4kr0s.EasyMove" ? [built] : [] },
            running: { $0 == "dev.philipp.AppMover" ? [old] : [] }
        )
        XCTAssertEqual(copies, [
            .init(bundleIdentifier: "com.s4kr0s.EasyMove", url: built, isRunning: false),
            .init(bundleIdentifier: "dev.philipp.AppMover", url: old, isRunning: true),
        ])
    }

    func testIgnoresThisAppAndFreshInstalls() {
        XCTAssertEqual(Migration.legacyCopies(identifierOnDisk: disk([:]), installed: { _ in [] }, running: { _ in [] }), [])
        // An old registration for a path that now holds this app is not a second copy, unless an old
        // process still runs from it (testAnOldProcessStillRunningFromThisPathIsListed).
        let copies = Migration.legacyCopies(identifierOnDisk: disk([:]), installed: { _ in [self.own] }, running: { _ in [] })
        XCTAssertEqual(copies, [])
    }

    func testAnOldProcessStillRunningFromThisPathIsListed() {
        // The old build was replaced in place while it kept running: it still handles Dock clicks.
        let copies = Migration.legacyCopies(identifierOnDisk: disk([:]), installed: { _ in [] },
                                            running: { $0 == "com.s4kr0s.EasyMove" ? [self.own] : [] })
        XCTAssertEqual(copies, [.init(bundleIdentifier: "com.s4kr0s.EasyMove",
                                      url: URL(fileURLWithPath: own.resolvingSymlinksInPath().standardizedFileURL.path),
                                      isRunning: true, replacedInPlace: true)])
        XCTAssertEqual(Migration.copiesToTrash(copies), [], "the path now holds this app: nothing to trash")
        let old = Migration.LegacyCopy(bundleIdentifier: "dev.philipp.AppMover", url: URL(fileURLWithPath: "/Applications/AppMover.app"), isRunning: false)
        XCTAssertEqual(Migration.copiesToTrash(copies + [old]), [old.url])
    }

    func testAnOlderBuildBackAtThisAppsUsualPathIsListedWhateverLaunchServicesSays() {
        // An older EasyMove was restored to /Applications while 1.0.0 runs from Downloads; Launch Services
        // may still list that path for the new identifier too. The disk says it holds the old build.
        let installed = URL(fileURLWithPath: "/Applications/EasyMove.app")
        let onDisk = disk([installed: "com.s4kr0s.EasyMove"])
        let stopped = Migration.legacyCopies(identifierOnDisk: onDisk,
                                             installed: { $0 == "com.s4kr0s.EasyMove" ? [installed] : [] },
                                             running: { _ in [] })
        XCTAssertEqual(stopped, [.init(bundleIdentifier: "com.s4kr0s.EasyMove", url: installed, isRunning: false)])
        let running = Migration.legacyCopies(identifierOnDisk: onDisk,
                                             installed: { $0 == "com.s4kr0s.EasyMove" ? [installed] : [] },
                                             running: { $0 == "com.s4kr0s.EasyMove" ? [installed] : [] })
        XCTAssertEqual(Migration.copiesToTrash(running), [installed], "the old build is on disk: trash it")
    }

    func testAStaleRegistrationForAPathNowHoldingAnotherAppIsNotOfferedForTrash() {
        // Launch Services still lists AppMover's old path, but another app now lives there.
        let path = URL(fileURLWithPath: "/Applications/AppMover.app")
        let onDisk = disk([path: "com.example.Other"])
        XCTAssertEqual(Migration.legacyCopies(identifierOnDisk: onDisk,
                                              installed: { $0 == "dev.philipp.AppMover" ? [path] : [] },
                                              running: { _ in [] }), [])
        // The old process still runs from there: quit it, but the bundle at that path is not one to trash.
        let running = Migration.legacyCopies(identifierOnDisk: onDisk,
                                             installed: { $0 == "dev.philipp.AppMover" ? [path] : [] },
                                             running: { $0 == "dev.philipp.AppMover" ? [path] : [] })
        XCTAssertEqual(running, [.init(bundleIdentifier: "dev.philipp.AppMover", url: path, isRunning: true,
                                       replacedInPlace: true)])
        XCTAssertEqual(Migration.copiesToTrash(running), [])
    }

    func testAnOldProcessRunningFromAPathNowHoldingTheOtherLegacyBundleKeepsThatBundleToTrash() {
        // EasyMove (old ID) still runs from a path where AppMover was put back afterwards.
        let path = URL(fileURLWithPath: "/Applications/Mover.app")
        let copies = Migration.legacyCopies(
            identifierOnDisk: disk([path: "dev.philipp.AppMover"]),
            installed: { $0 == "dev.philipp.AppMover" ? [path] : [] },
            running: { $0 == "com.s4kr0s.EasyMove" ? [path] : [] })
        XCTAssertEqual(copies, [
            .init(bundleIdentifier: "com.s4kr0s.EasyMove", url: path, isRunning: true, replacedInPlace: true),
            .init(bundleIdentifier: "dev.philipp.AppMover", url: path, isRunning: false),
        ])
        XCTAssertEqual(Migration.copiesToTrash(copies), [path])
        // The notice says one thing about that path: quit the old process, then trash the bundle.
        XCTAssertEqual(Migration.noticeLines(copies), [.quitThenTrash(path)])
    }

    func testNoticeLinesSayWhatToDoWithEachPathOnce() {
        let old = URL(fileURLWithPath: "/Applications/AppMover.app")
        let here = URL(fileURLWithPath: "/Applications/EasyMove.app")
        let built = URL(fileURLWithPath: "/Users/me/build/EasyMove.app")
        XCTAssertEqual(Migration.noticeLines([
            .init(bundleIdentifier: "com.s4kr0s.EasyMove", url: here, isRunning: true, replacedInPlace: true),
            .init(bundleIdentifier: "dev.philipp.AppMover", url: old, isRunning: true),
            .init(bundleIdentifier: "com.s4kr0s.EasyMove", url: built, isRunning: false),
        ]), [.quitAndKeep(here), .quitThenTrash(old), .trash(built)])
    }

    private var suites: [String] = []
    private func suite() throws -> UserDefaults {
        let name = "test.easymove.notice.\(UUID().uuidString)"
        suites.append(name)
        return try XCTUnwrap(UserDefaults(suiteName: name))
    }

    override func tearDown() {
        for name in suites { UserDefaults.standard.removePersistentDomain(forName: name) }
        suites = []
    }

    func testLegacyNoticeIsShownOnlyOnce() throws {
        let defaults = try suite()
        let copy = Migration.LegacyCopy(bundleIdentifier: "dev.philipp.AppMover",
                                        url: URL(fileURLWithPath: "/Applications/AppMover.app"), isRunning: false)
        XCTAssertEqual(Migration.legacyCopiesToAnnounce(defaults: defaults) { [copy] }, [copy])
        XCTAssertTrue(defaults.bool(forKey: Migration.legacyNoticeShownKey))
        // Second launch: nothing to show, and the copies aren't even looked up.
        var looked = false
        XCTAssertEqual(Migration.legacyCopiesToAnnounce(defaults: defaults) { looked = true; return [copy] }, [])
        XCTAssertFalse(looked)
    }

    func testLegacyNoticeStaysDueWhileNoCopyIsFound() throws {
        let defaults = try suite()
        XCTAssertEqual(Migration.legacyCopiesToAnnounce(defaults: defaults) { [] }, [])
        XCTAssertFalse(defaults.bool(forKey: Migration.legacyNoticeShownKey))
    }
}
