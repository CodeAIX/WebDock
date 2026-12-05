using System.Diagnostics;
using System.Text.Json;
using Microsoft.Win32;
using QuickDock.Core;

namespace QuickDock;

internal record Browser(string Id, string Name, string Executable, string RelativePath, string? DataPath)
{
    public override string ToString() => Name;
}

internal static class LaunchService
{
    internal static readonly Browser Default = new("", Words.T("System default", "系统默认"), "", "", null);
    internal static readonly Browser[] Browsers =
    [
        Default,
        new("chrome", "Google Chrome", "chrome.exe", @"Google\Chrome\Application\chrome.exe", @"Google\Chrome\User Data"),
        new("edge", "Microsoft Edge", "msedge.exe", @"Microsoft\Edge\Application\msedge.exe", @"Microsoft\Edge\User Data"),
        new("chromium", "Chromium", "chrome.exe", @"Chromium\Application\chrome.exe", @"Chromium\User Data"),
        new("firefox", "Firefox", "firefox.exe", @"Mozilla Firefox\firefox.exe", null),
        new("brave", "Brave", "brave.exe", @"BraveSoftware\Brave-Browser\Application\brave.exe", @"BraveSoftware\Brave-Browser\User Data"),
        new("vivaldi", "Vivaldi", "vivaldi.exe", @"Vivaldi\Application\vivaldi.exe", @"Vivaldi\User Data")
    ];

    internal static string? Open(Website website, LocalProfile? profileOverride, out Process? browserProcess)
    {
        browserProcess = null;
        if (!Library.IsWebAddress(website.NormalizedURLString))
            throw new ArgumentException(Words.T("Enter an HTTP or HTTPS website.", "请输入 HTTP 或 HTTPS 网址。"));
        if (string.IsNullOrEmpty(website.PreferredBrowserFamilyRaw) && profileOverride is null)
        {
            OpenDefault(website.NormalizedURLString);
            return null;
        }

        var browser = Browsers.FirstOrDefault(x => x.Id == website.PreferredBrowserFamilyRaw);
        if (profileOverride is not null && Browsers.FirstOrDefault(x => x.Id == profileOverride.BrowserId) is { } overridden
            && ProfileExists(overridden, profileOverride.Directory)
            && FindBrowser(overridden) is not null)
        {
            browser = overridden;
        }
        else
        {
            profileOverride = null;
        }
        var executable = browser is null ? null : FindBrowser(browser);
        if (executable is null)
        {
            OpenDefault(website.NormalizedURLString);
            return Words.T("Preferred browser unavailable. Opened in the system default.",
                "指定浏览器不可用。已使用系统默认浏览器。");
        }

        var command = new ProcessStartInfo(executable);
        string? warning = null;
        if (profileOverride is not null)
            command.ArgumentList.Add("--profile-directory=" + profileOverride.Directory);
        else if (website.TargetAccountEmail is { Length: > 0 } email)
        {
            var result = FindProfile(browser!, email);
            if (result.Status == ProfileStatus.Match)
                command.ArgumentList.Add("--profile-directory=" + result.Directory);
            else
                warning = result.Status == ProfileStatus.Ambiguous
                    ? Words.T("Multiple profiles match. Opened with the browser's default profile.",
                        "有多个匹配的配置。已使用该浏览器的默认配置。")
                    : Words.T("Account profile unavailable. Opened with the browser's default profile.",
                        "账号配置不可用。已使用该浏览器的默认配置。");
        }
        command.ArgumentList.Add(website.NormalizedURLString);
        browserProcess = Process.Start(command);
        return warning;
    }

