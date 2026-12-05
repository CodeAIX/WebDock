using System.Text.Json;


namespace QuickDock.Core;

public sealed record ProxyPreset(Guid Id, string Name, string Endpoint, string Bypass, bool BrowserFlags)
{
    public static bool ValidEndpoint(string text) => Uri.TryCreate(text, UriKind.Absolute, out var uri)
        && uri.Scheme is "http" or "https" or "socks4" or "socks5"
        && uri.Host.Length > 0 && uri.Port is > 0 and <= 65535 && uri.UserInfo.Length == 0
        && uri.AbsolutePath is "" or "/" && uri.Query.Length == 0 && uri.Fragment.Length == 0;
}

public static class LocalLaunchExtensions
{
    public static bool IsScript(this LocalLaunch item) => item.InstalledAppId is null
        && (item.Interpreter is not null || !Path.GetExtension(item.Path).Equals(".exe", StringComparison.OrdinalIgnoreCase));
}

public sealed record LaunchOptions(string[] Arguments, Dictionary<string, string> Environment)
{
    public static Dictionary<string, string> ParseEnvironment(IEnumerable<string> lines)
    {
        var values = new Dictionary<string, string>(StringComparer.OrdinalIgnoreCase);
        foreach (var line in lines.Where(x => !string.IsNullOrWhiteSpace(x)))
        {
            int separator = line.IndexOf('=');
            if (separator <= 0 || line.Contains('\0') || line[..separator].Trim().Length == 0
                || !values.TryAdd(line[..separator].Trim(), line[(separator + 1)..]))
                throw new ArgumentException("Enter unique environment variables as KEY=value.");
        }
        return values;
    }

    public static LaunchOptions Resolve(LocalLaunch launch, ProxyPreset? proxy, string? independentDirectory)
    {
        var args = launch.Arguments.ToList();
        var env = new Dictionary<string, string>(launch.Environment, StringComparer.OrdinalIgnoreCase);
        bool chromium = IsChromium(launch.Path);
        if (launch.Locale is { Length: > 0 } locale)
        {
            env.TryAdd("LANG", locale.Replace('-', '_') + ".UTF-8");
            if (chromium && !HasSwitch(args, "--lang"))
                args.Add("--lang=" + locale);
            if (Path.GetFileName(launch.Path).Equals("Code.exe", StringComparison.OrdinalIgnoreCase)
                && !HasSwitch(args, "--locale"))
                args.Add("--locale=" + locale);
        }
        if (launch.TimeZone is { Length: > 0 } timeZone)
            env.TryAdd("TZ", timeZone);

        if (proxy is not null)
        {
            if (!ProxyPreset.ValidEndpoint(proxy.Endpoint))
                throw new ArgumentException("Use an HTTP(S) or SOCKS proxy endpoint without credentials.");
            var bypass = proxy.Bypass.Split([',', ';'], StringSplitOptions.RemoveEmptyEntries | StringSplitOptions.TrimEntries);
            if (proxy.BrowserFlags)
            {
                if (!chromium)
                    throw new ArgumentException("Chromium proxy flags require a Chromium desktop executable.");
                if (HasSwitch(args, "--proxy-server", "--no-proxy-server", "--proxy-pac-url",
                    "--proxy-auto-detect", "--proxy-bypass-list"))
                    throw new ArgumentException("Remove the manually entered Chromium proxy flags before applying this preset.");
                args.Add("--proxy-server=" + proxy.Endpoint);
                if (bypass.Length > 0)
                    args.Add("--proxy-bypass-list=" + string.Join(';', bypass));
            }
            else
            {
                foreach (string key in new[] { "HTTP_PROXY", "HTTPS_PROXY", "ALL_PROXY" })
                    env[key] = proxy.Endpoint;
                env["NO_PROXY"] = string.Join(',', bypass);
            }
        }

        if (independentDirectory is not null)
        {
            if (HasSwitch(args, "--user-data-dir"))
                throw new ArgumentException("Remove the manual --user-data-dir before enabling a managed browser instance.");
            args.Add("--user-data-dir=" + independentDirectory);
        }

        return new(args.ToArray(), env);
    }

