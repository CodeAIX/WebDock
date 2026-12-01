import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct NewLaunchItemMenu: View {
    let newWebsite: () -> Void
    let newApp: () -> Void
    let newScript: () -> Void

    var body: some View {
        Menu {
            Button(action: newWebsite) { Label(L10n.tr("Website"), systemImage: "globe") }
            Button(action: newApp) { Label(L10n.tr("Application"), systemImage: "app") }
            Button(action: newScript) { Label(L10n.tr("Script"), systemImage: "terminal") }
        } label: {
            Image(systemName: "plus")
        }
        .menuIndicator(.hidden)
        .help(L10n.tr("New Shortcut"))
        .accessibilityLabel(L10n.tr("New Shortcut"))
    }
}

struct LocalAppShortcutSheet: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var language = AppLanguage.shared
    @ObservedObject var store: LocalLaunchStore
    let launcher: LocalAppLauncher
    let onSaved: (LocalAppShortcut) -> Void
    @State private var draft: LocalAppShortcut
    @State private var arguments: [LaunchArgumentDraft]
    @State private var showAdvanced = false
    @State private var showProxies = false
    @State private var errorMessage: String?

    init(store: LocalLaunchStore, launcher: LocalAppLauncher, draft: LocalAppShortcut,
         onSaved: @escaping (LocalAppShortcut) -> Void = { _ in }) {
        self.store = store
        self.launcher = launcher
        self.onSaved = onSaved
        _draft = State(initialValue: draft)
        _arguments = State(initialValue: draft.arguments.map { LaunchArgumentDraft(value: $0) })
    }

    private var isEditing: Bool { store.apps.contains { $0.id == draft.id } }

    var body: some View {
        LocalLaunchEditor(
            title: isEditing ? L10n.tr("Edit Application") : L10n.tr("New Application"),
            isEditing: isEditing, canSave: !draft.appPath.isEmpty,
            showAdvanced: $showAdvanced, save: save
        ) {
            Section {
                LaunchFileRow(
                    title: L10n.tr("Application"), path: draft.appPath,
                    placeholder: L10n.tr("No application selected"),
                    button: L10n.tr("Choose Application…"), choose: chooseApp
                )
                TextField(L10n.tr("Name"), text: $draft.name)
            }
            Section {
                LaunchProxyPresetPicker(selection: $draft.proxyPresetID, presets: store.proxies)
                if draft.proxyPresetID != nil {
                    Picker(L10n.tr("Apply Proxy Using"), selection: $draft.proxyMethod) {
                        ForEach(LaunchProxyMethod.allCases) { Text($0.label).tag($0) }
                    }
                    Text(L10n.tr("The target app must support the selected proxy method."))
                        .font(.caption).foregroundStyle(.secondary)
                }
                LaunchProxyPresetsButton { showProxies = true }
            }
        } advanced: {
            Section(L10n.tr("Launch Behavior")) {
                Toggle(L10n.tr("Launch an independent instance"), isOn: $draft.independentInstance)
                Text(L10n.tr("Choose this for apps that support multiple instances. WebDock gives supported Chromium browsers a separate data folder."))
                    .font(.caption).foregroundStyle(.secondary)
            }
            LaunchArgumentFields(arguments: $arguments)
            LaunchEnvironmentFields(entries: $draft.environment)
        }
        .sheet(isPresented: $showProxies) { LocalProxyPresetsSheet(store: store) }
        .alert("WebDock", isPresented: Binding(
            get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } }
        )) {
            Button(L10n.tr("OK"), role: .cancel) {}
        } message: {
            Text(errorMessage ?? "")
        }
    }

    private func chooseApp() {
        let panel = NSOpenPanel()
        panel.directoryURL = URL(fileURLWithPath: "/Applications", isDirectory: true)
        panel.allowedContentTypes = [.applicationBundle]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            draft.bundleIdentifier = try LocalAppLauncher.bundleIdentifier(at: url)
            draft.appPath = url.path
            if draft.name.isEmpty { draft.name = draft.appName }
        } catch {
            errorMessage = L10n.errorDescription(error)
        }
    }

    private func save() {
        do {
            draft.name = draft.name.trimmingCharacters(in: .whitespacesAndNewlines)
            draft.arguments = arguments.map(\.value)
            _ = try launcher.request(for: draft, presets: store.proxies)
            try store.save(draft)
            onSaved(draft)
            dismiss()
        } catch {
            errorMessage = L10n.errorDescription(error)
        }
    }
}

