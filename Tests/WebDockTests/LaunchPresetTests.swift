import XCTest
@testable import WebDock

final class LaunchPresetTests: XCTestCase {
    func testCatalogHasUniqueRowsAndLocalizedSummaries() {
        let groups = LaunchPresetCatalog.appArguments + LaunchPresetCatalog.scriptArguments + LaunchPresetCatalog.environment
        for group in groups {
            XCTAssertEqual(Set(group.presets.map(\.id)).count, group.presets.count, group.title)
            for preset in group.presets {
                XCTAssertFalse(L10n.localized(preset.summary, languageCode: "zh-Hans").isEmpty)
                XCTAssertNotEqual(L10n.localized(preset.summary, languageCode: "zh-Hans"), preset.summary)
            }
        }
    }

    func testPresetPreservesArgumentBoundariesAndMarksOnlyMissingValues() {
        let chromium = LaunchPreset.args(["--user-data-dir="], "Choose a separate data directory", needsValue: true)
        var tokens = chromium.argumentDrafts
        XCTAssertEqual(tokens.map(\.value), ["--user-data-dir="])
        XCTAssertTrue(tokens[0].needsValue)
        tokens[0].value += "/tmp/Folder with spaces"
        XCTAssertFalse(tokens[0].needsValue)

        let editor = LaunchPreset.args(["--profile", ""], "Choose a named VS Code profile", needsValue: true)
        XCTAssertEqual(editor.argumentDrafts.map(\.value), ["--profile", ""])
        XCTAssertEqual(editor.argumentDrafts.map(\.needsValue), [false, true])
        XCTAssertFalse(LaunchArgumentDraft().needsValue, "A user-entered empty argument remains valid")
    }

    func testEnvironmentPresetUpdatesOnlyTheMatchingKeyAndRetainsRowIdentity() throws {
        let original = LaunchEnvironmentValue(name: "NODE_ENV", value: "development")
        var entries = [original, LaunchEnvironmentValue(name: "NODE_OPTIONS", value: "--enable-source-maps")]
        var required: Set<UUID> = []
        LaunchPreset.env("NODE_ENV", "test", "").applyEnvironment(to: &entries, required: &required)
        XCTAssertEqual(entries.map(\.value), ["test", "--enable-source-maps"])
        XCTAssertEqual(entries[0].id, original.id)

        LaunchPreset.env("JAVA_HOME", nil, "").applyEnvironment(to: &entries, required: &required)
        let placeholder = try XCTUnwrap(entries.last)
        XCTAssertEqual(required, [placeholder.id])
        XCTAssertEqual(placeholder.value, "")
        LaunchPreset.env("JAVA_HOME", "/Library/JDK with spaces", "").applyEnvironment(to: &entries, required: &required)
        XCTAssertEqual(entries.last?.value, "/Library/JDK with spaces")
        XCTAssertTrue(required.isEmpty)
    }

    @MainActor
    func testManagedLaunchSettingsOmitConflictingPresets() throws {
        let proxy = LaunchProxyPreset(name: "Local HTTP", endpoint: "http://127.0.0.1:7890")
        var app = LocalAppShortcut(bundleIdentifier: "com.microsoft.VSCode")
        XCTAssertEqual(LaunchPresetCatalog.applicationArguments(for: app).first?.title, "Visual Studio Code")

        app.bundleIdentifier = "com.google.Chrome"
        app.independentInstance = true
        app.proxyPresetID = proxy.id
        app.proxyMethod = .chromium
        let groups = LaunchPresetCatalog.applicationArguments(for: app)
        XCTAssertEqual(groups.first?.title, "Chromium Browsers")
        XCTAssertFalse(groups.flatMap(\.presets).contains { $0.title.hasPrefix("--user-data-dir") })
        XCTAssertFalse(groups.flatMap(\.presets).contains { $0.title.hasPrefix("--proxy-server") })

        let keys = LaunchPresetCatalog.environmentPresets(for: proxy.id, in: [proxy]).flatMap(\.presets).map(\.title)
        XCTAssertFalse(keys.contains { $0.hasPrefix("http_proxy=") })
        XCTAssertTrue(keys.contains { $0.hasPrefix("SSL_CERT_FILE=") })
    }
}
