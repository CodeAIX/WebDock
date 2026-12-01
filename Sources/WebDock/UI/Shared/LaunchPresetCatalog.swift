import Foundation

enum LaunchPresetCatalog {
    @MainActor
    static func applicationArguments(for app: LocalAppShortcut) -> [LaunchPresetGroup] {
        let preferred: String?
        let bundleID = app.bundleIdentifier.lowercased()
        let isChromium = LocalAppLauncher.chromiumBrowsers.contains(app.bundleIdentifier)
        if isChromium {
            preferred = "Chromium Browsers"
        } else if bundleID.hasPrefix("org.mozilla.firefox") {
            preferred = "Firefox"
        } else if bundleID.hasPrefix("com.microsoft.vscode") {
            preferred = "Visual Studio Code"
        } else {
            preferred = nil
        }

        var excluded: Set<String> = []
        if isChromium && app.independentInstance { excluded.insert("user-data-dir") }
        if app.proxyPresetID != nil, app.proxyMethod == .chromium {
            excluded.formUnion(LocalAppLauncher.chromiumProxyFlags)
        }
        let groups = filter(appArguments) { preset in
            guard case .arguments(let values, _) = preset.value, let first = values.first else { return true }
            return !excluded.contains(LocalAppLauncher.flagName(first))
        }
        guard let preferred, let group = groups.first(where: { $0.title == preferred }) else {
            return groups
        }
        return [group] + groups.filter { $0.title != preferred }
    }

    static func environmentPresets(for proxyID: UUID?, in presets: [LaunchProxyPreset]) -> [LaunchPresetGroup] {
        guard let proxyID, let preset = presets.first(where: { $0.id == proxyID }),
              let values = try? preset.environmentValues else { return environment }
        return filter(environment) { preset in
            guard case .environment(let name, _) = preset.value else { return true }
            return values[name] == nil
        }
    }

    private static func filter(_ groups: [LaunchPresetGroup], including: (LaunchPreset) -> Bool) -> [LaunchPresetGroup] {
        groups.compactMap { group in
            let presets = group.presets.filter(including)
            return presets.isEmpty ? nil : LaunchPresetGroup(title: group.title, presets: presets)
        }
    }

    static let appArguments: [LaunchPresetGroup] = [
        .init(title: "Chromium Browsers", presets: [
            .args(["--new-window"], "Open a new window"),
            .args(["--incognito"], "Open an incognito window"),
            .args(["--guest"], "Open a guest session"),
            .args(["--start-maximized"], "Start maximized where supported"),
            .args(["--no-first-run"], "Skip first-run setup"),
            .args(["--disable-extensions"], "Disable extensions for this run"),
            .args(["--disable-gpu"], "Disable GPU acceleration"),
            .args(["--window-size=1280,800"], "Set window width and height"),
            .args(["--headless"], "Run without a window"),
            .args(["--lang=zh-CN"], "Use Simplified Chinese"),
            .args(["--lang=en-US"], "Use US English"),
            .args(["--user-data-dir="], "Choose a separate data directory", needsValue: true),
            .args(["--profile-directory="], "Choose a profile directory name", needsValue: true),
            .args(["--app="], "Open a URL in app mode", needsValue: true),
            .args(["--proxy-server=http://127.0.0.1:7890"], "Set an HTTP proxy; sample port"),
            .args(["--proxy-server=socks5://127.0.0.1:1080"], "Set a SOCKS5 proxy; sample port"),
            .args(["--proxy-bypass-list=localhost,127.0.0.1"], "Skip the proxy for these hosts"),
            .args(["--enable-logging"], "Enable Chromium logging"),
        ]),
        .init(title: "Firefox", presets: [
            .args(["--browser"], "Open a browser window"),
            .args(["--new-window", ""], "Open a URL in a new window", needsValue: true),
            .args(["--new-tab", ""], "Open a URL in a new tab", needsValue: true),
            .args(["--private-window"], "Open a private window"),
            .args(["--private-window", ""], "Open a URL in a private window", needsValue: true),
            .args(["-P", ""], "Choose a named Firefox profile", needsValue: true),
            .args(["--profile", ""], "Choose a Firefox profile path", needsValue: true),
            .args(["--ProfileManager"], "Open the profile manager"),
            .args(["--safe-mode"], "Run Firefox in Troubleshoot Mode"),
            .args(["--headless"], "Run without a window"),
            .args(["--preferences"], "Open Firefox settings"),
            .args(["--kiosk"], "Use kiosk mode"),
        ]),
        .init(title: "Visual Studio Code", presets: [
            .args(["--new-window"], "Open a new window"),
            .args(["--reuse-window"], "Reuse the last active window"),
            .args(["--profile", ""], "Choose a named VS Code profile", needsValue: true),
            .args(["--user-data-dir", ""], "Choose a separate data directory", needsValue: true),
            .args(["--extensions-dir", ""], "Choose an extensions directory", needsValue: true),
            .args(["--disable-extensions"], "Disable extensions for this run"),
            .args(["--disable-gpu"], "Disable GPU acceleration"),
            .args(["--locale", "zh-CN"], "Use Simplified Chinese"),
            .args(["--locale", "en-US"], "Use US English"),
            .args(["--goto", ""], "Open a file at a line and column", needsValue: true),
            .args(["--skip-add-to-recently-opened"], "Keep this entry out of Recents"),
            .args(["--verbose"], "Show more output"),
        ]),
        .init(title: "Electron Applications", presets: [
            .args(["--lang=zh-CN"], "Use Simplified Chinese"),
            .args(["--lang=en-US"], "Use US English"),
            .args(["--disable-http-cache"], "Disable the on-disk HTTP cache"),
            .args(["--disk-cache-size=104857600"], "Limit the disk cache to 100 MiB"),
            .args(["--enable-logging"], "Enable Chromium logging"),
            .args(["--enable-logging=file"], "Write Chromium logs to a file"),
            .args(["--log-file="], "Choose a log file; needs logging enabled", needsValue: true),
            .args(["--proxy-server=http://127.0.0.1:7890"], "Set an HTTP proxy; sample port"),
            .args(["--proxy-bypass-list=localhost;127.0.0.1"], "Skip the proxy for these hosts"),
        ]),
    ]

