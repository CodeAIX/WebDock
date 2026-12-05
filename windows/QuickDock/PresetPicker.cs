using QuickDock.Core;
using System.Globalization;

namespace QuickDock;

internal static class PresetPicker
{
    private sealed record Entry(string Key, string? Value, string Description, string? Executable = null)
    {
        public override string ToString() => Key + (string.IsNullOrEmpty(Value) ? "" : " " + Value) + "  ·  " + Description;
    }

    private static readonly Entry[] Arguments =
    [
        new("--new-window", "", Words.T("Open a new window", "打开新窗口"), "chromium"),
        new("--incognito", "", Words.T("Open an incognito window", "打开无痕窗口"), "chromium"),
        new("--guest", "", Words.T("Guest session", "访客会话"), "chromium"),
        new("--start-maximized", "", Words.T("Open maximized", "最大化窗口"), "chromium"),
        new("--window-size=", "1280,800", Words.T("Window dimensions", "窗口尺寸"), "chromium"),
        new("--disable-extensions", "", Words.T("Disable extensions for this launch", "本次启动禁用扩展"), "chromium"),
        new("--disable-gpu", "", Words.T("Disable GPU acceleration", "关闭 GPU 加速")),
        new("--headless", "", Words.T("Run without a window", "无界面运行"), "chromium"),
        new("--lang=", "zh-CN", Words.T("Interface language", "界面语言"), "chromium"),
        new("--user-data-dir=", null, Words.T("Chromium data folder", "Chromium 数据目录"), "chromium"),
        new("--profile-directory=", null, Words.T("Chromium profile directory", "Chromium 配置目录"), "chromium"),
        new("--proxy-server=", "http://127.0.0.1:7890", Words.T("HTTP proxy example", "HTTP 代理示例"), "chromium"),
        new("--proxy-server=", "socks5://127.0.0.1:1080", Words.T("SOCKS proxy example", "SOCKS 代理示例"), "chromium"),
        new("--proxy-bypass-list=", "localhost;127.0.0.1", Words.T("Local proxy bypass", "代理绕过本机地址"), "chromium"),
        new("--enable-logging", "", Words.T("Chromium logging", "Chromium 日志"), "chromium"),
        new("--private-window", "", Words.T("Firefox private window", "Firefox 隐私窗口"), "firefox.exe"),
        new("--ProfileManager", "", Words.T("Firefox profile manager", "Firefox 配置管理器"), "firefox.exe"),
        new("--new-tab", null, Words.T("Firefox URL in a new tab", "Firefox 在新标签中打开网址"), "firefox.exe"),
        new("--profile", null, Words.T("Select a named VS Code profile", "指定 VS Code 配置"), "code.exe"),
        new("--reuse-window", "", Words.T("Reuse the VS Code window", "复用 VS Code 窗口"), "code.exe"),
        new("--locale", "zh-CN", Words.T("VS Code interface language", "VS Code 界面语言"), "code.exe"),
        new("--goto", null, Words.T("File and line number", "文件和行号"), "code.exe"),
        new("--help", "", Words.T("Show program help", "显示程序帮助")),
        new("--version", "", Words.T("Show version", "显示版本")),
        new("--verbose", "", Words.T("Verbose output", "详细输出")),
        new("--dry-run", "", Words.T("Preview without running", "预览执行计划")),
        new("--no-color", "", Words.T("Plain text output", "纯文本输出")),
        new("--config", null, Words.T("Configuration file", "配置文件")),
        new("--input", null, Words.T("Input file", "输入文件")),
        new("--output", null, Words.T("Output path", "输出路径")),
        new("--host", "127.0.0.1", Words.T("Local bind address", "本机监听地址")),
        new("--port", "8080", Words.T("Listening port", "监听端口")),
        new("--log-level", "info", Words.T("Log level", "日志级别"))
    ];

    private static readonly Entry[] EnvironmentKeys =
    [
        new("HTTP_PROXY", "http://127.0.0.1:7890", "HTTP"),
        new("HTTPS_PROXY", "http://127.0.0.1:7890", "HTTPS"),
        new("ALL_PROXY", "socks5://127.0.0.1:1080", "SOCKS"),
        new("NO_PROXY", "localhost,127.0.0.1,::1", Words.T("Proxy bypass", "绕过代理")),
        new("TZ", "UTC", Words.T("Time zone for supporting runtimes", "供支持该变量的运行时使用")),
        new("LANG", "en_US.UTF-8", Words.T("Language for supporting runtimes", "供支持该变量的运行时使用")),
        new("JAVA_HOME", null, "Java"),
        new("NODE_ENV", "development", "Node.js"),
        new("NODE_OPTIONS", "--max-old-space-size=4096", "Node.js"),
        new("PYTHONUNBUFFERED", "1", Words.T("Unbuffered Python output", "Python 无缓冲输出")),
        new("PYTHONUTF8", "1", Words.T("Python UTF-8 mode", "Python UTF-8 模式")),
        new("PYTHONDONTWRITEBYTECODE", "1", Words.T("Skip Python bytecode files", "跳过 Python 字节码文件")),
        new("PYTHONIOENCODING", "utf-8", "Python"),
        new("PYTHONFAULTHANDLER", "1", "Python"),
        new("DOTNET_CLI_TELEMETRY_OPTOUT", "1", ".NET"),
        new("DOTNET_ENVIRONMENT", "Development", ".NET"),
        new("RUST_LOG", "info", "Rust"),
        new("RUST_BACKTRACE", "1", "Rust"),
        new("GIT_TERMINAL_PROMPT", "0", "Git"),
        new("NO_COLOR", "1", Words.T("Plain text output", "纯文本输出"))
    ];