struct LocalLaunchEditor<Basic: View, Advanced: View>: View {
    @Environment(\.dismiss) private var dismiss
    let title: String
    let isEditing: Bool
    let canSave: Bool
    @Binding var showAdvanced: Bool
    let save: () -> Void
    @ViewBuilder let basic: () -> Basic
    @ViewBuilder let advanced: () -> Advanced

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title).font(.title2.weight(.semibold))
            Picker(L10n.tr("Shortcut Settings"), selection: $showAdvanced) {
                Text(L10n.tr("Basic")).tag(false)
                Text(L10n.tr("Advanced")).tag(true)
            }
            .pickerStyle(.segmented)
            .labelsHidden()

            Form {
                if showAdvanced { advanced() }
                else { basic() }
            }
            .formStyle(.grouped)
            .id(showAdvanced)

            HStack {
                Spacer()
                Button(L10n.tr("Cancel"), role: .cancel) { dismiss() }
                Button(isEditing ? L10n.tr("Save") : L10n.tr("Create"), action: save)
                    .keyboardShortcut(.defaultAction)
                    .disabled(!canSave)
            }
        }
        .padding(20)
        .frame(width: 580, height: 530)
    }
}

struct LaunchFileRow: View {
    let title: String
    let path: String
    let placeholder: String
    let button: String
    let choose: () -> Void

    var body: some View {
        LabeledContent(title) {
            HStack {
                Text(path.isEmpty ? placeholder : path)
                    .lineLimit(1).truncationMode(.middle)
                    .foregroundStyle(.secondary)
                    .help(path)
                Button(button, action: choose)
                    .fixedSize()
            }
        }
    }
}

struct LaunchArgumentDraft: Identifiable {
    let id = UUID()
    var value = ""
}

extension Binding {
    /// AppKit may deliver a text-field update after its row has been removed.
    func launchField<Row: Identifiable>(
        _ row: Row,
        _ keyPath: WritableKeyPath<Row, String>
    ) -> Binding<String> where Value == [Row] {
        Binding<String> {
            wrappedValue.first { $0.id == row.id }?[keyPath: keyPath] ?? row[keyPath: keyPath]
        } set: { value in
            var rows = wrappedValue
            guard let index = rows.firstIndex(where: { $0.id == row.id }) else { return }
            rows[index][keyPath: keyPath] = value
            wrappedValue = rows
        }
    }
}

struct LaunchArgumentFields: View {
    @Binding var arguments: [LaunchArgumentDraft]

    var body: some View {
        Section {
            HStack {
                Text(L10n.tr("Launch Arguments")).fontWeight(.semibold)
                Spacer()
                Button { arguments.append(LaunchArgumentDraft()) } label: {
                    Label(L10n.tr("Add Argument"), systemImage: "plus")
                }
            }
            ForEach(Array(arguments.enumerated()), id: \.element.id) { index, row in
                LabeledContent(L10n.tr("Argument %ld", index + 1)) {
                    HStack(spacing: 8) {
                        TextField(L10n.tr("Argument %ld", index + 1), text: $arguments.launchField(row, \.value))
                            .labelsHidden()
                            .textFieldStyle(.roundedBorder)
                            .accessibilityLabel(L10n.tr("Argument %ld", index + 1))
                        Button {
                            arguments.removeAll { $0.id == row.id }
                        } label: {
                            Image(systemName: "minus.circle")
                        }
                        .buttonStyle(.borderless)
                        .accessibilityLabel(L10n.tr("Remove argument %ld", index + 1))
                    }
                }
            }
        }
    }
}

struct LaunchEnvironmentFields: View {
    @Binding var entries: [LaunchEnvironmentValue]

    var body: some View {
        Section {
            HStack {
                Text(L10n.tr("Environment Variables")).fontWeight(.semibold)
                Spacer()
                Button { entries.append(LaunchEnvironmentValue()) } label: {
                    Label(L10n.tr("Add Variable"), systemImage: "plus")
                }
            }
            ForEach(entries) { entry in
                HStack(spacing: 8) {
                    TextField(L10n.tr("Variable Name"), text: $entries.launchField(entry, \.name))
                        .accessibilityLabel(L10n.tr("Variable Name"))
                        .frame(maxWidth: 160)
                    TextField(L10n.tr("Value"), text: $entries.launchField(entry, \.value))
                        .accessibilityLabel(L10n.tr("Value"))
                    Button {
                        entries.removeAll { $0.id == entry.id }
                    } label: {
                        Image(systemName: "minus.circle")
                    }
                    .buttonStyle(.borderless)
                    .accessibilityLabel(L10n.tr("Remove variable"))
                }
                .textFieldStyle(.roundedBorder)
            }
            if !entries.isEmpty {
                Text(L10n.tr("Values are stored on this Mac. Enter values that do not contain credentials."))
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}

struct LaunchProxyPresetsButton: View {
    let action: () -> Void

    var body: some View {
        Button(L10n.tr("Manage Proxy Presets…"), action: action)
            .frame(maxWidth: .infinity, alignment: .trailing)
    }
}

struct LaunchProxyPresetPicker: View {
    @Binding var selection: UUID?
    let presets: [LaunchProxyPreset]

    var body: some View {
        Picker(L10n.tr("Proxy Preset"), selection: $selection) {
            Text(L10n.tr("None")).tag(nil as UUID?)
            ForEach(presets) { preset in Text(preset.name).tag(Optional(preset.id)) }
            if let selection, !presets.contains(where: { $0.id == selection }) {
                Text(L10n.tr("Missing preset")).tag(Optional(selection))
            }
        }
    }
}
