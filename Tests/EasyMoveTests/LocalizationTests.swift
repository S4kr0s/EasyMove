import Foundation
import XCTest

/// Every string the app shows goes through `String(localized:)` with its English text as the key.
/// These tests fail when a key is missing from a language or a language has a stale key.
final class LocalizationTests: XCTestCase {
    private let root = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

    private func table(_ language: String) throws -> [String: String] {
        let url = root.appendingPathComponent("Resources/\(language).lproj/Localizable.strings")
        let data = try Data(contentsOf: url)
        return try XCTUnwrap(PropertyListSerialization.propertyList(from: data, format: nil) as? [String: String])
    }

    /// Keys used in the app's sources, with Swift string escapes resolved.
    private func sourceKeys() throws -> Set<String> {
        let dir = root.appendingPathComponent("Sources/EasyMove")
        let files = try FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "swift" }
        XCTAssertFalse(files.isEmpty)
        let pattern = try NSRegularExpression(pattern: #"String\(localized: "((?:[^"\\]|\\.)*)"\)"#)
        var keys = Set<String>()
        for file in files {
            let text = try String(contentsOf: file, encoding: .utf8)
            for match in pattern.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
                let raw = String(text[Range(match.range(at: 1), in: text)!])
                keys.insert(raw.replacingOccurrences(of: #"\n"#, with: "\n")
                    .replacingOccurrences(of: #"\""#, with: "\"")
                    .replacingOccurrences(of: #"\\"#, with: "\\"))
            }
        }
        return keys
    }

    func testEveryKeyInTheSourcesIsTranslated() throws {
        let keys = try sourceKeys()
        XCTAssertGreaterThan(keys.count, 10)
        for language in ["en", "de"] {
            let missing = keys.subtracting(try table(language).keys)
            XCTAssertTrue(missing.isEmpty, "\(language) is missing \(missing.sorted())")
        }
    }

    /// Finder's Get Info shows NSHumanReadableCopyright from InfoPlist.strings in the UI language.
    func testCopyrightIsLocalized() throws {
        func strings(_ language: String) throws -> [String: String] {
            let url = root.appendingPathComponent("Resources/\(language).lproj/InfoPlist.strings")
            return try XCTUnwrap(PropertyListSerialization.propertyList(from: Data(contentsOf: url), format: nil) as? [String: String])
        }
        let plist = try XCTUnwrap(NSDictionary(contentsOf: root.appendingPathComponent("Info.plist")))
        let english = try XCTUnwrap(plist["NSHumanReadableCopyright"] as? String)
        XCTAssertEqual(try strings("en")["NSHumanReadableCopyright"], english)
        let german = try XCTUnwrap(try strings("de")["NSHumanReadableCopyright"])
        XCTAssertNotEqual(german, english)
        XCTAssertTrue(german.contains("Sakros"))
    }

    func testLanguagesHaveTheSameKeysAndNoStaleOnes() throws {
        let en = try table("en"), de = try table("de")
        XCTAssertEqual(Set(en.keys), Set(de.keys))
        XCTAssertEqual(Set(en.keys), try sourceKeys(), "a key no source uses any more")
    }

    func testEnglishValuesEqualTheirKeysAndGermanIsTranslated() throws {
        let en = try table("en"), de = try table("de")
        for (key, value) in en { XCTAssertEqual(key, value) }
        let untranslated = de.filter { $0.key == $0.value && $0.key != "OK" }.keys
        XCTAssertTrue(untranslated.isEmpty, "untranslated German: \(untranslated.sorted())")
    }

    func testFormatPlaceholdersMatch() throws {
        for (key, value) in try table("de") {
            XCTAssertEqual(value.components(separatedBy: "%@").count, key.components(separatedBy: "%@").count, key)
        }
    }
}
