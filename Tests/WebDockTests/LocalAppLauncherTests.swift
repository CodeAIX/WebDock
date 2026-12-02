import AppKit
import XCTest
@testable import WebDock

@MainActor
final class LocalAppLauncherTests: XCTestCase {
    func testLocalLibraryReloadAndPortableBoundaries() throws {
        let root = try makeRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let environment = try AppEnvironment(rootURL: root, isValidation: true)
        let store = environment.localLaunchStore
        let proxy = LaunchProxyPreset(name: "Local", endpoint: "http://127.0.0.1:7890", bypass: "localhost")
        let app = LocalAppShortcut(name: "Local only", appPath: "/Private/App.app", bundleIdentifier: "io.webdock.test",
                                   arguments: ["project with spaces"], proxyPresetID: proxy.id)
        try store.save(proxy)
        try store.save(app)
        let reopened = LocalLaunchStore(rootURL: root)
        XCTAssertEqual(reopened.apps, [app])
        XCTAssertEqual(reopened.proxies, [proxy])
        XCTAssertTrue(try environment.dataStore.snapshotWithAssets().shortcuts.isEmpty)
        let url = root.appendingPathComponent("portable.webdockbackup")
        try environment.backupService.exportPortable(to: url)
        let portable = try String(contentsOf: url, encoding: .utf8)
        XCTAssertFalse(portable.contains(app.appPath))
        XCTAssertFalse(portable.contains(proxy.endpoint))
        try store.delete(proxy)
        XCTAssertEqual(store.apps.first?.proxyPresetID, proxy.id)
    }

    func testDamagedLocalLibraryDoesNotGetReplacedOrBlockWebsiteLibrary() throws {
        let root = try makeRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let file = root.appendingPathComponent("LocalLaunches.json")
        let damaged = Data("damaged".utf8)
        try damaged.write(to: file)
        let environment = try AppEnvironment(rootURL: root, isValidation: true)
        XCTAssertNotNil(environment.localLaunchStore.loadError)
        XCTAssertThrowsError(try environment.localLaunchStore.save(LocalAppShortcut()))
        XCTAssertEqual(try Data(contentsOf: file), damaged)
        _ = try environment.shortcutCreationService.create(name: "Website", url: "https://example.com",
                                                           browserFamily: nil, targetAccountEmail: nil)
        XCTAssertEqual(environment.dataStore.activeShortcuts.count, 1)
    }

    func testProxyEnvironmentAndArgumentsAreExact() throws {
        let root = try makeRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let launcher = LocalAppLauncher(rootURL: root, workspace: RecordingAppWorkspace())
        let proxy = LaunchProxyPreset(name: "Local", endpoint: "http://127.0.0.1:7890", bypass: "localhost,127.0.0.1")
        var shortcut = try makeApp(in: root, bundleID: "com.google.Chrome")
        shortcut.arguments = ["project with spaces", ""]
        shortcut.environment = [LaunchEnvironmentValue(name: "WEBDOCK_TEST", value: "three words")]
        shortcut.proxyPresetID = proxy.id
        let environment = try launcher.request(for: shortcut, presets: [proxy])
        XCTAssertEqual(environment.arguments, shortcut.arguments)
        XCTAssertEqual(environment.environment["http_proxy"], proxy.endpoint)
        XCTAssertEqual(environment.environment["NO_PROXY"], proxy.bypass)
        XCTAssertEqual(environment.environment["WEBDOCK_TEST"], "three words")
        XCTAssertThrowsError(try launcher.request(for: shortcut, presets: [])) {
            XCTAssertEqual($0 as? LocalLaunchError, .missingProxy)
        }
        shortcut.environment.append(LaunchEnvironmentValue(name: "http_proxy", value: "conflict"))
        XCTAssertThrowsError(try launcher.request(for: shortcut, presets: [proxy])) {
            XCTAssertEqual($0 as? LocalLaunchError, .proxyConflict)
        }

        shortcut.environment.removeLast()
        shortcut.proxyMethod = .chromium
        shortcut.independentInstance = true
        shortcut.arguments.insert("--", at: 0)
        let chromium = try launcher.request(for: shortcut, presets: [proxy])
        let directory = try XCTUnwrap(chromium.managedDataDirectory)
        XCTAssertEqual(chromium.arguments, [
            "--user-data-dir=\(directory.path)", "--proxy-server=\(proxy.endpoint)",
            "--proxy-bypass-list=\(proxy.bypass)", "--", "project with spaces", ""
        ])
        XCTAssertFalse(FileManager.default.fileExists(atPath: directory.path))
        shortcut.arguments.insert("--user-data-dir=/existing", at: 0)
        XCTAssertThrowsError(try launcher.request(for: shortcut, presets: [proxy])) {
            XCTAssertEqual($0 as? LocalLaunchError, .managedDataDirectory)
        }
    }

