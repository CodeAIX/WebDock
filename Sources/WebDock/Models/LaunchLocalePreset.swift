import Foundation

enum LaunchLocaleTarget {
    case application, script

    var fields: [LaunchLocaleField] {
        switch self {
        case .application: [.timeZone, .applicationLanguage, .regionFormat]
        case .script: [.timeZone, .scriptLocale]
        }
    }
}

enum LaunchLocaleField: String, Identifiable {
    case timeZone = "TZ"
    case applicationLanguage = "-AppleLanguages"
    case regionFormat = "-AppleLocale"
    case scriptLocale = "LANG"

    var id: Self { self }

    var isArgument: Bool {
        self == .applicationLanguage || self == .regionFormat
    }

    func argumentIndices(in arguments: [LaunchArgumentDraft]) -> [Int] {
        let end = arguments.firstIndex { $0.value == "--" } ?? arguments.endIndex
        var indices: [Int] = []
        for index in arguments.indices.prefix(end) {
            let token = arguments[index].value
            if token == rawValue {
                indices.append(index)
                let next = index + 1
                // An incomplete flag must not consume the next flag or the positional separator.
                if next < end, !arguments[next].value.hasPrefix("-") { indices.append(next) }
            } else if token.hasPrefix(rawValue + "=") {
                indices.append(index)
            }
        }
        return indices
    }
}

struct LaunchLocaleValues {
    var timeZone = ""
    var language = ""
    var locale = ""

    func isValid(for target: LaunchLocaleTarget) -> Bool {
        let zone = timeZone.trimmingCharacters(in: .whitespacesAndNewlines)
        guard zone.isEmpty || zone == "UTC" || (zone.contains("/") && TimeZone(identifier: zone) != nil) else {
            return false
        }
        switch target {
        case .application:
            return matches(language, #"[A-Za-z]{2,8}(?:-[A-Za-z0-9]{1,8})*"#)
                && matches(locale, #"[A-Za-z]{2,8}(?:[_-][A-Za-z0-9]{1,8})*"#)
        case .script:
            return matches(locale, #"[A-Za-z]{1,8}(?:_[A-Za-z0-9]{1,8})?(?:\.[A-Za-z0-9_-]+)?(?:@[A-Za-z0-9_-]+)?"#)
        }
    }

    private func matches(_ value: String, _ pattern: String) -> Bool {
        let value = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty || value.range(of: "\\A" + pattern + "\\z", options: .regularExpression) != nil
    }

    func changes(for target: LaunchLocaleTarget, removeOverrides: Bool,
                 arguments: [LaunchArgumentDraft], environment: [LaunchEnvironmentValue]) -> [LaunchLocaleChange] {
        target.fields.compactMap { field in
            let existing = field.isArgument
                ? field.argumentIndices(in: arguments).map { arguments[$0].value }
                : environment.filter { $0.name == field.rawValue }.map(\.value)
            let value: String?
            switch field {
            case .timeZone: value = populated(timeZone)
            case .applicationLanguage: value = populated(language).map { "(\($0))" }
            case .regionFormat, .scriptLocale: value = populated(locale)
            }
            if removeOverrides {
                return existing.isEmpty ? nil : LaunchLocaleChange(field: field, value: nil, existing: existing)
            }
            guard let value else { return nil }
            let expected = field.isArgument ? [field.rawValue, value] : [value]
            guard existing != expected else { return nil }
            return LaunchLocaleChange(field: field, value: value, existing: existing)
        }
    }

    private func populated(_ value: String) -> String? {
        let value = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty ? nil : value
    }
}

struct LaunchLocaleChange: Identifiable {
    let field: LaunchLocaleField
    let value: String?
    let existing: [String]
    var id: LaunchLocaleField { field }

    func apply(to arguments: inout [LaunchArgumentDraft], environment: inout [LaunchEnvironmentValue]) {
        if field.isArgument {
            let indices = field.argumentIndices(in: arguments)
            let start = indices.first ?? arguments.firstIndex { $0.value == "--" } ?? arguments.endIndex
            for index in indices.reversed() { arguments.remove(at: index) }
            if let value {
                arguments.insert(contentsOf: [LaunchArgumentDraft(value: field.rawValue), LaunchArgumentDraft(value: value)],
                                 at: start)
            }
        } else {
            let indices = environment.indices.filter { environment[$0].name == field.rawValue }
            if let value, let first = indices.first {
                environment[first].value = value
                for index in indices.dropFirst().reversed() { environment.remove(at: index) }
            } else if let value {
                environment.append(LaunchEnvironmentValue(name: field.rawValue, value: value))
            } else {
                for index in indices.reversed() { environment.remove(at: index) }
            }
        }
    }
}

struct LaunchLocalePreset: Identifiable {
    let title: String
    let timeZone: String
    let language: String
    let region: String
    var id: String { title }

    func values(for target: LaunchLocaleTarget) -> LaunchLocaleValues {
        let locale = target == .script && !region.isEmpty ? region + ".UTF-8" : region
        return LaunchLocaleValues(timeZone: timeZone, language: language, locale: locale)
    }

    static let utc = Self(title: "UTC", timeZone: "UTC", language: "", region: "")

    static let cities: [Self] = [
        .init(title: "Shanghai", timeZone: "Asia/Shanghai", language: "zh-Hans", region: "zh_CN"),
        .init(title: "Hong Kong", timeZone: "Asia/Hong_Kong", language: "zh-Hant", region: "zh_HK"),
        .init(title: "Taipei", timeZone: "Asia/Taipei", language: "zh-Hant", region: "zh_TW"),
        .init(title: "Tokyo", timeZone: "Asia/Tokyo", language: "ja", region: "ja_JP"),
        .init(title: "Seoul", timeZone: "Asia/Seoul", language: "ko", region: "ko_KR"),
        .init(title: "Singapore", timeZone: "Asia/Singapore", language: "en-SG", region: "en_SG"),
        .init(title: "Sydney", timeZone: "Australia/Sydney", language: "en-AU", region: "en_AU"),
        .init(title: "London", timeZone: "Europe/London", language: "en-GB", region: "en_GB"),
        .init(title: "Paris", timeZone: "Europe/Paris", language: "fr", region: "fr_FR"),
        .init(title: "Berlin", timeZone: "Europe/Berlin", language: "de", region: "de_DE"),
        .init(title: "Madrid", timeZone: "Europe/Madrid", language: "es", region: "es_ES"),
        .init(title: "Montréal", timeZone: "America/Toronto", language: "fr-CA", region: "fr_CA"),
        .init(title: "New York", timeZone: "America/New_York", language: "en-US", region: "en_US"),
        .init(title: "Los Angeles", timeZone: "America/Los_Angeles", language: "en-US", region: "en_US"),
        .init(title: "São Paulo", timeZone: "America/Sao_Paulo", language: "pt-BR", region: "pt_BR")
    ]
}
