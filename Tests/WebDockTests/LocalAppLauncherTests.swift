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
