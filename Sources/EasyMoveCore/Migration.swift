import EasyKit
import Foundation

public enum Migration {
    public static let newDomain = "de.sakros.EasyMove", legacyDomains = ["com.s4kr0s.EasyMove", "dev.philipp.AppMover"]
    public static let legacyNoticeShownKey = "LegacyCopyNoticeShown", launchAtLoginOfferedKey = "LaunchAtLoginOffered"

    public struct LegacyCopy: Equatable, Sendable {
        public let bundleIdentifier: String, url: URL, isRunning: Bool, replacedInPlace: Bool
        public init(bundleIdentifier: String, url: URL, isRunning: Bool, replacedInPlace: Bool = false) {
            self.bundleIdentifier = bundleIdentifier; self.url = url; self.isRunning = isRunning; self.replacedInPlace = replacedInPlace
        }
    }
    public enum NoticeLine: Equatable, Sendable { case trash(URL), quitThenTrash(URL), quitAndKeep(URL) }

    /// Early-returns with zero legacy domain reads once all migration markers are set in `newDomain`.
    @MainActor @discardableResult
    public static func migratePreferences(newDomain: String = newDomain, legacyDomains: [String] = legacyDomains) throws -> [String] {
        let defaults = UserDefaults.standard, current = defaults.persistentDomain(forName: newDomain) ?? [:]
        let pending = legacyDomains.filter { current["EasyKit.migrated.\($0)"] as? Bool != true }
        guard !pending.isEmpty else { return [] }
        let hadFeed = current["SUFeedURL"] != nil
        var merged: [String] = []
        for old in pending {
            let hasPrefs = (defaults.persistentDomain(forName: old) ?? [:]).keys.contains { !$0.hasPrefix("EasyKit.migrated") }
            if try LegacyMigration.run(oldDomain: old, newDomain: newDomain, marker: "EasyKit.migrated.\(old)"), hasPrefs { merged.append(old) }
        }
        if !hadFeed, !merged.isEmpty, var updated = defaults.persistentDomain(forName: newDomain) {
            updated.removeValue(forKey: "SUFeedURL"); defaults.setPersistentDomain(updated, forName: newDomain)
        }
        return merged
    }

    public static func shouldOfferLaunchAtLogin(defaults: UserDefaults, legacyCopiesFound: Bool, launchAtLoginEnabled: Bool) -> Bool {
        guard !defaults.bool(forKey: launchAtLoginOfferedKey) else { return false }
        defaults.set(true, forKey: launchAtLoginOfferedKey)
        return !legacyCopiesFound && !launchAtLoginEnabled
    }

    public static func legacyCopies(identifierOnDisk: (URL) -> String? = { Bundle(url: $0)?.bundleIdentifier },
                                    bundleIdentifiers: [String] = legacyDomains,
                                    installed: (String) -> [URL], running: (String) -> [URL]) -> [LegacyCopy] {
        var seen = Set<[String]>(), result: [LegacyCopy] = []
        for id in bundleIdentifiers {
            let runningPaths = Set(running(id).map { $0.resolvingSymlinksInPath().standardizedFileURL.path })
            for url in installed(id) + running(id) {
                let path = url.resolvingSymlinksInPath().standardizedFileURL.path
                let isRunning = runningPaths.contains(path), onDisk = identifierOnDisk(URL(fileURLWithPath: path)) == id
                guard onDisk || isRunning, seen.insert([id, path]).inserted else { continue }
                result.append(LegacyCopy(bundleIdentifier: id, url: URL(fileURLWithPath: path), isRunning: isRunning, replacedInPlace: !onDisk))
            }
        }
        return result
    }

    public static func copiesToTrash(_ copies: [LegacyCopy]) -> [URL] { copies.filter { !$0.replacedInPlace }.map(\.url) }

    public static func noticeLines(_ copies: [LegacyCopy]) -> [NoticeLine] {
        var lines: [NoticeLine] = [], seen = Set<String>()
        for copy in copies where seen.insert(copy.url.path).inserted {
            let here = copies.filter { $0.url.path == copy.url.path }
            let trash = here.contains { !$0.replacedInPlace }, running = here.contains(where: \.isRunning)
            lines.append(trash ? (running ? .quitThenTrash(copy.url) : .trash(copy.url)) : .quitAndKeep(copy.url))
        }
        return lines
    }

    public static func legacyCopiesToAnnounce(defaults: UserDefaults, find: () -> [LegacyCopy]) -> [LegacyCopy] {
        guard !defaults.bool(forKey: legacyNoticeShownKey) else { return [] }
        let copies = find()
        if !copies.isEmpty { defaults.set(true, forKey: legacyNoticeShownKey) }
        return copies
    }
}
