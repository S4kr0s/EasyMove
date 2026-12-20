import EasyKit
import Foundation

public enum Migration {
    public static let newDomain = "de.sakros.EasyMove", legacyDomains = ["com.s4kr0s.EasyMove", "dev.philipp.AppMover"]
    public static let legacyNoticeShownKey = "LegacyCopyNoticeShown", launchAtLoginOfferedKey = "LaunchAtLoginOffered"
    public enum NoticeLine: Equatable, Sendable { case trash(URL), quitThenTrash(URL), quitAndKeep(URL) }
    public struct LegacyCopy: Equatable, Sendable {
        public let bundleIdentifier: String; public let url: URL; public let isRunning, replacedInPlace: Bool
        public init(bundleIdentifier: String, url: URL, isRunning: Bool, replacedInPlace: Bool = false) { self.bundleIdentifier = bundleIdentifier; self.url = url; self.isRunning = isRunning; self.replacedInPlace = replacedInPlace }
    }

    @MainActor @discardableResult
    public static func migratePreferences(newDomain: String = newDomain, legacyDomains: [String] = legacyDomains) throws -> [String] {
        let d = UserDefaults.standard, current = d.persistentDomain(forName: newDomain) ?? [:]
        let pending = legacyDomains.filter { current["EasyKit.migrated.\($0)"] as? Bool != true }
        guard !pending.isEmpty else { return [] }
        let hadFeed = current["SUFeedURL"] != nil
        var merged: [String] = []
        for old in pending {
            let hasPrefs = (d.persistentDomain(forName: old) ?? [:]).keys.contains { !$0.hasPrefix("EasyKit.migrated") }
            if try LegacyMigration.run(oldDomain: old, newDomain: newDomain, marker: "EasyKit.migrated.\(old)"), hasPrefs { merged.append(old) }
        }
        if !hadFeed, !merged.isEmpty, var updated = d.persistentDomain(forName: newDomain) { updated.removeValue(forKey: "SUFeedURL"); d.setPersistentDomain(updated, forName: newDomain) }
        return merged
    }

    public static func shouldOfferLaunchAtLogin(defaults: UserDefaults, legacyCopiesFound: Bool, launchAtLoginEnabled: Bool) -> Bool {
        guard !defaults.bool(forKey: launchAtLoginOfferedKey) else { return false }
        defaults.set(true, forKey: launchAtLoginOfferedKey); return !legacyCopiesFound && !launchAtLoginEnabled
    }

    public static func legacyCopies(identifierOnDisk: (URL) -> String? = { Bundle(url: $0)?.bundleIdentifier },
                                    bundleIdentifiers: [String] = legacyDomains, installed: (String) -> [URL], running: (String) -> [URL]) -> [LegacyCopy] {
        var seen = Set<[String]>(), result: [LegacyCopy] = []
        for id in bundleIdentifiers {
            let runningPaths = Set(running(id).map { $0.resolvingSymlinksInPath().standardizedFileURL.path })
            for url in installed(id) + running(id) {
                let path = url.resolvingSymlinksInPath().standardizedFileURL.path, u = URL(fileURLWithPath: path), isRunning = runningPaths.contains(path), onDisk = identifierOnDisk(u) == id
                guard onDisk || isRunning, seen.insert([id, path]).inserted else { continue }
                result.append(LegacyCopy(bundleIdentifier: id, url: u, isRunning: isRunning, replacedInPlace: !onDisk))
            }
        }
        return result
    }

    public static func copiesToTrash(_ copies: [LegacyCopy]) -> [URL] { copies.filter { !$0.replacedInPlace }.map(\.url) }
    public static func noticeLines(_ copies: [LegacyCopy]) -> [NoticeLine] {
        var seen = Set<String>()
        return copies.compactMap { c in
            guard seen.insert(c.url.path).inserted else { return nil }
            let here = copies.filter { $0.url.path == c.url.path }
            return here.contains { !$0.replacedInPlace } ? (here.contains(where: \.isRunning) ? .quitThenTrash(c.url) : .trash(c.url)) : .quitAndKeep(c.url)
        }
    }
    public static func legacyCopiesToAnnounce(defaults: UserDefaults, find: () -> [LegacyCopy]) -> [LegacyCopy] {
        guard !defaults.bool(forKey: legacyNoticeShownKey) else { return [] }
        let copies = find(); if !copies.isEmpty { defaults.set(true, forKey: legacyNoticeShownKey) }; return copies
    }
}
