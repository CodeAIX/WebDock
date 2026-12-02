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