    internal static ProcessStartInfo Command(LocalLaunch launch, LaunchOptions options, bool capture)
    {
        if (!Path.IsPathFullyQualified(launch.Path) || !File.Exists(launch.Path))
            throw new FileNotFoundException(Words.T("The selected file could not be found.", "找不到所选文件。"), launch.Path);
        string? interpreter = launch.Interpreter;
        bool batch = Path.GetExtension(launch.Path).ToLowerInvariant() is ".bat" or ".cmd";
        if (interpreter is not null && (!Path.IsPathFullyQualified(interpreter) || !File.Exists(interpreter)
            || !Path.GetExtension(interpreter).Equals(".exe", StringComparison.OrdinalIgnoreCase)))
            throw new FileNotFoundException(Words.T("Select an executable interpreter.", "请选择 .exe 解释器。"), interpreter);
        bool cmd = batch && (interpreter is null || Path.GetFileName(interpreter).Equals("cmd.exe", StringComparison.OrdinalIgnoreCase));
        var command = new ProcessStartInfo(cmd ? Path.Combine(Environment.SystemDirectory, "cmd.exe") : interpreter ?? launch.Path)
        {
            WorkingDirectory = launch.WorkDirectory ?? Path.GetDirectoryName(launch.Path)!,
            UseShellExecute = false,
            RedirectStandardOutput = capture,
            RedirectStandardError = capture,
            CreateNoWindow = capture
        };
        if (cmd)
        {
            static string BatchQuote(string value)
            {
                if (value.Any(c => char.IsControl(c) || c is '"' or '%' or '!'))
                    throw new ArgumentException(Words.T("Batch file paths and arguments cannot contain quotes, % or !.",
                        "批处理文件路径和参数不能含引号、% 或 !。"));
                return "\"" + value + "\"";
            }

            var batchArguments = string.Join(' ', new[] { launch.Path }.Concat(options.Arguments).Select(BatchQuote));
            command.Arguments = "/d /s /v:off /c \"" + batchArguments + "\"";
        }
        else
        {
            if (interpreter is not null)
            {
                string name = Path.GetFileNameWithoutExtension(interpreter);
                if (Path.GetExtension(launch.Path).Equals(".ps1", StringComparison.OrdinalIgnoreCase)
                    && (name.Equals("powershell", StringComparison.OrdinalIgnoreCase)
                        || name.Equals("pwsh", StringComparison.OrdinalIgnoreCase)))
                {
                    command.ArgumentList.Add("-NoProfile");
                    command.ArgumentList.Add("-File");
                }
                command.ArgumentList.Add(launch.Path);
            }
            foreach (string argument in options.Arguments)
                command.ArgumentList.Add(argument);
        }

        foreach (var (key, value) in options.Environment)
            command.Environment[key] = value;
        return command;
    }

    internal static void OpenDefault(string url)
    {
        using var started = Process.Start(new ProcessStartInfo(url) { UseShellExecute = true });
    }

    internal static string? FindBrowser(Browser browser)
    {
        foreach (string root in new[]
        {
            Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),
            Environment.GetFolderPath(Environment.SpecialFolder.ProgramFiles),
            Environment.GetFolderPath(Environment.SpecialFolder.ProgramFilesX86)
        })
        {
            string file = Path.Combine(root, browser.RelativePath);
            if (File.Exists(file))
                return file;
        }

        if (browser.Id == "chromium")
            return null; // Chrome and Chromium share the executable name.
        string key = @"Software\Microsoft\Windows\CurrentVersion\App Paths\" + browser.Executable;
        foreach (var hive in new[] { RegistryHive.CurrentUser, RegistryHive.LocalMachine })
        foreach (var view in new[] { RegistryView.Registry64, RegistryView.Registry32 })
        {
            using var baseKey = RegistryKey.OpenBaseKey(hive, view);
            using var app = baseKey.OpenSubKey(key);
            if (app?.GetValue(null) is string path && File.Exists(path.Trim('"')))
                return path.Trim('"');
        }
        return null;
    }

    internal sealed record BrowserProfile(string Directory, string Name, string? Email)
    {
        public override string ToString() => Email is null ? $"{Name} · {Directory}" : $"{Name} · {Email} · {Directory}";
    }

    internal static BrowserProfile[] GetProfiles(Browser browser)
    {
        if (browser.DataPath is not { } path)
            return [];
        string directory = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), path);
        using var metadata = File.Open(Path.Combine(directory, "Local State"), FileMode.Open, FileAccess.Read,
            FileShare.ReadWrite | FileShare.Delete);
        if (metadata.Length > 8 * 1024 * 1024)
            throw new InvalidDataException("Browser metadata is too large.");
        return ChromiumProfiles.List(metadata, name => Directory.Exists(Path.Combine(directory, name)))
            .Select(x => new BrowserProfile(x.Directory, x.Name, x.Email)).ToArray();
    }

    private static bool ProfileExists(Browser browser, string directory)
    {
        try { return GetProfiles(browser).Any(x => x.Directory == directory); }
        catch (Exception error) when (error is IOException or UnauthorizedAccessException or JsonException or InvalidDataException)
        { return false; }
    }

    private static ProfileResult FindProfile(Browser browser, string email)
    {
        if (browser.DataPath is not { } path)
            return new(ProfileStatus.Missing);
        string directory = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), path);
        try
        {
            using var metadata = File.Open(Path.Combine(directory, "Local State"), FileMode.Open, FileAccess.Read,
                FileShare.ReadWrite | FileShare.Delete);
            if (metadata.Length <= 8 * 1024 * 1024)
                return ChromiumProfiles.Match(metadata, email, name => Directory.Exists(Path.Combine(directory, name)));
        }
        catch (Exception error) when (error is IOException or UnauthorizedAccessException or JsonException)
        {
            // Browser metadata can be unavailable during updates or before first launch.
        }
        return new(ProfileStatus.Missing);
    }
}