    internal static void Insert(Form owner, TextBox target, bool environment, string path, bool independent,
        bool proxySelected)
    {
        string family = LaunchOptions.IsChromium(path) ? "chromium" : Path.GetFileName(path).ToLowerInvariant();
        var items = (environment ? EnvironmentKeys : Arguments)
            .Where(x => (!independent || x.Key != "--user-data-dir=")
                && (!proxySelected || (!x.Key.Contains("PROXY", StringComparison.Ordinal)
                    && !x.Key.StartsWith("--proxy-", StringComparison.Ordinal))))
            .OrderByDescending(x => x.Executable is not null && x.Executable == family).ToArray();
        using var dialog = new Fields(environment ? Words.T("Environment presets", "环境变量预设")
            : Words.T("Argument presets", "启动参数预设"), 365);
        var search = dialog.Field(Words.T("Search presets", "搜索预设"));
        var options = dialog.Add(Words.T("Preset", "预设"), new ListBox { Height = 180, IntegralHeight = false });
        var value = dialog.Field(Words.T("Value", "值"));
        void Reload() => options.DataSource =
            items.Where(x => x.ToString().Contains(search.Text.Trim(), StringComparison.CurrentCultureIgnoreCase)).ToArray();
        options.SelectedIndexChanged += (_, _) => value.Text = (options.SelectedItem as Entry)?.Value ?? "";
        search.TextChanged += (_, _) => Reload();
        Reload();
        if (dialog.ShowDialog(owner) != DialogResult.OK || options.SelectedItem is not Entry entry)
            return;

        if (entry.Value is null && string.IsNullOrWhiteSpace(value.Text))
        {
            MessageBox.Show(owner, Words.T("Enter a value before applying this preset.", "请填写值后再应用这项预设。"), "QuickDock");
            return;
        }
        if (environment)
        {
            var lines = target.Lines.Where(x => !x.TrimStart().StartsWith(entry.Key + "=", StringComparison.OrdinalIgnoreCase));
            target.Lines = [.. lines.Where(x => x.Length > 0), entry.Key + "=" + value.Text];
        }
        else
        {
            string[] added = string.IsNullOrEmpty(value.Text) ? [entry.Key]
                : entry.Key.EndsWith('=') ? [entry.Key + value.Text] : [entry.Key, value.Text];
            target.Lines = [.. target.Lines.Where(x => x.Length > 0), .. added];
        }
    }

    internal static void PickLocale(Form owner, TextBox language, TextBox zone)
    {
        using var form = new Fields(Words.T("Language and time zone", "语言与时区"), 290);
        var cultures = CultureInfo.GetCultures(CultureTypes.SpecificCultures).OrderBy(x => x.DisplayName).ToArray();
        var locale = form.Add(Words.T("Language", "语言"), new ComboBox { DropDownStyle = ComboBoxStyle.DropDown });
        locale.AutoCompleteSource = AutoCompleteSource.ListItems;
        locale.AutoCompleteMode = AutoCompleteMode.SuggestAppend;
        locale.Items.AddRange(cultures.Select(c => (object)c.Name).ToArray());
        locale.Text = language.Text;
        var cities = form.Add(Words.T("Time zone", "时区"), new ComboBox { DropDownStyle = ComboBoxStyle.DropDown });
        cities.AutoCompleteSource = AutoCompleteSource.ListItems;
        cities.AutoCompleteMode = AutoCompleteMode.SuggestAppend;
        var zones = TimeZoneInfo.GetSystemTimeZones()
            .Select(x => TimeZoneInfo.TryConvertWindowsIdToIanaId(x.Id, out var iana) ? iana : x.Id)
            .OfType<string>().Order().ToArray();
        cities.Items.AddRange([ "UTC", .. zones.Cast<object>() ]);
        cities.Text = zone.Text;
        var replaceLanguage = form.Add(Words.T("Apply language", "应用语言"), new CheckBox { Checked = true });
        var replaceZone = form.Add(Words.T("Apply time zone", "应用时区"), new CheckBox { Checked = true });
        if (form.ShowDialog(owner) == DialogResult.OK)
        {
            if (replaceLanguage.Checked)
                language.Text = locale.Text;
            if (replaceZone.Checked)
                zone.Text = cities.Text;
        }
    }
}
