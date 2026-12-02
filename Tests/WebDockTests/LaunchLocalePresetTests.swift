import XCTest
@testable import WebDock

final class LaunchLocalePresetTests: XCTestCase {
    func testCitiesProduceValidValuesForBothLaunchTargets() {
        for preset in [LaunchLocalePreset.utc] + LaunchLocalePreset.cities {
            for target in [LaunchLocaleTarget.application, .script] {
                let values = preset.values(for: target)
                XCTAssertTrue(values.isValid(for: target), preset.title)
                let changes = values.changes(for: target, removeOverrides: false, arguments: [], environment: [])
                XCTAssertEqual(changes.map(\.field), preset.timeZone == "UTC" ? [.timeZone] : target.fields)
            }
        }
    }

    func testPreviewPreservesManualValuesAndAddsOnlyMissingSettings() {
        var arguments = ["-AppleLanguages", "(en)", "--", "-AppleLocale", "ja_JP"].map { LaunchArgumentDraft(value: $0) }
        let zone = LaunchEnvironmentValue(name: "TZ", value: "UTC")
        var environment = [zone]
        let values = LaunchLocaleValues(timeZone: "Asia/Tokyo", language: "ja", locale: "ja_JP")
        let changes = values.changes(for: .application, removeOverrides: false, arguments: arguments, environment: environment)
        XCTAssertEqual(changes.map(\.existing), [["UTC"], ["-AppleLanguages", "(en)"], []])
        for change in changes where change.existing.isEmpty {
            change.apply(to: &arguments, environment: &environment)
        }
        XCTAssertEqual(environment, [zone])
        XCTAssertEqual(arguments.map(\.value), ["-AppleLanguages", "(en)", "-AppleLocale", "ja_JP", "--", "-AppleLocale", "ja_JP"])
    }

    func testReplacementAndSystemResetTouchOnlySelectedOptions() {
        var arguments = ["-AppleLanguages", "--safe", "-AppleLanguages=(en)", "-AppleLocale", "en_US"].map { LaunchArgumentDraft(value: $0) }
        let zone = LaunchEnvironmentValue(name: "TZ", value: "UTC")
        let path = LaunchEnvironmentValue(name: "PATH", value: "/some/path")
        var environment = [zone, path, LaunchEnvironmentValue(name: "TZ", value: "Europe/London")]
        let values = LaunchLocaleValues(timeZone: "Asia/Tokyo", language: "ja")
        for change in values.changes(for: .application, removeOverrides: false, arguments: arguments, environment: environment) {
            change.apply(to: &arguments, environment: &environment)
        }
        XCTAssertEqual(environment.map(\.id), [zone.id, path.id])
        XCTAssertEqual(environment.map(\.value), ["Asia/Tokyo", path.value])
        XCTAssertEqual(arguments.map(\.value), ["-AppleLanguages", "(ja)", "--safe", "-AppleLocale", "en_US"])

        let reset = LaunchLocaleValues().changes(for: .application, removeOverrides: true, arguments: arguments, environment: environment)
        XCTAssertEqual(reset.map(\.field), [.timeZone, .applicationLanguage, .regionFormat])
        reset.first { $0.field == .regionFormat }?.apply(to: &arguments, environment: &environment)
        XCTAssertEqual(arguments.map(\.value), ["-AppleLanguages", "(ja)", "--safe"])
    }

    func testScriptPresetAddsPOSIXValuesAndLeavesInterpreterArgumentsAlone() {
        let tokyo = LaunchLocalePreset.cities.first { $0.timeZone == "Asia/Tokyo" }!
        var arguments = [LaunchArgumentDraft(value: "-AppleLocale"), LaunchArgumentDraft(value: "en_US")]
        var environment = [LaunchEnvironmentValue(name: "LC_TIME", value: "en_US.UTF-8")]
        for change in tokyo.values(for: .script).changes(for: .script, removeOverrides: false, arguments: arguments, environment: environment) {
            change.apply(to: &arguments, environment: &environment)
        }
        XCTAssertEqual(arguments.map(\.value), ["-AppleLocale", "en_US"])
        XCTAssertEqual(environment.map(\.name), ["LC_TIME", "TZ", "LANG"])
        XCTAssertEqual(environment.map(\.value), ["en_US.UTF-8", "Asia/Tokyo", "ja_JP.UTF-8"])
    }

    func testRejectsInvalidCustomValues() {
        XCTAssertFalse(LaunchLocaleValues(timeZone: "Tokyo").isValid(for: .application))
        XCTAssertFalse(LaunchLocaleValues(language: "ja) (en").isValid(for: .application))
        XCTAssertFalse(LaunchLocaleValues(locale: "ja JP").isValid(for: .script))
        XCTAssertTrue(LaunchLocaleValues(timeZone: "Etc/UTC", locale: "C").isValid(for: .script))
    }
}
