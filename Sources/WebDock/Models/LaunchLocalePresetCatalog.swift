import Foundation
import xlocale

struct LaunchLocalePreset: Identifiable, Equatable {
    let title: String
    let timeZone: String
    let language: String
    let region: String
    var id: String { title }

    func values(for target: LaunchLocaleTarget) -> LaunchLocaleValues {
        let locale = target == .script ? installedScriptLocale : region
        return LaunchLocaleValues(timeZone: timeZone, language: language, locale: locale)
    }

    private var installedScriptLocale: String {
        guard !region.isEmpty else { return "" }
        let identifier = region + ".UTF-8"
        let categories = LC_COLLATE_MASK | LC_CTYPE_MASK | LC_MESSAGES_MASK
            | LC_MONETARY_MASK | LC_NUMERIC_MASK | LC_TIME_MASK
        // Test the locale without changing the process-wide C locale.
        guard let locale = newlocale(categories, identifier, nil) else { return "" }
        freelocale(locale)
        return identifier
    }

    static let utc = Self(title: "UTC", timeZone: "UTC", language: "", region: "")
}

struct LaunchLocaleTerritory: Identifiable {
    let code: String
    let cities: [LaunchLocalePreset]
    var id: String { code }

    func title(in locale: Locale) -> String {
        locale.localizedString(forRegionCode: code) ?? code
    }

    func citiesByLocalTime(at date: Date, locale: Locale,
                           localizedTitle: (LaunchLocalePreset) -> String) -> [LaunchLocalePreset] {
        cities.map { city in
            let offset = TimeZone(identifier: city.timeZone)?.secondsFromGMT(for: date) ?? 0
            return (city: city, offset: offset, title: localizedTitle(city))
        }.sorted { lhs, rhs in
            if lhs.offset != rhs.offset { return lhs.offset < rhs.offset }
            let order = lhs.title.compare(rhs.title, options: [.caseInsensitive, .diacriticInsensitive], locale: locale)
            return order == .orderedSame ? lhs.city.id < rhs.city.id : order == .orderedAscending
        }.map(\.city)
    }
}

struct LaunchLocaleContinent: Identifiable {
    let title: String
    let territories: [LaunchLocaleTerritory]
    var id: String { title }
}

