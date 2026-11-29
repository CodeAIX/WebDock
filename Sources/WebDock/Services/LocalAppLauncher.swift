import AppKit
import CryptoKit
import Foundation

struct LocalAppLaunchRequest: Codable, Equatable {
    let url: URL
    let arguments: [String]
    let environment: [String: String]
    let independentInstance: Bool
    let managedDataDirectory: URL?

    var hasStartupSettings: Bool { !arguments.isEmpty || !environment.isEmpty }
}

@MainActor
protocol LocalRunningApplication: AnyObject {
    var processIdentifier: pid_t { get }
    var launchDate: Date? { get }
    var isTerminated: Bool { get }
    func activate(options: NSApplication.ActivationOptions) -> Bool
}

extension NSRunningApplication: LocalRunningApplication {}

@MainActor
protocol LocalApplicationOpening {
    func runningApps(bundleIdentifier: String) -> [any LocalRunningApplication]
    func open(_ request: LocalAppLaunchRequest) async throws -> any LocalRunningApplication
}

private struct LocalAppWorkspace: LocalApplicationOpening {
    func runningApps(bundleIdentifier: String) -> [any LocalRunningApplication] {
        NSRunningApplication.runningApplications(withBundleIdentifier: bundleIdentifier)
    }

    func open(_ request: LocalAppLaunchRequest) async throws -> any LocalRunningApplication {
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.arguments = request.arguments
        configuration.environment = request.environment
        configuration.createsNewApplicationInstance = request.independentInstance
        configuration.allowsRunningApplicationSubstitution = false
        configuration.promptsUserIfNeeded = false
        return try await NSWorkspace.shared.openApplication(at: request.url, configuration: configuration)
    }
}

@MainActor
final class LocalAppLauncher {
    private struct InstanceReceipt: Codable {
        let processIdentifier: pid_t
        let launchDate: Date
        let fingerprint: Data
    }

    private let workspace: any LocalApplicationOpening
    private let dataRoot: URL
    private var launched: [UUID: (request: LocalAppLaunchRequest, app: any LocalRunningApplication)] = [:]
    private var openingApps: Set<String> = []

    init(rootURL: URL, workspace: (any LocalApplicationOpening)? = nil) {
        self.workspace = workspace ?? LocalAppWorkspace()
        self.dataRoot = rootURL.appendingPathComponent("AppData", isDirectory: true)
    }

    static func bundleIdentifier(at url: URL) throws -> String {
        guard url.pathExtension.caseInsensitiveCompare("app") == .orderedSame,
              let bundle = Bundle(url: url),
              let identifier = bundle.bundleIdentifier, !identifier.isEmpty,
              let executable = bundle.executableURL,
              FileManager.default.isExecutableFile(atPath: executable.path) else {
            throw LocalLaunchError.missingApplication
        }
        return identifier
    }

    func request(for shortcut: LocalAppShortcut, presets: [LaunchProxyPreset]) throws -> LocalAppLaunchRequest {
        guard !shortcut.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw LocalLaunchError.missingName
        }
        let url = shortcut.appURL.resolvingSymlinksInPath()
        guard try Self.bundleIdentifier(at: url) == shortcut.bundleIdentifier else {
            throw LocalLaunchError.missingApplication
        }
        guard shortcut.arguments.allSatisfy({ !$0.contains("\0") }) else {
            throw LocalLaunchError.invalidArgument
        }

        var arguments = shortcut.arguments
        var environment = try LaunchEnvironmentValue.dictionary(shortcut.environment)
        if let id = shortcut.proxyPresetID {
            guard let preset = presets.first(where: { $0.id == id }) else { throw LocalLaunchError.missingProxy }
            switch shortcut.proxyMethod {
            case .environment:
                try environment.merge(preset.environmentValues) { _, _ in throw LocalLaunchError.proxyConflict }
            case .chromium:
                let endpoint = try preset.validatedEndpoint()
                guard !endpoint.lowercased().hasPrefix("socks5h:") else {
                    throw LocalLaunchError.unsupportedChromiumProxy
                }
                guard !arguments.contains(where: { Self.chromiumProxyFlags.contains(Self.flagName($0)) }) else {
                    throw LocalLaunchError.proxyConflict
                }
                arguments.insert("--proxy-server=\(endpoint)", at: 0)
                if !preset.bypass.isEmpty { arguments.insert("--proxy-bypass-list=\(preset.bypass)", at: 1) }
            }
        }

