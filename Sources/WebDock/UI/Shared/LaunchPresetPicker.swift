import SwiftUI

struct LaunchPreset: Identifiable {
    enum Value {
        case arguments([String], needsValue: Bool)
        case environment(String, String?)
    }

    let title: String
    let summary: String
    let value: Value
    var id: String { title }

    static func args(_ values: [String], _ summary: String, needsValue: Bool = false) -> Self {
        let title = values.joined(separator: " ") + (needsValue ? "…" : "")
        return Self(title: title, summary: summary, value: .arguments(values, needsValue: needsValue))
    }

    static func env(_ name: String, _ value: String?, _ summary: String) -> Self {
        Self(title: name + "=" + (value ?? "…"), summary: summary, value: .environment(name, value))
    }

    var argumentDrafts: [LaunchArgumentDraft] {
        guard case .arguments(let values, let needsValue) = value else { return [] }
        return values.enumerated().map { index, value in
            LaunchArgumentDraft(value: value, requiredValuePrefix: needsValue && index == values.count - 1 ? value : nil)
        }
    }

    func applyEnvironment(to entries: inout [LaunchEnvironmentValue], required: inout Set<UUID>) {
        guard case .environment(let name, let value) = value else { return }
        if let index = entries.firstIndex(where: { $0.name == name }) {
            guard let value else { return }
            entries[index].value = value
            required.remove(entries[index].id)
        } else {
            let entry = LaunchEnvironmentValue(name: name, value: value ?? "")
            entries.append(entry)
            if value == nil { required.insert(entry.id) }
        }
    }

    func matches(_ query: String, group: String) -> Bool {
        query.isEmpty || title.localizedCaseInsensitiveContains(query)
            || L10n.tr(summary).localizedCaseInsensitiveContains(query)
            || L10n.tr(group).localizedCaseInsensitiveContains(query)
    }
}

struct LaunchPresetGroup: Identifiable {
    let title: String
    let presets: [LaunchPreset]
    var id: String { title }
}

struct LaunchPresetPicker: View {
    let groups: [LaunchPresetGroup]
    let note: String
    let insert: (LaunchPreset) -> Void
    @State private var isPresented = false

    var body: some View {
        Button {
            isPresented = true
        } label: {
            Text(L10n.tr("Common Presets…"))
        }
        .popover(isPresented: $isPresented) {
            LaunchPresetList(groups: groups, note: note) { preset in
                insert(preset)
                isPresented = false
            }
        }
    }
}

private struct LaunchPresetList: View {
    let groups: [LaunchPresetGroup]
    let note: String
    let select: (LaunchPreset) -> Void
    @ObservedObject private var language = AppLanguage.shared
    @State private var search = ""

    var body: some View {
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
        let matches = groups.compactMap { group -> LaunchPresetGroup? in
            let presets = group.presets.filter { $0.matches(query, group: group.title) }
            return presets.isEmpty ? nil : LaunchPresetGroup(title: group.title, presets: presets)
        }
        VStack(alignment: .leading, spacing: 0) {
            TextField(L10n.tr("Search presets"), text: $search)
                .textFieldStyle(.roundedBorder)
                .padding(12)
            if matches.isEmpty {
                Text(L10n.tr("No matching presets."))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 4) {
                        ForEach(matches) { group in
                            Text(L10n.tr(group.title))
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.secondary)
                                .padding(.top, 8)
                                .padding(.horizontal, 9)
                            ForEach(group.presets) { preset in
                                Button { select(preset) } label: {
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(preset.title).font(.system(.body, design: .monospaced))
                                        Text(L10n.tr(preset.summary)).font(.caption).foregroundStyle(.secondary)
                                    }
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .padding(.horizontal, 9)
                                    .padding(.vertical, 5)
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                .accessibilityElement(children: .combine)
                            }
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.bottom, 10)
                }
            }
            Divider()
            Text(note)
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(12)
        }
        .frame(width: 465, height: 375)
    }
}
