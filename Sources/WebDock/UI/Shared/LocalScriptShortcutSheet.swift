import AppKit
import SwiftUI

struct LocalScriptShortcutSheet: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var language = AppLanguage.shared
    @ObservedObject private var store: LocalLaunchStore
    private let launcher: LocalScriptLauncher
    private let onSaved: (LocalScriptShortcut) -> Void
    @State private var draft: LocalScriptShortcut
    @State private var arguments: [LaunchArgumentDraft]
    @State private var requiredEnvironmentValues: Set<UUID> = []
    @State private var showAdvanced = false
    @State private var showProxies = false
    @State private var errorMessage: String?

    init(store: LocalLaunchStore, launcher: LocalScriptLauncher, draft: LocalScriptShortcut,
         onSaved: @escaping (LocalScriptShortcut) -> Void = { _ in }) {
        self.store = store
        self.launcher = launcher
        self.onSaved = onSaved
        _draft = State(initialValue: draft)
        _arguments = State(initialValue: draft.arguments.map { LaunchArgumentDraft(value: $0) })
    }

    private var isEditing: Bool { store.scripts.contains { $0.id == draft.id } }

    var body: some View {
        LocalLaunchEditor(
            title: isEditing ? L10n.tr("Edit Script") : L10n.tr("New Script"),
            isEditing: isEditing, canSave: !draft.scriptPath.isEmpty,
            hasIncompletePresets: arguments.contains(where: \.needsValue) || draft.environment.contains {
                requiredEnvironmentValues.contains($0.id) && $0.value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            },
            showAdvanced: $showAdvanced, save: save
        ) {
            Section {
                LaunchFileRow(
                    title: L10n.tr("Script"), path: draft.scriptPath,
                    placeholder: L10n.tr("No script selected"), button: L10n.tr("Choose Script…")
                ) {
                    if let url = chooseFile(currentPath: draft.scriptPath) {
                        draft.scriptPath = url.path
                        if draft.name.isEmpty { draft.name = url.deletingPathExtension().lastPathComponent }
                    }
                }
                TextField(L10n.tr("Name"), text: $draft.name)
                Picker(L10n.tr("Open Application After Success"), selection: $draft.appAfterSuccessID) {
                    Text(L10n.tr("None")).tag(nil as UUID?)
                    ForEach(store.apps) { app in Text(app.name).tag(Optional(app.id)) }
                    if let id = draft.appAfterSuccessID, !store.apps.contains(where: { $0.id == id }) {
                        Text(L10n.tr("Missing application shortcut")).tag(Optional(id))
                    }
                }
                if draft.appAfterSuccessID != nil {
                    Text(L10n.tr("The application uses the launch settings from its own shortcut."))
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            Section {
                LaunchLocalePresetPicker(target: .script, arguments: $arguments, environment: $draft.environment)
            }
            Section {
                LaunchProxyPresetPicker(selection: $draft.proxyPresetID, presets: store.proxies)
                LaunchProxyPresetsButton { showProxies = true }
            }
        } advanced: {
            Section(L10n.tr("Script Runtime")) {
                LabeledContent(L10n.tr("Interpreter Path")) {
                    HStack {
                        TextField(L10n.tr("Interpreter Path"), text: $draft.interpreterPath)
                            .labelsHidden()
                            .textFieldStyle(.roundedBorder)
                            .accessibilityLabel(L10n.tr("Interpreter Path"))
                        Button(L10n.tr("Choose Interpreter…")) {
                            if let url = chooseFile(currentPath: draft.interpreterPath) { draft.interpreterPath = url.path }
                        }
                        .fixedSize()
                    }
                }
                LaunchFileRow(
                    title: L10n.tr("Working Directory"), path: draft.workingDirectory,
                    placeholder: L10n.tr("Script’s folder"), button: L10n.tr("Choose Folder…")
                ) {
                    if let url = chooseFile(currentPath: draft.workingDirectory, directory: true) {
                        draft.workingDirectory = url.path
                    }
                }
                if !draft.workingDirectory.isEmpty {
                    Button(L10n.tr("Use Script’s Folder")) { draft.workingDirectory = "" }
                        .frame(maxWidth: .infinity, alignment: .trailing)
                }
            }
            LaunchArgumentFields(
                arguments: $arguments, presets: LaunchPresetCatalog.scriptArguments,
                presetNote: L10n.tr("Your script must support these options. Complete any value marked with an ellipsis.")
            )
            LaunchEnvironmentFields(
                entries: $draft.environment, requiredValues: $requiredEnvironmentValues,
                presets: LaunchPresetCatalog.environmentPresets(for: draft.proxyPresetID, in: store.proxies)
            )
        }
        .sheet(isPresented: $showProxies) { LocalProxyPresetsSheet(store: store) }
        .alert("QuickDock", isPresented: Binding(
            get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } }
        )) {
            Button(L10n.tr("OK"), role: .cancel) {}
        } message: {
            Text(errorMessage ?? "")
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
            draft.arguments = arguments.map(\.value)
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
            Text(L10n.tr("This script has not run in this QuickDock session.")).foregroundStyle(.secondary)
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
