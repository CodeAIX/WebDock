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
            Button(action: newApp) { Label(L10n.tr("Local App"), systemImage: "app") }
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
    @State private var showAdvanced = false
    @State private var showProxies = false
    @State private var errorMessage: String?

    init(store: LocalLaunchStore, launcher: LocalAppLauncher, draft: LocalAppShortcut,
         onSaved: @escaping (LocalAppShortcut) -> Void = { _ in }) {
        self.store = store
        self.launcher = launcher
        self.onSaved = onSaved
        _draft = State(initialValue: draft)
    }

    private var isEditing: Bool { store.apps.contains { $0.id == draft.id } }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(isEditing ? L10n.tr("Edit Local App") : L10n.tr("New Local App"))
                .font(.title2.weight(.semibold))
            Form {
                Section(L10n.tr("Local App")) {
                    TextField(L10n.tr("Name"), text: $draft.name)
                    HStack {
                        Text(draft.appPath.isEmpty ? L10n.tr("No application selected") : draft.appPath)
                            .lineLimit(1).truncationMode(.middle)
                            .foregroundStyle(.secondary)
                            .help(draft.appPath)
                        Spacer()
                        Button(L10n.tr("Choose App…"), action: chooseApp)
                    }
                }
                Section(L10n.tr("Proxy Preset")) {
                    LaunchProxyPresetPicker(selection: $draft.proxyPresetID, presets: store.proxies)
                    if draft.proxyPresetID != nil {
                        Picker(L10n.tr("Apply Proxy Using"), selection: $draft.proxyMethod) {
                            ForEach(LaunchProxyMethod.allCases) { Text($0.label).tag($0) }
                        }
                        Text(L10n.tr("The target app must support the selected proxy method."))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Button(L10n.tr("Manage Proxy Presets…")) { showProxies = true }
                }
                Section {
                    DisclosureGroup(isExpanded: $showAdvanced) {
                        LaunchArgumentFields(arguments: $draft.arguments)
                        LaunchEnvironmentFields(entries: $draft.environment)
                        Toggle(L10n.tr("Launch an independent instance"), isOn: $draft.independentInstance)
                        Text(L10n.tr("Choose this for apps that support multiple instances. WebDock gives supported Chromium browsers a separate data folder."))
                            .font(.caption).foregroundStyle(.secondary)
                    } label: {
                        Text(L10n.tr("Advanced"))
                    }
                }
            }
            .formStyle(.grouped)
            HStack {
                Spacer()
                Button(L10n.tr("Cancel"), role: .cancel) { dismiss() }
                Button(isEditing ? L10n.tr("Save") : L10n.tr("Create"), action: save)
                    .keyboardShortcut(.defaultAction)
                    .disabled(draft.appPath.isEmpty)
            }
        }
        .padding(20)
        .frame(width: 580, height: 530)
        .onAppear {
            showAdvanced = !draft.arguments.isEmpty || !draft.environment.isEmpty || draft.independentInstance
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
            _ = try launcher.request(for: draft, presets: store.proxies)
            try store.save(draft)
            onSaved(draft)
            dismiss()
        } catch {
            errorMessage = L10n.errorDescription(error)
        }
    }
}

struct LaunchArgumentFields: View {
    @Binding var arguments: [String]

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(L10n.tr("Launch Arguments")).font(.subheadline.weight(.semibold))
            ForEach(arguments.indices, id: \.self) { index in
                HStack {
                    TextField(L10n.tr("Argument %ld", index + 1), text: $arguments[index])
                    Button {
                        arguments.remove(at: index)
                    } label: {
                        Image(systemName: "minus.circle")
                    }
                    .buttonStyle(.borderless)
                    .accessibilityLabel(L10n.tr("Remove argument %ld", index + 1))
                }
            }
            Button(L10n.tr("Add Argument")) { arguments.append("") }
        }
    }
}

struct LaunchEnvironmentFields: View {
    @Binding var entries: [LaunchEnvironmentValue]

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(L10n.tr("Environment Variables")).font(.subheadline.weight(.semibold))
            ForEach($entries) { $entry in
                HStack {
                    TextField(L10n.tr("Variable Name"), text: $entry.name)
                    TextField(L10n.tr("Value"), text: $entry.value)
                    Button {
                        entries.removeAll { $0.id == entry.id }
                    } label: {
                        Image(systemName: "minus.circle")
                    }
                    .buttonStyle(.borderless)
                    .accessibilityLabel(L10n.tr("Remove variable"))
                }
            }
            Button(L10n.tr("Add Variable")) { entries.append(LaunchEnvironmentValue()) }
            Text(L10n.tr("Values are stored on this Mac. Enter values that do not contain credentials."))
                .font(.caption).foregroundStyle(.secondary)
        }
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
