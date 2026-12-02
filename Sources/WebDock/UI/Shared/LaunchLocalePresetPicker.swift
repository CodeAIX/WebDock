import SwiftUI

struct LaunchLocalePresetPicker: View {
    let target: LaunchLocaleTarget
    @Binding var arguments: [LaunchArgumentDraft]
    @Binding var environment: [LaunchEnvironmentValue]
    @State private var isPresented = false

    var body: some View {
        LabeledContent(L10n.tr("Language and Time Zone")) {
            Button(L10n.tr("Choose Preset…")) { isPresented = true }
                .accessibilityLabel(L10n.tr("Choose Language and Time Zone Preset"))
                .popover(isPresented: $isPresented) {
                    LaunchLocalePresetForm(target: target, arguments: arguments, environment: environment) { changes in
                        var updatedArguments = arguments
                        var updatedEnvironment = environment
                        for change in changes {
                            change.apply(to: &updatedArguments, environment: &updatedEnvironment)
                        }
                        arguments = updatedArguments
                        environment = updatedEnvironment
                        isPresented = false
                    } cancel: {
                        isPresented = false
                    }
                }
        }
    }
}

private struct LaunchLocalePresetForm: View {
    private enum Selection: Hashable {
        case system, custom, preset(String)
    }

    let target: LaunchLocaleTarget
    let arguments: [LaunchArgumentDraft]
    let environment: [LaunchEnvironmentValue]
    let apply: ([LaunchLocaleChange]) -> Void
    let cancel: () -> Void
    @State private var selection = Selection.system
    @State private var values = LaunchLocaleValues()
    @State private var replacements: Set<LaunchLocaleField> = []

    private var choices: [LaunchLocalePreset] { [.utc] + LaunchLocalePreset.cities }

    var body: some View {
        let changes = values.changes(for: target, removeOverrides: selection == .system,
                                     arguments: arguments, environment: environment)
        let selected = changes.filter { $0.existing.isEmpty || replacements.contains($0.field) }
        let isValid = values.isValid(for: target)
        VStack(alignment: .leading, spacing: 0) {
            Text(L10n.tr("Language and Time Zone"))
                .font(.headline)
                .padding(14)
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        fieldLabel("Preset")
                        Picker(L10n.tr("Preset"), selection: Binding(get: { selection }, set: select)) {
                            Text(L10n.tr("Follow System")).tag(Selection.system)
                            ForEach(choices) { preset in
                                Text(L10n.tr(preset.title)).tag(Selection.preset(preset.id))
                            }
                            Text(L10n.tr("Custom")).tag(Selection.custom)
                        }
                        .labelsHidden()
                    }
                    if selection != .system {
                        input("Time Zone", example: "Asia/Tokyo", field: .timeZone, value: \.timeZone)
                        if target == .application {
                            input("Application Language", example: "ja", field: .applicationLanguage, value: \.language)
                            input("Region Format", example: "ja_JP", field: .regionFormat, value: \.locale)
                        } else {
                            input("Script Locale", example: "ja_JP.UTF-8", field: .scriptLocale, value: \.locale)
                        }
                        if !isValid {
                            Text(L10n.tr("Check the time zone and locale codes."))
                                .foregroundStyle(.secondary)
                        }
                    }
                    Divider().padding(.vertical, 2)
                    Text(L10n.tr("Changes")).font(.subheadline.weight(.semibold))
                    if changes.isEmpty {
                        Text(L10n.tr("No changes to apply.")).foregroundStyle(.secondary)
                    }
                    ForEach(changes) { change in
                        preview(change)
                    }
                    if changes.contains(where: { $0.field == .scriptLocale && $0.value != nil }),
                       environment.contains(where: { $0.name.hasPrefix("LC_") && !$0.value.isEmpty }) {
                        Text(L10n.tr("Existing LC_ALL or LC_* variables can take precedence over LANG."))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(14)
            }
            Divider()
            HStack {
                Spacer()
                Button(L10n.tr("Cancel"), role: .cancel, action: cancel)
                Button(L10n.tr("Apply Preset")) { apply(selected) }
                    .keyboardShortcut(.defaultAction)
                    .disabled(!isValid || selected.isEmpty)
            }
            .padding(14)
        }
        .frame(width: 485, height: 435)
    }

    private func select(_ choice: Selection) {
        selection = choice
        replacements.removeAll()
        switch choice {
        case .system: values = LaunchLocaleValues()
        case .custom: break
        case .preset(let id):
            if let preset = choices.first(where: { $0.id == id }) {
                values = preset.values(for: target)
            }
        }
    }

    private func input(_ title: String, example: String, field: LaunchLocaleField,
                       value: WritableKeyPath<LaunchLocaleValues, String>) -> some View {
        HStack {
            fieldLabel(title)
            TextField(L10n.tr(title), text: Binding {
                values[keyPath: value]
            } set: { newValue in
                values[keyPath: value] = newValue
                selection = .custom
                replacements.remove(field)
            }, prompt: Text(verbatim: example))
                .labelsHidden()
                .textFieldStyle(.roundedBorder)
                .multilineTextAlignment(.leading)
                .frame(width: 205)
        }
    }

    private func fieldLabel(_ title: String) -> some View {
        Text(L10n.tr(title))
            .frame(width: 140, alignment: .leading)
            .accessibilityHidden(true)
    }

    private func preview(_ change: LaunchLocaleChange) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            if !change.existing.isEmpty {
                Toggle(L10n.tr(change.value == nil ? "Remove %@ override" : "Replace %@", change.field.rawValue),
                       isOn: Binding {
                    replacements.contains(change.field)
                } set: { enabled in
                    if enabled { replacements.insert(change.field) }
                    else { replacements.remove(change.field) }
                })
                .toggleStyle(.checkbox)
                Text(L10n.tr("Current value · %@", change.existing.joined(separator: change.field.isArgument ? " " : ", ")))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
            if let value = change.value {
                Text(verbatim: change.field.rawValue + (change.field.isArgument ? " " : "=") + value)
                    .font(.system(.body, design: .monospaced))
                    .textSelection(.enabled)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
