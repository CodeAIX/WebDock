import XCTest
@testable import WebDock

final class LaunchLocalePresetTests: XCTestCase {
    private var cities: [LaunchLocalePreset] {
        LaunchLocalePresetCatalog.continents.flatMap(\.territories).flatMap(\.cities)
    }

    func testCitiesProduceValidValuesForBothLaunchTargets() {
        for preset in [LaunchLocalePreset.utc] + cities {
            for target in [LaunchLocaleTarget.application, .script] {
                let values = preset.values(for: target)
                XCTAssertTrue(values.isValid(for: target), preset.title)
                let changes = values.changes(for: target, removeOverrides: false, arguments: [], environment: [])
                let fields = preset.timeZone == "UTC" || (target == .script && values.locale.isEmpty)
                    ? [.timeZone] : target.fields
                XCTAssertEqual(changes.map(\.field), fields)
            }
        }
    }

    func testCatalogGroupsUniqueCitiesByLocalizedTerritory() {
        let territories = LaunchLocalePresetCatalog.continents.flatMap(\.territories)
        XCTAssertEqual(Set(cities.map(\.id)).count, cities.count)
        XCTAssertEqual(Set(territories.map(\.code)).count, territories.count)
        for territory in territories {
            XCTAssertFalse(territory.cities.isEmpty)
            XCTAssertNotEqual(territory.title(in: Locale(identifier: "en")), territory.code)
            XCTAssertTrue(territory.cities.allSatisfy { $0.region.hasSuffix("_" + territory.code) })
        }
        let germany = territories.first { $0.code == "DE" }
        XCTAssertEqual(germany?.title(in: Locale(identifier: "zh-Hans")), "德国")
        XCTAssertEqual(germany?.cities.first { $0.title == "Frankfurt" }?.timeZone, "Europe/Berlin")
    }

    func testUnavailablePOSIXLocaleLeavesScriptLanguageUnspecified() {
        let sample = LaunchLocalePreset(title: "Sample", timeZone: "Etc/UTC", language: "zz", region: "zz_ZZ")
        XCTAssertEqual(sample.values(for: .application).locale, "zz_ZZ")
        let values = sample.values(for: .script)
        XCTAssertEqual(values.timeZone, "Etc/UTC")
        XCTAssertEqual(values.locale, "")
    }

    func testUnitedStatesCitiesSortByLocalTimeAndName() throws {
        let usa = try XCTUnwrap(LaunchLocalePresetCatalog.continents.flatMap(\.territories).first { $0.code == "US" })
        let date = try XCTUnwrap(ISO8601DateFormatter().date(from: "2026-12-02T12:00:00Z"))
        let ordered = usa.citiesByLocalTime(at: date, locale: Locale(identifier: "en_US"), localizedTitle: \.title)
        let expected = ["Los Angeles", "San Jose", "Birmingham, AL", "Chicago", "New York"]
        let sample = ordered.filter { expected.contains($0.title) }
        XCTAssertEqual(sample.map(\.title), expected)
        XCTAssertEqual(sample.first { $0.title == "Birmingham, AL" }?.timeZone, "America/Chicago")
        let sanJose = try XCTUnwrap(sample.first { $0.title == "San Jose" })
        let losAngeles = try XCTUnwrap(sample.first { $0.title == "Los Angeles" })
        XCTAssertEqual(sanJose.timeZone, losAngeles.timeZone)
        XCTAssertEqual(sanJose.language, losAngeles.language)
        XCTAssertEqual(sanJose.region, losAngeles.region)
    }

    func testLocalTimeSortUsesDaylightSavingOffsetAtReferenceDate() throws {
        let denver = LaunchLocalePreset(title: "Denver", timeZone: "America/Denver", language: "en-US", region: "en_US")
        let phoenix = LaunchLocalePreset(title: "Phoenix", timeZone: "America/Phoenix", language: "en-US", region: "en_US")
        let usa = LaunchLocaleTerritory(code: "US", cities: [phoenix, denver])
        let formatter = ISO8601DateFormatter()
        let winter = try XCTUnwrap(formatter.date(from: "2026-01-15T12:00:00Z"))
        let summer = try XCTUnwrap(formatter.date(from: "2026-07-15T12:00:00Z"))
        let locale = Locale(identifier: "en_US")
        XCTAssertEqual(usa.citiesByLocalTime(at: winter, locale: locale, localizedTitle: \.title), [denver, phoenix])
        XCTAssertEqual(usa.citiesByLocalTime(at: summer, locale: locale, localizedTitle: \.title), [phoenix, denver])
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
        let tokyo = cities.first { $0.title == "Tokyo" }!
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