    static let scriptArguments: [LaunchPresetGroup] = [
        .init(title: "Script conventions", presets: [
            .args(["--help"], "Show help"),
            .args(["--version"], "Show version"),
            .args(["--verbose"], "Show more output"),
            .args(["--quiet"], "Suppress routine output"),
            .args(["--debug"], "Enable debug output"),
            .args(["--dry-run"], "Preview planned changes"),
            .args(["--watch"], "Watch for file changes"),
            .args(["--no-color"], "Suppress colored output"),
            .args(["--config", ""], "Choose a configuration file", needsValue: true),
            .args(["--input", ""], "Choose an input file", needsValue: true),
            .args(["--output", ""], "Choose an output path", needsValue: true),
            .args(["--host", "127.0.0.1"], "Bind to this Mac only"),
            .args(["--port", "8080"], "Set the listening port"),
            .args(["--timeout", "30"], "Set a timeout; check the unit"),
            .args(["--log-level", "info"], "Set the log level"),
            .args(["--format", "json"], "Use JSON output"),
            .args(["--"], "End option parsing"),
        ]),
    ]

    static let environment: [LaunchPresetGroup] = [
        .init(title: "Network and Proxy", presets: [
            .env("http_proxy", "http://127.0.0.1:7890", "HTTP proxy; sample port"),
            .env("https_proxy", "http://127.0.0.1:7890", "Proxy for HTTPS requests; sample port"),
            .env("HTTPS_PROXY", "http://127.0.0.1:7890", "Uppercase HTTPS proxy key"),
            .env("ALL_PROXY", "socks5h://127.0.0.1:1080", "Fallback SOCKS proxy; sample port"),
            .env("NO_PROXY", "localhost,127.0.0.1,::1", "Bypass the proxy for loopback hosts"),
            .env("no_proxy", "localhost,127.0.0.1,::1", "Lowercase proxy bypass key"),
            .env("SSL_CERT_FILE", nil, "Choose a CA certificate bundle"),
            .env("CURL_CA_BUNDLE", nil, "Choose curl’s CA certificate bundle"),
            .env("REQUESTS_CA_BUNDLE", nil, "Choose Python Requests’ CA bundle"),
            .env("NODE_EXTRA_CA_CERTS", nil, "Add trusted CA certificates to Node.js"),
        ]),
        .init(title: "Locale and Terminal", presets: [
            .env("LANG", "zh_CN.UTF-8", "Use a Simplified Chinese locale"),
            .env("LANG", "en_US.UTF-8", "Use a US English locale"),
            .env("LANG", "ja_JP.UTF-8", "Use a Japanese locale"),
            .env("LANG", "C", "Use the standard C locale"),
            .env("LC_ALL", "C", "Force the C locale for all categories"),
            .env("LC_CTYPE", "en_US.UTF-8", "Set UTF-8 character handling"),
            .env("LC_COLLATE", "C", "Use C locale sorting rules"),
            .env("TZ", "Asia/Shanghai", "Use Shanghai time"),
            .env("TZ", "UTC", "Use UTC"),
            .env("TZ", "America/Los_Angeles", "Use Los Angeles time"),
            .env("TZ", "Europe/London", "Use London time"),
            .env("NO_COLOR", "1", "Disable colors in supporting tools"),
            .env("FORCE_COLOR", "1", "Force basic colors in supporting tools"),
            .env("TERM", "dumb", "Use minimal terminal capabilities"),
            .env("EDITOR", "vim", "Select Vim as the default editor"),
            .env("EDITOR", "nano", "Select Nano as the default editor"),
            .env("PAGER", "cat", "Print without paging"),
            .env("PAGER", "less", "View output a page at a time"),
        ]),
        .init(title: "Paths and Toolchains", presets: [
            .env("PATH", "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin", "Search common macOS executable paths"),
            .env("TMPDIR", nil, "Choose a temporary directory"),
            .env("JAVA_HOME", nil, "Choose a JDK installation"),
            .env("XDG_CONFIG_HOME", nil, "Choose a configuration directory"),
            .env("XDG_CACHE_HOME", nil, "Choose a cache directory"),
            .env("XDG_DATA_HOME", nil, "Choose a user data directory"),
            .env("XDG_STATE_HOME", nil, "Choose a persistent state directory"),
            .env("DEVELOPER_DIR", "/Applications/Xcode.app/Contents/Developer", "Use the standard Xcode installation"),
            .env("CLICOLOR", "1", "Use color on supported terminals"),
            .env("CI", "true", "Tell supporting tools they run in CI"),
        ]),
        .init(title: "Python and pip", presets: [
            .env("PYTHONUNBUFFERED", "1", "Print Python output immediately"),
            .env("PYTHONUTF8", "1", "Enable Python UTF-8 mode"),
            .env("PYTHONDONTWRITEBYTECODE", "1", "Skip writing Python bytecode files"),
            .env("PYTHONIOENCODING", "utf-8", "Use UTF-8 for Python standard streams"),
            .env("PYTHONWARNINGS", "default", "Show each Python warning once per location"),
            .env("PYTHONFAULTHANDLER", "1", "Print Python tracebacks on fatal errors"),
            .env("PYTHONPATH", nil, "Add Python module search paths"),
            .env("PIP_NO_INPUT", "1", "Run pip without interactive prompts"),
            .env("PIP_REQUIRE_VIRTUALENV", "1", "Require a virtual environment for pip"),
            .env("PIP_DISABLE_PIP_VERSION_CHECK", "1", "Skip pip version checks"),
            .env("PIP_DEFAULT_TIMEOUT", "30", "Set pip’s socket timeout to 30 seconds"),
            .env("PIP_INDEX_URL", "https://pypi.org/simple/", "Use the official PyPI index"),
            .env("PIP_PROGRESS_BAR", "off", "Hide pip’s progress bar"),
        ]),
        .init(title: "Node.js and npm", presets: [
            .env("NODE_ENV", "development", "Select development mode in supporting tools"),
            .env("NODE_ENV", "production", "Select production mode in supporting tools"),
            .env("NODE_ENV", "test", "Select test mode in supporting tools"),
            .env("NODE_OPTIONS", "--max-old-space-size=4096", "Set Node.js old-space limit to 4 GiB"),
            .env("NODE_OPTIONS", "--enable-source-maps", "Use source maps for Node.js stack traces"),
            .env("NODE_NO_WARNINGS", "1", "Suppress Node.js process warnings"),
            .env("UV_THREADPOOL_SIZE", "8", "Set the libuv thread pool to eight"),
            .env("npm_config_loglevel", "warn", "Show npm warnings and errors"),
            .env("npm_config_loglevel", "verbose", "Show detailed npm logs"),
            .env("npm_config_registry", "https://registry.npmjs.org/", "Use the official npm registry"),
            .env("npm_config_fund", "false", "Hide npm funding messages"),
        ]),
        .init(title: "Git and Homebrew", presets: [
            .env("GIT_PAGER", "cat", "Print Git output without paging"),
            .env("GIT_EDITOR", "vim", "Use Vim for Git messages"),
            .env("GIT_TERMINAL_PROMPT", "0", "Disable Git terminal prompts"),
            .env("GIT_TRACE", "1", "Show Git execution traces"),
            .env("GIT_CONFIG_GLOBAL", nil, "Choose Git’s global config file"),
            .env("HOMEBREW_NO_AUTO_UPDATE", "1", "Skip automatic Homebrew updates"),
            .env("HOMEBREW_NO_ANALYTICS", "1", "Disable Homebrew analytics"),
            .env("HOMEBREW_NO_ENV_HINTS", "1", "Hide Homebrew environment hints"),
            .env("HOMEBREW_NO_COLOR", "1", "Suppress Homebrew output colors"),
            .env("HOMEBREW_NO_INSTALL_CLEANUP", "1", "Skip Homebrew’s post-install cleanup"),
        ]),
    ]
}
