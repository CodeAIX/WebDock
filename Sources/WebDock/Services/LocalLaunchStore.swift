import Combine
import Foundation

@MainActor
final class LocalLaunchStore: ObservableObject {
    private struct Library: Codable {
        var apps: [LocalAppShortcut] = []
        var proxies: [LaunchProxyPreset] = []
        var scripts: [LocalScriptShortcut]?
    }

    let fileURL: URL
    @Published private var library = Library()
    private(set) var loadError: Error?

    var apps: [LocalAppShortcut] { library.apps }
    var proxies: [LaunchProxyPreset] { library.proxies }
    var scripts: [LocalScriptShortcut] { library.scripts ?? [] }

    init(rootURL: URL) {
        fileURL = rootURL.appendingPathComponent("LocalLaunches.json")
        do {
            library = try JSONDecoder().decode(Library.self, from: Data(contentsOf: fileURL))
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            // An empty local library is valid on a fresh installation.
        } catch {
            loadError = error
        }
    }

    func save(_ shortcut: LocalAppShortcut) throws {
        try update { library in
            if let index = library.apps.firstIndex(where: { $0.id == shortcut.id }) {
                library.apps[index] = shortcut
            } else {
                library.apps.append(shortcut)
            }
        }
    }

    func delete(_ shortcut: LocalAppShortcut) throws {
        try update { $0.apps.removeAll { $0.id == shortcut.id } }
    }

    func save(_ preset: LaunchProxyPreset) throws {
        var preset = preset
        preset.name = preset.name.trimmingCharacters(in: .whitespacesAndNewlines)
        preset.endpoint = preset.endpoint.trimmingCharacters(in: .whitespacesAndNewlines)
        preset.bypass = preset.bypass.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !preset.name.isEmpty else { throw LocalLaunchError.missingName }
        _ = try preset.validatedEndpoint()
        try update { library in
            if let index = library.proxies.firstIndex(where: { $0.id == preset.id }) {
                library.proxies[index] = preset
            } else {
                library.proxies.append(preset)
            }
        }
    }

    func delete(_ preset: LaunchProxyPreset) throws {
        try update { library in
            // Keep references so deleting a preset cannot silently start an app without its proxy.
            library.proxies.removeAll { $0.id == preset.id }
        }
    }

    func save(_ shortcut: LocalScriptShortcut) throws {
        try update { library in
            var scripts = library.scripts ?? []
            if let index = scripts.firstIndex(where: { $0.id == shortcut.id }) {
                scripts[index] = shortcut
            } else {
                scripts.append(shortcut)
            }
            library.scripts = scripts
        }
    }

    func delete(_ shortcut: LocalScriptShortcut) throws {
        try update { $0.scripts?.removeAll { $0.id == shortcut.id } }
    }

    private func update(_ change: (inout Library) -> Void) throws {
        guard loadError == nil else { throw LocalLaunchError.storeUnavailable }
        var updated = library
        change(&updated)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(updated).write(to: fileURL, options: .atomic)
        library = updated
    }
}
