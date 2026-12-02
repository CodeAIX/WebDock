import Foundation

struct LocalAppShortcut: Identifiable, Codable, Equatable {
    var id = UUID()
    var name = ""
    var appPath = ""
    var bundleIdentifier = ""
    var arguments: [String] = []
    var environment: [LaunchEnvironmentValue] = []
    var proxyPresetID: UUID?
    var proxyMethod = LaunchProxyMethod.environment
    var independentInstance = false

    var appURL: URL { URL(fileURLWithPath: appPath, isDirectory: true) }
    var appName: String { appURL.deletingPathExtension().lastPathComponent }
}

struct LaunchEnvironmentValue: Identifiable, Codable, Equatable {
    var id = UUID()
    var name = ""
    var value = ""

    static func dictionary(_ entries: [Self]) throws -> [String: String] {
        var result: [String: String] = [:]
        for entry in entries {
            guard !entry.name.isEmpty, !entry.name.contains("="), !entry.name.contains("\0"),
                  !entry.value.contains("\0"), result[entry.name] == nil else {
                throw LocalLaunchError.invalidEnvironment
            }
            result[entry.name] = entry.value
        }
        return result
    }
}

enum LaunchProxyMethod: String, Codable, CaseIterable, Identifiable {
    case environment, chromium
    var id: Self { self }

    var label: String {
        switch self {
        case .environment: L10n.tr("Environment Variables")
        case .chromium: L10n.tr("Chromium Arguments")
        }
    }
}

struct LaunchProxyPreset: Identifiable, Codable, Equatable {
    var id = UUID()
    var name = ""
    var endpoint = ""
    var bypass = ""

    func validatedEndpoint() throws -> String {
        guard let url = URLComponents(string: endpoint),
              let scheme = url.scheme?.lowercased(), ["http", "https", "socks5", "socks5h"].contains(scheme),
              let host = url.host, !host.isEmpty,
              let port = url.port, (1...65535).contains(port),
              url.user == nil, url.password == nil, url.path.isEmpty,
              url.query == nil, url.fragment == nil,
              !endpoint.contains(where: { $0.isWhitespace || $0.isNewline }),
              !bypass.contains(where: { $0.isNewline || $0 == "\0" }) else {
            throw LocalLaunchError.invalidProxy
        }
        return endpoint
    }
}

enum LocalLaunchError: LocalizedError, Equatable {
    case missingName, missingApplication, invalidArgument, invalidEnvironment
    case invalidProxy, missingProxy, proxyConflict, unsupportedChromiumProxy
    case managedDataDirectory, alreadyRunning, openingInProgress, openFailed, storeUnavailable

    var errorDescription: String? {
        switch self {
        case .missingName: L10n.tr("Enter a name.")
        case .missingApplication: L10n.tr("Select the application again. It may have moved or been replaced.")
        case .invalidArgument: L10n.tr("Launch arguments cannot contain a NUL character.")
        case .invalidEnvironment: L10n.tr("Use a unique, nonempty name for each environment variable. Names cannot contain an equals sign.")
        case .invalidProxy: L10n.tr("Enter an HTTP, HTTPS, SOCKS5 or SOCKS5H proxy URL with a port and without credentials.")
        case .missingProxy: L10n.tr("This proxy preset is missing. Select another preset or choose None.")
        case .proxyConflict: L10n.tr("Remove custom proxy settings that conflict with this preset.")
        case .unsupportedChromiumProxy: L10n.tr("Chromium proxy presets use HTTP, HTTPS or SOCKS5 URLs.")
        case .managedDataDirectory: L10n.tr("QuickDock manages the user data directory for this independent browser instance. Remove the custom --user-data-dir argument.")
        case .alreadyRunning: L10n.tr("This app is already running. Quit it, then open this shortcut to apply its launch settings.")
        case .openingInProgress: L10n.tr("This App is already opening.")
        case .openFailed: L10n.tr("macOS could not launch the application.")
        case .storeUnavailable: L10n.tr("The local launch library could not be read. Check LocalLaunches.json before editing.")
        }
    }
}

struct LocalScriptShortcut: Identifiable, Codable, Equatable {
    var id = UUID()
    var name = ""
    var scriptPath = ""
    var interpreterPath = "/bin/zsh"
    var workingDirectory = ""
    var arguments: [String] = []
    var environment: [LaunchEnvironmentValue] = []
    var proxyPresetID: UUID?
    var appAfterSuccessID: UUID?

    var scriptURL: URL { URL(fileURLWithPath: scriptPath) }
    var fileName: String { scriptURL.lastPathComponent }

    func validate() throws {
        guard !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw LocalLaunchError.missingName
        }
        guard scriptPath.hasPrefix("/"),
              (try? scriptURL.resolvingSymlinksInPath().resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true,
              FileManager.default.isReadableFile(atPath: scriptPath) else {
            throw LocalScriptError.missingScript
        }
        guard interpreterPath.hasPrefix("/"),
              FileManager.default.isExecutableFile(atPath: interpreterPath),
              (try? URL(fileURLWithPath: interpreterPath).resolvingSymlinksInPath()
                .resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true else {
            throw LocalScriptError.missingInterpreter
        }
        if !workingDirectory.isEmpty {
            var directory: ObjCBool = false
            guard workingDirectory.hasPrefix("/"),
                  FileManager.default.fileExists(atPath: workingDirectory, isDirectory: &directory),
                  directory.boolValue else { throw LocalScriptError.missingWorkingDirectory }
        }
        guard arguments.allSatisfy({ !$0.contains("\0") }) else { throw LocalLaunchError.invalidArgument }
        _ = try LaunchEnvironmentValue.dictionary(environment)
    }
}

enum LocalScriptError: LocalizedError {
    case missingScript, missingInterpreter, missingWorkingDirectory, missingApp

    var errorDescription: String? {
        switch self {
        case .missingScript: L10n.tr("Select a readable local script file.")
        case .missingInterpreter: L10n.tr("Select an executable interpreter on this Mac.")
        case .missingWorkingDirectory: L10n.tr("Select an existing working directory.")
        case .missingApp: L10n.tr("The App shortcut selected for this script is missing. Edit this script to choose another.")
        }
    }
}
