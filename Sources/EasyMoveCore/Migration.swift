import EasyKit
import Foundation

/// First-launch migration from the bundle identifiers EasyMove had before `de.sakros.EasyMove`.
public enum Migration {
    public static let newDomain = "de.sakros.EasyMove"
    /// Newest first: on a key both hold, the newer domain wins because later merges never overwrite.
    public static let legacyDomains = ["com.s4kr0s.EasyMove", "dev.philipp.AppMover"]
    /// Set once the legacy-copy notice was shown, so it appears only once.
    public static let legacyNoticeShownKey = "LegacyCopyNoticeShown"

    /// Merges each legacy preferences domain into `newDomain` once. Returns the domains whose preferences
    /// were merged on this run; a domain with no preferences (a fresh install) isn't listed.
    @MainActor
    @discardableResult
    public static func migratePreferences(newDomain: String = newDomain,
                                          legacyDomains: [String] = legacyDomains) throws -> [String] {
        let defaults = UserDefaults.standard
        let hadFeed = defaults.persistentDomain(forName: newDomain)?["SUFeedURL"] != nil
        var merged: [String] = []
        for old in legacyDomains {
            let hasPreferences = (defaults.persistentDomain(forName: old) ?? [:]).keys.contains { !$0.hasPrefix("EasyKit.migrated") }
            // One marker per legacy domain: LegacyMigration stops at its marker, so a shared one would skip the second domain.
            if try LegacyMigration.run(oldDomain: old, newDomain: newDomain, marker: "EasyKit.migrated.\(old)"), hasPreferences {
                merged.append(old)
            }
        }
        // Sparkle prefers a stored SUFeedURL over the bundle's, so one merged from a legacy domain would point
        // updates elsewhere. A value this app's own domain already had is left alone.
        if !hadFeed, !merged.isEmpty, var current = defaults.persistentDomain(forName: newDomain) {
            current.removeValue(forKey: "SUFeedURL")
            defaults.setPersistentDomain(current, forName: newDomain)
        }
        return merged
    }

    /// Set once Launch at login was offered (or the legacy-copy notice covered it), so it's offered once.
    public static let launchAtLoginOfferedKey = "LaunchAtLoginOffered"

    /// The login item of an older build belongs to its bundle ID and doesn't carry over. Old builds stored
    /// no preferences, so an upgrade in place looks like a fresh install: offer Launch at login once, on the
    /// first launch, unless it is already on or the legacy-copy notice explains the steps instead.
    public static func shouldOfferLaunchAtLogin(defaults: UserDefaults, legacyCopiesFound: Bool,
                                                launchAtLoginEnabled: Bool) -> Bool {
        guard !defaults.bool(forKey: launchAtLoginOfferedKey) else { return false }
        defaults.set(true, forKey: launchAtLoginOfferedKey)
        return !legacyCopiesFound && !launchAtLoginEnabled
    }

    public struct LegacyCopy: Equatable, Sendable {
        public let bundleIdentifier: String
        public let url: URL
        public let isRunning: Bool
        /// The old version still running from a path that now holds another bundle (this app, after an
        /// update in place, or any other app): it must be quit, but that bundle must not go to the Trash.
        public let replacedInPlace: Bool

        public init(bundleIdentifier: String, url: URL, isRunning: Bool, replacedInPlace: Bool = false) {
            self.bundleIdentifier = bundleIdentifier
            self.url = url
            self.isRunning = isRunning
            self.replacedInPlace = replacedInPlace
        }
    }

    /// Installed or running copies of EasyMove under an old bundle identifier, never this app itself.
    /// Only the bundle on disk decides what a path holds: Launch Services can still list a path under an
    /// identifier whose app was since replaced there (this app, the other legacy build, any other app).
    /// - Parameters:
    ///   - identifierOnDisk: the bundle identifier of the app now at a path (nil if none).
    ///   - installed: app URLs registered for a bundle identifier (NSWorkspace.urlsForApplications).
    ///   - running: URLs of running apps with a bundle identifier.
    public static func legacyCopies(identifierOnDisk: (URL) -> String? = { Bundle(url: $0)?.bundleIdentifier },
                                    bundleIdentifiers: [String] = legacyDomains,
                                    installed: (String) -> [URL],
                                    running: (String) -> [URL]) -> [LegacyCopy] {
        // Keyed by identifier and path: an old process of one identifier can still run from a path that
        // now holds another legacy bundle, and that bundle is still one to trash. Only the identifier on
        // disk is ever trashable there, so a path is offered for Trash at most once.
        var seen = Set<[String]>()
        var result: [LegacyCopy] = []
        for id in bundleIdentifiers {
            let runningPaths = Set(running(id).map(canonical))
            for url in installed(id) + running(id) {
                let path = canonical(url)
                let isRunning = runningPaths.contains(path)
                // The legacy bundle is still there: one to trash. Otherwise the path holds this app or
                // another one: an old process still running from it is only to be quit, and a stale
                // registration is nothing at all.
                let onDisk = identifierOnDisk(URL(fileURLWithPath: path)) == id
                guard onDisk || isRunning, seen.insert([id, path]).inserted else { continue }
                result.append(LegacyCopy(bundleIdentifier: id, url: URL(fileURLWithPath: path),
                                         isRunning: isRunning, replacedInPlace: !onDisk))
            }
        }
        return result
    }

    /// The copies the notice can show in Finder to be trashed: not an old process running from a path
    /// that now holds this app. When none is left, the notice only asks to quit the old process.
    public static func copiesToTrash(_ copies: [LegacyCopy]) -> [URL] {
        copies.filter { !$0.replacedInPlace }.map(\.url)
    }

    /// What the notice says about each path, once per path.
    public enum NoticeLine: Equatable, Sendable {
        /// An old copy to move to the Trash.
        case trash(URL)
        /// An old copy to move to the Trash once the old process still running from that path is quit.
        case quitThenTrash(URL)
        /// An old process to quit; the bundle now at its path is another app, to be kept.
        case quitAndKeep(URL)
    }

    /// One line per path: a path that holds a legacy bundle is to be trashed (after quitting whatever
    /// old process runs from it); a path that holds another app only has an old process to quit.
    public static func noticeLines(_ copies: [LegacyCopy]) -> [NoticeLine] {
        var lines: [NoticeLine] = []
        var seen = Set<String>()
        for copy in copies where seen.insert(copy.url.path).inserted {
            let here = copies.filter { $0.url.path == copy.url.path }
            let trash = here.contains { !$0.replacedInPlace }
            let running = here.contains(where: \.isRunning)
            lines.append(trash ? (running ? .quitThenTrash(copy.url) : .trash(copy.url)) : .quitAndKeep(copy.url))
        }
        return lines
    }

    /// The legacy copies to tell the user about on this launch: none once the notice was shown, so it
    /// appears once. Marks the notice shown when there is something to show; with no copies, a later
    /// launch looks again. `find` runs only while the notice is still due.
    public static func legacyCopiesToAnnounce(defaults: UserDefaults,
                                              find: () -> [LegacyCopy]) -> [LegacyCopy] {
        guard !defaults.bool(forKey: legacyNoticeShownKey) else { return [] }
        let copies = find()
        if !copies.isEmpty { defaults.set(true, forKey: legacyNoticeShownKey) }
        return copies
    }

    private static func canonical(_ url: URL) -> String {
        url.resolvingSymlinksInPath().standardizedFileURL.path
    }
}