    public static bool IsChromium(string path) => Path.GetFileName(path).ToLowerInvariant()
        is "chrome.exe" or "msedge.exe" or "brave.exe" or "vivaldi.exe" or "chromium.exe";

    private static bool HasSwitch(List<string> args, params string[] switches) => args.Any(arg =>
        switches.Any(name => arg.Equals(name, StringComparison.OrdinalIgnoreCase)
            || arg.StartsWith(name + "=", StringComparison.OrdinalIgnoreCase)));
}

public sealed record LocalProfile(string BrowserId, string Directory)
{
    public override string ToString() => Directory;
}

public sealed record DeviceSettings
{
    public static DeviceSettings Default => new();
    public string Language { get; init; } = "";
    public string Theme { get; init; } = "";
    public string Captions { get; init; } = "account";
    public bool Compact { get; init; }
    public bool Badges { get; init; } = true;
    public bool HotKeyEnabled { get; init; } = true;
    public int HotKey { get; init; } = 0x60057; // Ctrl+Alt+W, using WinForms Keys values.
    public string SyncProvider { get; init; } = "";
    public string? SyncFolder { get; init; }
    public string? WebDavUrl { get; init; }
    public string? WebDavUser { get; init; }
    public bool AutoSync { get; init; }
    public ProxyPreset[] Proxies { get; init; } = [];
    public Dictionary<Guid, LocalProfile> Profiles { get; init; } = [];
}

public sealed record DeviceBackup(int Schema, DateTimeOffset CreatedAt, Snapshot Websites,
    LocalLaunch[] Launches, DeviceSettings Settings);

public sealed partial class Library
{
    private string SettingsPath => Path.Combine(Root, "DeviceSettings.json");
    public string BackupsPath => Path.Combine(Root, "Backups");
    public string CustomIconPath => Path.Combine(Root, "Appearance", "QuickDock.ico");

    public DeviceSettings ReadSettings() => File.Exists(SettingsPath)
        ? JsonSerializer.Deserialize<DeviceSettings>(ReadBytes(SettingsPath), Json)
            ?? throw new InvalidDataException("Invalid QuickDock device settings.")
        : DeviceSettings.Default;

    public void WriteSettings(DeviceSettings settings) =>
        AtomicWrite(SettingsPath, JsonSerializer.SerializeToUtf8Bytes(settings, Json));

    public void ExportDevice(string path, Snapshot websites, LocalLaunch[] launches, DeviceSettings settings)
    {
        var backup = new DeviceBackup(1, Now, Validate(websites), launches, settings);
        AtomicWrite(path, JsonSerializer.SerializeToUtf8Bytes(backup, Json));
    }

    public DeviceBackup ImportDevice(string path)
    {
        var backup = JsonSerializer.Deserialize<DeviceBackup>(ReadBytes(path), Json);
        if (backup is not { Schema: 1, Launches: not null, Settings: not null }
            || backup.Launches.Any(x => x is null || x.Id == Guid.Empty || x.Path is null
                || x.Name is null || x.Arguments is null || x.Environment is null)
            || backup.Launches.Select(x => x.Id).Distinct().Count() != backup.Launches.Length
            || backup.Settings.Proxies is null || backup.Settings.Profiles is null)
            throw new InvalidDataException("Unsupported or damaged QuickDock Windows backup.");
        Validate(backup.Websites);
        return backup;
    }

    public void SaveAutomaticBackup(Snapshot websites, LocalLaunch[] launches, DeviceSettings settings)
    {
        string day = DateTime.Today.ToString("yyyy-MM-dd", System.Globalization.CultureInfo.InvariantCulture);
        string path = Path.Combine(BackupsPath, $"Auto-{day}.quickdockdevice");
        if (File.Exists(path))
            return;
        ExportDevice(path, websites, launches, settings);
        foreach (string old in Directory.EnumerateFiles(BackupsPath, "Auto-*.quickdockdevice")
                     .OrderByDescending(Path.GetFileName, StringComparer.Ordinal).Skip(20))
            File.Delete(old);
    }
}