    func testOrdinaryAppCanReuseAndConfiguredLaunchAsksForExit() async throws {
        let root = try makeRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let workspace = RecordingAppWorkspace()
        let launcher = LocalAppLauncher(rootURL: root, workspace: workspace)
        var shortcut = try makeApp(in: root)
        let existing = RecordingRunningApp(launchDate: .distantPast)
        workspace.running = [existing]
        workspace.returnedApp = existing
        try await launcher.launch(shortcut, presets: [])
        XCTAssertEqual(workspace.requests.count, 1)

        shortcut.arguments = ["--setting"]
        do {
            try await launcher.launch(shortcut, presets: [])
            XCTFail("Expected a fresh process requirement")
        } catch LocalLaunchError.alreadyRunning {}
        XCTAssertEqual(workspace.requests.count, 1)
    }

    func testReusesOnlyAnUnchangedLaunchAndRejectsAWorkspaceHandoff() async throws {
        let root = try makeRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let workspace = RecordingAppWorkspace()
        let launcher = LocalAppLauncher(rootURL: root, workspace: workspace)
        var shortcut = try makeApp(in: root)
        shortcut.arguments = ["--setting"]
        try await launcher.launch(shortcut, presets: [])
        let app = try XCTUnwrap(workspace.running.first)
        try await launcher.launch(shortcut, presets: [])
        XCTAssertEqual(app.activations, 1)
        XCTAssertEqual(workspace.requests.count, 1)

        shortcut.arguments = ["--different"]
        do {
            try await launcher.launch(shortcut, presets: [])
            XCTFail("Expected existing app warning")
        } catch LocalLaunchError.alreadyRunning {}

        app.isTerminated = true
        workspace.running = []
        workspace.returnedApp = RecordingRunningApp(launchDate: .distantPast)
        do {
            try await launcher.launch(shortcut, presets: [])
            XCTFail("Expected workspace handoff warning")
        } catch LocalLaunchError.alreadyRunning {}

        workspace.returnedApp = nil
        try await launcher.launch(shortcut, presets: [])
        XCTAssertEqual(workspace.requests.map(\.arguments), [["--setting"], ["--different"], ["--different"]])
    }

    func testIndependentBrowserReopensOwnedProcessAcrossLauncherSessions() async throws {
        let root = try makeRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let workspace = RecordingAppWorkspace()
        let firstLauncher = LocalAppLauncher(rootURL: root, workspace: workspace)
        var shortcut = try makeApp(in: root, bundleID: "com.google.Chrome")
        shortcut.independentInstance = true
        shortcut.arguments = ["--profile-setting"]
        try await firstLauncher.launch(shortcut, presets: [])
        let app = try XCTUnwrap(workspace.running.first)

        let secondLauncher = LocalAppLauncher(rootURL: root, workspace: workspace)
        try await secondLauncher.launch(shortcut, presets: [])
        XCTAssertEqual(app.activations, 1)
        XCTAssertEqual(workspace.requests.count, 1)

        shortcut.arguments = ["--new-profile-setting"]
        do {
            try await secondLauncher.launch(shortcut, presets: [])
            XCTFail("Expected existing instance warning")
        } catch LocalLaunchError.alreadyRunning {}
        XCTAssertEqual(workspace.requests.count, 1)

        app.isTerminated = true
        try await secondLauncher.launch(shortcut, presets: [])
        XCTAssertEqual(workspace.requests.count, 2)
    }