        var dataDirectory: URL?
        if shortcut.independentInstance, Self.chromiumBrowsers.contains(shortcut.bundleIdentifier) {
            guard !arguments.contains(where: { Self.flagName($0) == "user-data-dir" }) else {
                throw LocalLaunchError.managedDataDirectory
            }
            let directory = dataRoot.appendingPathComponent(shortcut.id.uuidString, isDirectory: true)
                .appendingPathComponent(shortcut.bundleIdentifier, isDirectory: true)
            dataDirectory = directory
            arguments.insert("--user-data-dir=\(directory.path)", at: 0)
        }
        return LocalAppLaunchRequest(url: url, arguments: arguments, environment: environment,
                                     independentInstance: shortcut.independentInstance, managedDataDirectory: dataDirectory)
    }

    func launch(_ shortcut: LocalAppShortcut, presets: [LaunchProxyPreset]) async throws {
        let request = try request(for: shortcut, presets: presets)
        guard openingApps.insert(shortcut.bundleIdentifier).inserted else {
            throw LocalLaunchError.openingInProgress
        }
        defer { openingApps.remove(shortcut.bundleIdentifier) }

        launched = launched.filter { !$0.value.app.isTerminated }
        let previous = launched[shortcut.id]
        if let previous, previous.request == request {
            guard previous.app.activate(options: []) else { throw LocalLaunchError.openFailed }
            return
        }
        // An independent Chromium shortcut owns one data directory. Starting it again while
        // the old settings are active would just hand off to the original browser process.
        if let directory = request.managedDataDirectory,
           previous?.request.managedDataDirectory == directory { throw LocalLaunchError.alreadyRunning }

        let needsFreshProcess = request.hasStartupSettings || request.independentInstance
        if needsFreshProcess, !request.independentInstance,
           workspace.runningApps(bundleIdentifier: shortcut.bundleIdentifier).contains(where: { !$0.isTerminated }) {
            throw LocalLaunchError.alreadyRunning
        }

        var receiptURL: URL?
        var fingerprint: Data?
        if let directory = request.managedDataDirectory {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let file = directory.deletingLastPathComponent()
                .appendingPathComponent(directory.lastPathComponent + ".json")
            let encoder = JSONEncoder()
            encoder.outputFormatting = .sortedKeys
            let digest = Data(SHA256.hash(data: try encoder.encode(request)))
            if let data = try? Data(contentsOf: file),
               let receipt = try? JSONDecoder().decode(InstanceReceipt.self, from: data),
               let existing = workspace.runningApps(bundleIdentifier: shortcut.bundleIdentifier).first(where: {
                   !$0.isTerminated && $0.processIdentifier == receipt.processIdentifier && $0.launchDate == receipt.launchDate
               }) {
                guard receipt.fingerprint == digest else { throw LocalLaunchError.alreadyRunning }
                guard existing.activate(options: []) else { throw LocalLaunchError.openFailed }
                launched[shortcut.id] = (request, existing)
                return
            }
            receiptURL = file
            fingerprint = digest
        }

        let start = Date()
        let app = try await workspace.open(request)
        if needsFreshProcess {
            guard !app.isTerminated else { throw LocalLaunchError.openFailed }
            guard let launchDate = app.launchDate, launchDate >= start else { throw LocalLaunchError.alreadyRunning }
            launched[shortcut.id] = (request, app)
            if let receiptURL, let fingerprint {
                let receipt = InstanceReceipt(processIdentifier: app.processIdentifier, launchDate: launchDate,
                                               fingerprint: fingerprint)
                if let data = try? JSONEncoder().encode(receipt) {
                    // A cache write failure does not undo a successful application launch.
                    try? data.write(to: receiptURL, options: .atomic)
                }
            }
        }
    }

    private static let chromiumBrowsers: Set<String> = [
        "com.google.Chrome", "com.google.Chrome.beta", "com.google.Chrome.dev", "com.google.Chrome.canary",
        "org.chromium.Chromium", "com.microsoft.edgemac", "com.brave.Browser", "com.vivaldi.Vivaldi"
    ]
    private static let chromiumProxyFlags: Set<String> = [
        "proxy-server", "proxy-bypass-list", "proxy-pac-url", "no-proxy-server", "proxy-auto-detect"
    ]

    private static func flagName(_ argument: String) -> String {
        argument.prefix { $0 != "=" }.drop(while: { $0 == "-" }).lowercased()
    }
}

extension LaunchProxyPreset {
    var environmentValues: [String: String] {
        get throws {
            let endpoint = try validatedEndpoint()
            return [
                "http_proxy": endpoint, "HTTP_PROXY": endpoint, "https_proxy": endpoint, "HTTPS_PROXY": endpoint,
                "all_proxy": endpoint, "ALL_PROXY": endpoint, "no_proxy": bypass, "NO_PROXY": bypass
            ]
        }
    }
}