enum LaunchLocalePresetCatalog {
    static let continents: [LaunchLocaleContinent] = [
        .init(title: "Asia", territories: [
            .init(code: "CN", cities: [
                .init(title: "Shanghai", timeZone: "Asia/Shanghai", language: "zh-Hans", region: "zh_CN")
            ]),
            .init(code: "HK", cities: [
                .init(title: "Hong Kong", timeZone: "Asia/Hong_Kong", language: "zh-Hant", region: "zh_HK")
            ]),
            .init(code: "TW", cities: [
                .init(title: "Taipei", timeZone: "Asia/Taipei", language: "zh-Hant", region: "zh_TW")
            ]),
            .init(code: "JP", cities: [
                .init(title: "Tokyo", timeZone: "Asia/Tokyo", language: "ja", region: "ja_JP"),
                .init(title: "Osaka", timeZone: "Asia/Tokyo", language: "ja", region: "ja_JP")
            ]),
            .init(code: "KR", cities: [
                .init(title: "Seoul", timeZone: "Asia/Seoul", language: "ko", region: "ko_KR")
            ]),
            .init(code: "SG", cities: [
                .init(title: "Singapore", timeZone: "Asia/Singapore", language: "en-SG", region: "en_SG")
            ]),
            .init(code: "IN", cities: [
                .init(title: "Mumbai", timeZone: "Asia/Kolkata", language: "en-IN", region: "en_IN"),
                .init(title: "Bengaluru", timeZone: "Asia/Kolkata", language: "en-IN", region: "en_IN")
            ]),
            .init(code: "ID", cities: [
                .init(title: "Jakarta", timeZone: "Asia/Jakarta", language: "id", region: "id_ID")
            ])
        ]),
        .init(title: "Europe", territories: [
            .init(code: "GB", cities: [
                .init(title: "London", timeZone: "Europe/London", language: "en-GB", region: "en_GB")
            ]),
            .init(code: "FR", cities: [
                .init(title: "Paris", timeZone: "Europe/Paris", language: "fr", region: "fr_FR")
            ]),
            .init(code: "DE", cities: [
                .init(title: "Berlin", timeZone: "Europe/Berlin", language: "de", region: "de_DE"),
                .init(title: "Frankfurt", timeZone: "Europe/Berlin", language: "de", region: "de_DE"),
                .init(title: "Nuremberg", timeZone: "Europe/Berlin", language: "de", region: "de_DE")
            ]),
            .init(code: "ES", cities: [
                .init(title: "Madrid", timeZone: "Europe/Madrid", language: "es", region: "es_ES")
            ]),
            .init(code: "NL", cities: [
                .init(title: "Amsterdam", timeZone: "Europe/Amsterdam", language: "nl", region: "nl_NL")
            ]),
            .init(code: "FI", cities: [
                .init(title: "Helsinki", timeZone: "Europe/Helsinki", language: "fi", region: "fi_FI")
            ]),
            .init(code: "IT", cities: [
                .init(title: "Milan", timeZone: "Europe/Rome", language: "it", region: "it_IT")
            ]),
            .init(code: "PL", cities: [
                .init(title: "Warsaw", timeZone: "Europe/Warsaw", language: "pl", region: "pl_PL")
            ]),
            .init(code: "SE", cities: [
                .init(title: "Stockholm", timeZone: "Europe/Stockholm", language: "sv", region: "sv_SE")
            ])
        ]),
        .init(title: "North America", territories: [
            .init(code: "CA", cities: [
                .init(title: "Montréal", timeZone: "America/Toronto", language: "fr-CA", region: "fr_CA"),
                .init(title: "Toronto", timeZone: "America/Toronto", language: "en-CA", region: "en_CA")
            ]),
            .init(code: "US", cities: [
                .init(title: "New York", timeZone: "America/New_York", language: "en-US", region: "en_US"),
                .init(title: "Los Angeles", timeZone: "America/Los_Angeles", language: "en-US", region: "en_US"),
                .init(title: "San Francisco", timeZone: "America/Los_Angeles", language: "en-US", region: "en_US"),
                .init(title: "San Jose", timeZone: "America/Los_Angeles", language: "en-US", region: "en_US"),
                .init(title: "Seattle", timeZone: "America/Los_Angeles", language: "en-US", region: "en_US"),
                .init(title: "Birmingham, AL", timeZone: "America/Chicago", language: "en-US", region: "en_US"),
                .init(title: "Chicago", timeZone: "America/Chicago", language: "en-US", region: "en_US"),
                .init(title: "Dallas", timeZone: "America/Chicago", language: "en-US", region: "en_US"),
                .init(title: "Ashburn", timeZone: "America/New_York", language: "en-US", region: "en_US"),
                .init(title: "Miami", timeZone: "America/New_York", language: "en-US", region: "en_US"),
                .init(title: "Atlanta", timeZone: "America/New_York", language: "en-US", region: "en_US")
            ]),
            .init(code: "MX", cities: [
                .init(title: "Mexico City", timeZone: "America/Mexico_City", language: "es-MX", region: "es_MX")
            ])
        ]),
        .init(title: "South America", territories: [
            .init(code: "BR", cities: [
                .init(title: "São Paulo", timeZone: "America/Sao_Paulo", language: "pt-BR", region: "pt_BR")
            ]),
            .init(code: "CL", cities: [
                .init(title: "Santiago", timeZone: "America/Santiago", language: "es-CL", region: "es_CL")
            ])
        ]),
        .init(title: "Oceania", territories: [
            .init(code: "AU", cities: [
                .init(title: "Sydney", timeZone: "Australia/Sydney", language: "en-AU", region: "en_AU"),
                .init(title: "Melbourne", timeZone: "Australia/Melbourne", language: "en-AU", region: "en_AU")
            ])
        ]),
        .init(title: "Africa", territories: [
            .init(code: "ZA", cities: [
                .init(title: "Johannesburg", timeZone: "Africa/Johannesburg", language: "en-ZA", region: "en_ZA")
            ])
        ])
    ]
}
