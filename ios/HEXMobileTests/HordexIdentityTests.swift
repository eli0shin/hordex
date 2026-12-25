import XCTest
@testable import HEX

/// What keeps Hordex apart from an installed Hex, read from the built app, so a merge of Hex's
/// updates that brings its identity back fails here.
@MainActor
final class HordexIdentityTests: XCTestCase {
    func testAppAndExtensionsAreHordex() throws {
        XCTAssertEqual(Bundle.main.bundleIdentifier, "com.eli0shin.hordex")
        XCTAssertEqual(Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String, "Hordex")

        let plugIns = try XCTUnwrap(Bundle.main.builtInPlugInsURL)
        let names = try FileManager.default.contentsOfDirectory(at: plugIns, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "appex" }
            .reduce(into: [String: String]()) { names, url in
                let bundle = try XCTUnwrap(Bundle(url: url))
                names[try XCTUnwrap(bundle.bundleIdentifier)] =
                    bundle.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String
            }
        XCTAssertEqual(names, [
            "com.eli0shin.hordex.keyboard": "Hordex Keyboard",
            "com.eli0shin.hordex.widgets": "Hordex",
        ])
        XCTAssertEqual(KeyboardSetupMonitor.keyboardBundleID, "com.eli0shin.hordex.keyboard")
    }

    func testSharesNoSystemWideNamesWithHex() throws {
        let types = try XCTUnwrap(Bundle.main.object(forInfoDictionaryKey: "CFBundleURLTypes") as? [[String: Any]])
        XCTAssertEqual(types.flatMap { $0["CFBundleURLSchemes"] as? [String] ?? [] }, ["hordex-dictation"])
        XCTAssertEqual(KeyboardLaunchRequest.home.url.scheme, "hordex-dictation")
        XCTAssertEqual(KeyboardParakeetNotice.opensHex.scheme, "hordex-dictation")

        XCTAssertEqual(KeyboardBridge.appGroup, "group.com.eli0shin.hordex")
        XCTAssertNotNil(FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: KeyboardBridge.appGroup))
        XCTAssertTrue(KeyboardBridge.fullAccessDarwinNotification.hasPrefix("com.eli0shin.hordex."))
        XCTAssertTrue(KeyboardParakeetSettings.keyboardLimitNotification.hasPrefix("com.eli0shin.hordex."))
        // Hex exports its words file's type; Hordex only opens it.
        XCTAssertNil(Bundle.main.object(forInfoDictionaryKey: "UTExportedTypeDeclarations"))
    }

    func testSendsNoFeedbackToAnomaly() {
        XCTAssertNil(Feedback.reportKey)
        XCTAssertFalse(Feedback.isAvailable)
    }
}