    func testScriptReceivesArgumentsWorkingDirectoryAndEnvironmentAndCapturesBothStreams() async throws {
        let root = try makeRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let launcher = LocalScriptLauncher(appLauncher: LocalAppLauncher(rootURL: root, workspace: RecordingAppWorkspace()))
        let directory = root.appendingPathComponent("A work directory", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try "working-directory-marker".write(to: directory.appendingPathComponent("cwd-marker"),
                                               atomically: true, encoding: .utf8)
        let scriptURL = root.appendingPathComponent("a script.zsh")
        try """
        printf '%s\\n' "$1" "$2" "$WEBDOCK_TEST" "$http_proxy"
        /bin/cat ./cwd-marker
        echo
        echo stderr-marker >&2
        exit 17
        """.write(to: scriptURL, atomically: true, encoding: .utf8)
        let proxy = LaunchProxyPreset(name: "Proxy", endpoint: "http://127.0.0.1:7890")
        let shortcut = LocalScriptShortcut(name: "Script", scriptPath: scriptURL.path, workingDirectory: directory.path,
                                           arguments: ["one value with spaces", "$HOME; *"],
                                           environment: [LaunchEnvironmentValue(name: "WEBDOCK_TEST", value: "some value")],
                                           proxyPresetID: proxy.id)
        await launcher.run(shortcut, apps: [], presets: [proxy])
        let expected = [
            "one value with spaces", "$HOME; *", "some value", proxy.endpoint,
            "working-directory-marker", "stderr-marker", ""
        ].joined(separator: "\n")
        XCTAssertEqual(launcher.runs[shortcut.id], .exited(status: 17, signalled: false, output: expected))
    }

    func testScriptOnlyOpensConfiguredAppAfterSuccessfulExit() async throws {
        let root = try makeRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let workspace = RecordingAppWorkspace()
        let launcher = LocalScriptLauncher(appLauncher: LocalAppLauncher(rootURL: root, workspace: workspace))
        let scriptURL = root.appendingPathComponent("prepare.zsh")
        var app = try makeApp(in: root)
        app.environment = [LaunchEnvironmentValue(name: "WEBDOCK_TEST", value: "app value")]
        app.arguments = ["app-only-argument"]
        var shortcut = LocalScriptShortcut(name: "Prepare", scriptPath: scriptURL.path, arguments: ["12"],
                                           environment: [LaunchEnvironmentValue(name: "WEBDOCK_TEST", value: "script value")],
                                           appAfterSuccessID: app.id)
        try "echo \"$WEBDOCK_TEST\"; exit \"$1\"".write(to: scriptURL, atomically: true, encoding: .utf8)

        await launcher.run(shortcut, apps: [app], presets: [])
        XCTAssertEqual(launcher.runs[shortcut.id], .exited(status: 12, signalled: false, output: "script value\n"))
        XCTAssertTrue(workspace.requests.isEmpty)

        shortcut.arguments = ["0"]
        await launcher.run(shortcut, apps: [app], presets: [])
        XCTAssertEqual(launcher.runs[shortcut.id], .appOpened("script value\n"))
        XCTAssertEqual(workspace.requests.map(\.arguments), [app.arguments])
        XCTAssertEqual(workspace.requests.first?.environment["WEBDOCK_TEST"], "app value")
    }

    func testScriptKeepsOnlyRecentOutputAndDoesNotWaitForDetachedWriters() async throws {
        let root = try makeRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let scriptURL = root.appendingPathComponent("output.zsh")
        try """
        printf 'first marker\\n'
        /bin/dd if=/dev/zero bs=65536 count=4 2>/dev/null | /usr/bin/tr '\\0' x
        printf 'final marker\\n'
        /bin/sleep 4 &
        """.write(to: scriptURL, atomically: true, encoding: .utf8)
        let launcher = LocalScriptLauncher(appLauncher: LocalAppLauncher(rootURL: root, workspace: RecordingAppWorkspace()))
        let shortcut = LocalScriptShortcut(name: "Output", scriptPath: scriptURL.path)
        let start = Date()
        await launcher.run(shortcut, apps: [], presets: [])
        XCTAssertLessThan(Date().timeIntervalSince(start), 3.5)
        guard case .exited(let status, false, let output) = launcher.runs[shortcut.id] else {
            return XCTFail("Expected a normal exit")
        }
        XCTAssertEqual(status, 0)
        XCTAssertEqual(output.utf8.count, 32 * 1024)
        XCTAssertTrue(output.hasSuffix("final marker\n"))
        XCTAssertFalse(output.contains("first marker"))
    }

    func testScriptPathStaysLocalAndMissingDependencyStopsBeforeExecution() async throws {
        let root = try makeRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let environment = try AppEnvironment(rootURL: root, isValidation: true)
        let scriptURL = root.appendingPathComponent("launch script.zsh")
        let witness = root.appendingPathComponent("witness")
        try "echo ran > \"$1\"".write(to: scriptURL, atomically: true, encoding: .utf8)
        let shortcut = LocalScriptShortcut(name: "Script", scriptPath: scriptURL.path, arguments: [witness.path],
                                           appAfterSuccessID: UUID())
        let store = environment.localLaunchStore
        try store.save(shortcut)
        XCTAssertEqual(LocalLaunchStore(rootURL: root).scripts, [shortcut])
        let url = root.appendingPathComponent("portable.webdockbackup")
        try environment.backupService.exportPortable(to: url)
        XCTAssertFalse(try String(contentsOf: url, encoding: .utf8).contains(scriptURL.lastPathComponent))
        let launcher = environment.localScriptLauncher
        await launcher.run(shortcut, apps: [], presets: [])
        guard case .failed = launcher.runs[shortcut.id] else { return XCTFail("Expected missing App error") }
        XCTAssertFalse(FileManager.default.fileExists(atPath: witness.path))
    }

    private func makeRoot() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private func makeApp(in root: URL, bundleID: String = "io.webdock.test") throws -> LocalAppShortcut {
        let url = root.appendingPathComponent("Example.app", isDirectory: true)
        let executables = url.appendingPathComponent("Contents/MacOS", isDirectory: true)
        try FileManager.default.createDirectory(at: executables, withIntermediateDirectories: true)
        let plist: [String: String] = ["CFBundleIdentifier": bundleID, "CFBundleExecutable": "Example",
                                       "CFBundlePackageType": "APPL"]
        try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
            .write(to: url.appendingPathComponent("Contents/Info.plist"))
        try FileManager.default.createSymbolicLink(at: executables.appendingPathComponent("Example"),
                                                   withDestinationURL: URL(fileURLWithPath: "/usr/bin/true"))
        return LocalAppShortcut(name: "Example", appPath: url.path, bundleIdentifier: bundleID)
    }
}

@MainActor
private final class RecordingRunningApp: LocalRunningApplication {
    let processIdentifier: pid_t = 42
    let launchDate: Date?
    var isTerminated = false
    private(set) var activations = 0

    init(launchDate: Date = Date()) { self.launchDate = launchDate }

    func activate(options: NSApplication.ActivationOptions) -> Bool {
        activations += 1
        return true
    }
}

@MainActor
private final class RecordingAppWorkspace: LocalApplicationOpening {
    var running: [RecordingRunningApp] = []
    var returnedApp: RecordingRunningApp?
    private(set) var requests: [LocalAppLaunchRequest] = []

    func runningApps(bundleIdentifier: String) -> [any LocalRunningApplication] { running }

    func open(_ request: LocalAppLaunchRequest) async throws -> any LocalRunningApplication {
        requests.append(request)
        if let returnedApp { return returnedApp }
        let app = RecordingRunningApp()
        running.append(app)
        return app
    }
}
