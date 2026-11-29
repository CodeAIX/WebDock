import Combine
import Darwin
import Foundation

enum LocalScriptRunState: Equatable {
    case running
    case openingApp(String)
    case exited(status: Int32, signalled: Bool, output: String)
    case appOpened(String)
    case failed(message: String, output: String)

    var isRunning: Bool {
        switch self {
        case .running, .openingApp: true
        default: false
        }
    }

    var summary: String {
        switch self {
        case .running: L10n.tr("Running script…")
        case .openingApp: L10n.tr("Script completed. Opening App…")
        case .exited(let status, let signalled, _):
            signalled ? L10n.tr("Script ended with signal %d.", status) : L10n.tr("Script exited with code %d.", status)
        case .appOpened: L10n.tr("Script completed and App opened.")
        case .failed(let message, _): message
        }
    }

    var output: String {
        switch self {
        case .running: ""
        case .openingApp(let output), .appOpened(let output), .exited(_, _, let output), .failed(_, let output): output
        }
    }
}

@MainActor
final class LocalScriptLauncher: ObservableObject {
    @Published private(set) var runs: [UUID: LocalScriptRunState] = [:]
    private let appLauncher: LocalAppLauncher

    init(appLauncher: LocalAppLauncher) {
        self.appLauncher = appLauncher
    }

    func forget(_ id: UUID) {
        if runs[id]?.isRunning != true { runs.removeValue(forKey: id) }
    }

    func run(_ shortcut: LocalScriptShortcut, apps: [LocalAppShortcut], presets: [LaunchProxyPreset]) async {
        guard runs[shortcut.id]?.isRunning != true else { return }
        runs[shortcut.id] = .running
        var output = ""
        do {
            let process = try makeProcess(for: shortcut, presets: presets)
            var target: LocalAppShortcut?
            if let id = shortcut.appAfterSuccessID {
                guard let app = apps.first(where: { $0.id == id }) else { throw LocalScriptError.missingApp }
                _ = try appLauncher.request(for: app, presets: presets)
                target = app
            }
            let capture = try ScriptOutput()
            process.standardOutput = capture.pipe
            process.standardError = capture.pipe
            process.standardInput = FileHandle.nullDevice
            let exit: (status: Int32, signalled: Bool)
            do {
                exit = try await withCheckedThrowingContinuation { continuation in
                    process.terminationHandler = {
                        continuation.resume(returning: ($0.terminationStatus, $0.terminationReason == .uncaughtSignal))
                    }
                    do {
                        try process.run()
                    } catch {
                        process.terminationHandler = nil
                        continuation.resume(throwing: error)
                    }
                }
            } catch {
                _ = await capture.finish()
                throw error
            }
            output = await capture.finish()
            if exit.status == 0, !exit.signalled, let target {
                runs[shortcut.id] = .openingApp(output)
                try await appLauncher.launch(target, presets: presets)
                runs[shortcut.id] = .appOpened(output)
            } else {
                runs[shortcut.id] = .exited(status: exit.status, signalled: exit.signalled, output: output)
            }
        } catch {
            runs[shortcut.id] = .failed(message: L10n.errorDescription(error), output: output)
        }
    }

    func makeProcess(for shortcut: LocalScriptShortcut, presets: [LaunchProxyPreset]) throws -> Process {
        try shortcut.validate()
        let scriptURL = shortcut.scriptURL.standardizedFileURL
        var overrides = try LaunchEnvironmentValue.dictionary(shortcut.environment)
        if let id = shortcut.proxyPresetID {
            guard let preset = presets.first(where: { $0.id == id }) else { throw LocalLaunchError.missingProxy }
            try overrides.merge(preset.environmentValues) { _, _ in throw LocalLaunchError.proxyConflict }
        }

        let process = Process()
        process.executableURL = URL(fileURLWithPath: shortcut.interpreterPath)
        process.arguments = [scriptURL.path] + shortcut.arguments
        process.currentDirectoryURL = shortcut.workingDirectory.isEmpty
            ? scriptURL.deletingLastPathComponent()
            : URL(fileURLWithPath: shortcut.workingDirectory, isDirectory: true)
        process.environment = ProcessInfo.processInfo.environment.merging(overrides) { _, override in override }
        return process
    }
}

/// Retains the most recent 32 KiB, and finishes when the interpreter ends even if a child
/// still has the pipe open. File descriptor reads and cancellation share one serial queue.
private final class ScriptOutput: @unchecked Sendable {
    let pipe = Pipe()
    private let queue = DispatchQueue(label: "WebDock.ScriptOutput")
    private let limit = 32 * 1024
    private var source: DispatchSourceRead?
    private var tail = Data()

    init() throws {
        let reader = pipe.fileHandleForReading
        let descriptor = reader.fileDescriptor
        let flags = fcntl(descriptor, F_GETFL)
        guard flags >= 0, fcntl(descriptor, F_SETFL, flags | O_NONBLOCK) != -1 else {
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
        }
        let source = DispatchSource.makeReadSource(fileDescriptor: descriptor, queue: queue)
        self.source = source
        source.setEventHandler { [weak self] in self?.drain() }
        source.setCancelHandler { try? reader.close() }
        source.resume()
    }

    func finish() async -> String {
        await withCheckedContinuation { continuation in
            queue.async {
                self.drain()
                self.closeReader()
                continuation.resume(returning: String(decoding: self.tail, as: UTF8.self))
            }
        }
    }

    private func drain() {
        guard source != nil else { return }
        var bytes = [UInt8](repeating: 0, count: 8 * 1024)
        for _ in 0..<32 {
            let count = read(pipe.fileHandleForReading.fileDescriptor, &bytes, bytes.count)
            if count > 0 {
                tail.append(contentsOf: bytes.prefix(count))
                if tail.count > limit { tail.removeFirst(tail.count - limit) }
            } else if count == 0 {
                closeReader()
                return
            } else if errno != EINTR {
                return
            }
        }
    }

    private func closeReader() {
        source?.cancel()
        source = nil
    }
}
