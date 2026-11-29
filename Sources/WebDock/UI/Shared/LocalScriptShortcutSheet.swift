import AppKit
import SwiftUI

struct LocalScriptShortcutSheet: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var language = AppLanguage.shared
    @ObservedObject private var store: LocalLaunchStore
    private let launcher: LocalScriptLauncher
    private let onSaved: (LocalScriptShortcut) -> Void
    @State private var draft: LocalScriptShortcut
    @State private var showAdvanced = false
    @State private var showProxies = false
    @State private var errorMessage: String?

    init(store: LocalLaunchStore, launcher: LocalScriptLauncher, draft: LocalScriptShortcut,
         onSaved: @escaping (LocalScriptShortcut) -> Void = { _ in }) {
        self.store = store
        self.launcher = launcher
        self.onSaved = onSaved
        _draft = State(initialValue: draft)
    }

    private var isEditing: Bool { store.scripts.contains { $0.id == draft.id } }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(isEditing ? L10n.tr("Edit Script") : L10n.tr("New Script"))
                .font(.title2.weight(.semibold))
            Form {
                Section(L10n.tr("Script")) {
                    TextField(L10n.tr("Name"), text: $draft.name)
                    pathRow(draft.scriptPath, placeholder: L10n.tr("No script selected"), button: L10n.tr("Choose Script…")) {
                        if let url = chooseFile(currentPath: draft.scriptPath) {
                            draft.scriptPath = url.path
                            if draft.name.isEmpty { draft.name = url.deletingPathExtension().lastPathComponent }
                        }
                    }
                    Picker(L10n.tr("Open App After Success"), selection: $draft.appAfterSuccessID) {
                        Text(L10n.tr("None")).tag(nil as UUID?)
                        ForEach(store.apps) { app in Text(app.name).tag(Optional(app.id)) }
                        if let id = draft.appAfterSuccessID, !store.apps.contains(where: { $0.id == id }) {
                            Text(L10n.tr("Missing App shortcut")).tag(Optional(id))
                        }
                    }
                    if draft.appAfterSuccessID != nil {
                        Text(L10n.tr("The App uses the launch settings from its own shortcut."))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                Section {
                    DisclosureGroup(isExpanded: $showAdvanced) {
                        HStack {
                            TextField(L10n.tr("Interpreter Path"), text: $draft.interpreterPath)
                            Button(L10n.tr("Choose Interpreter…")) {
                                if let url = chooseFile(currentPath: draft.interpreterPath) { draft.interpreterPath = url.path }
                            }
                        }
                        pathRow(draft.workingDirectory, placeholder: L10n.tr("Script’s folder"), button: L10n.tr("Choose Folder…")) {
                            if let url = chooseFile(currentPath: draft.workingDirectory, directory: true) {
                                draft.workingDirectory = url.path
                            }
                        }
                        if !draft.workingDirectory.isEmpty {
                            Button(L10n.tr("Use Script’s Folder")) { draft.workingDirectory = "" }
                        }
                        LaunchProxyPresetPicker(selection: $draft.proxyPresetID, presets: store.proxies)
                        Button(L10n.tr("Manage Proxy Presets…")) { showProxies = true }
                        LaunchArgumentFields(arguments: $draft.arguments)
                        LaunchEnvironmentFields(entries: $draft.environment)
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
                    .disabled(draft.scriptPath.isEmpty)
            }
        }
        .padding(20)
        .frame(width: 580, height: 530)
        .onAppear {
            showAdvanced = draft.interpreterPath != "/bin/zsh" || !draft.workingDirectory.isEmpty
                || !draft.arguments.isEmpty || !draft.environment.isEmpty || draft.proxyPresetID != nil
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

    private func pathRow(_ path: String, placeholder: String, button: String, choose: @escaping () -> Void) -> some View {
        HStack {
            Text(path.isEmpty ? placeholder : path)
                .lineLimit(1).truncationMode(.middle)
                .foregroundStyle(.secondary)
                .help(path)
            Spacer()
            Button(button, action: choose)
        }
    }

    private func chooseFile(currentPath: String, directory: Bool = false) -> URL? {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = directory
        panel.canChooseFiles = !directory
        if !currentPath.isEmpty {
            let current = URL(fileURLWithPath: currentPath)
            panel.directoryURL = directory ? current : current.deletingLastPathComponent()
        }
        return panel.runModal() == .OK ? panel.url : nil
    }

    private func save() {
        do {
            draft.name = draft.name.trimmingCharacters(in: .whitespacesAndNewlines)
            _ = try launcher.makeProcess(for: draft, presets: store.proxies)
            if let id = draft.appAfterSuccessID, !store.apps.contains(where: { $0.id == id }) {
                throw LocalScriptError.missingApp
            }
            try store.save(draft)
            onSaved(draft)
            dismiss()
        } catch {
            errorMessage = L10n.errorDescription(error)
        }
    }
}

struct ScriptRunSummary: View {
    let state: LocalScriptRunState?

    var body: some View {
        if let state {
            HStack {
                if state.isRunning { ProgressView().controlSize(.small) }
                Text(state.summary)
            }
        } else {
            Text(L10n.tr("This script has not run in this WebDock session.")).foregroundStyle(.secondary)
        }
    }
}

struct ScriptRunSheet: View {
    let name: String
    let id: UUID
    @ObservedObject var launcher: LocalScriptLauncher
    @ObservedObject private var language = AppLanguage.shared
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let state = launcher.runs[id]
        let output = state?.output ?? ""
        VStack(alignment: .leading, spacing: 12) {
            Text(name).font(.title2.weight(.semibold))
            ScriptRunSummary(state: state)
            ScrollView {
                Text(output.isEmpty ? L10n.tr("No output.") : output)
                    .font(.system(.body, design: .monospaced))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(10)
            }
            .background(.quaternary, in: RoundedRectangle(cornerRadius: 8))
            HStack {
                Spacer()
                Button(L10n.tr("Done")) { dismiss() }.keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 580, height: 360)
    }
}

struct ScriptShortcutIcon: View {
    let size: CGFloat

    var body: some View {
        Image(systemName: "terminal.fill")
            .resizable()
            .aspectRatio(contentMode: .fit)
            .foregroundStyle(.secondary)
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}
