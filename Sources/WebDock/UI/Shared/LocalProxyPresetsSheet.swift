import SwiftUI

struct LocalProxyPresetsSheet: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var language = AppLanguage.shared
    @ObservedObject var store: LocalLaunchStore
    @State private var draft = LaunchProxyPreset()
    @State private var savedDraft = LaunchProxyPreset()
    @State private var pendingDelete: LaunchProxyPreset?
    @State private var errorMessage: String?

    private var hasChanges: Bool { draft != savedDraft }
    private var isEditing: Bool { store.proxies.contains { $0.id == draft.id } }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(L10n.tr("Proxy Presets")).font(.title2.weight(.semibold))
            Form {
                Section {
                    Picker(L10n.tr("Proxy Preset"), selection: Binding(
                        get: { isEditing ? draft.id : nil },
                        set: { id in select(store.proxies.first { $0.id == id } ?? LaunchProxyPreset()) }
                    )) {
                        Text(L10n.tr("New Preset")).tag(nil as UUID?)
                        ForEach(store.proxies) { preset in Text(preset.name).tag(Optional(preset.id)) }
                    }
                    .disabled(hasChanges)
                    TextField(L10n.tr("Name"), text: $draft.name)
                    TextField(L10n.tr("Proxy URL"), text: $draft.endpoint, prompt: Text("http://127.0.0.1:7890"))
                    TextField(L10n.tr("Bypass Hosts"), text: $draft.bypass, prompt: Text("localhost,127.0.0.1"))
                    Text(L10n.tr("Separate bypass hosts with commas. Changes apply on the next fresh launch."))
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            .formStyle(.grouped)
            HStack {
                if isEditing {
                    Button(L10n.tr("Delete…"), role: .destructive) { pendingDelete = savedDraft }
                }
                Spacer()
                if hasChanges {
                    Button(L10n.tr("Discard Changes")) { select(savedDraft) }
                }
                Button(L10n.tr("Done")) { dismiss() }.disabled(hasChanges)
                Button(L10n.tr("Save"), action: save).disabled(!hasChanges)
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 550, height: 375)
        .onAppear { select(store.proxies.first ?? LaunchProxyPreset()) }
        .interactiveDismissDisabled(hasChanges)
        .confirmationDialog(
            L10n.tr("Delete this proxy preset?"),
            isPresented: Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } }),
            titleVisibility: .visible
        ) {
            Button(L10n.tr("Delete"), role: .destructive) {
                if let pendingDelete {
                    do {
                        try store.delete(pendingDelete)
                        select(store.proxies.first ?? LaunchProxyPreset())
                    } catch { errorMessage = L10n.errorDescription(error) }
                }
                pendingDelete = nil
            }
        } message: {
            Text(L10n.tr("Shortcuts using this preset will ask you to choose another preset before launching."))
        }
        .alert("QuickDock", isPresented: Binding(
            get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } }
        )) {
            Button(L10n.tr("OK"), role: .cancel) {}
        } message: {
            Text(errorMessage ?? "")
        }
    }

    private func select(_ preset: LaunchProxyPreset) {
        draft = preset
        savedDraft = preset
    }

    private func save() {
        do {
            try store.save(draft)
            if let saved = store.proxies.first(where: { $0.id == draft.id }) { select(saved) }
        } catch {
            errorMessage = L10n.errorDescription(error)
        }
    }
}
