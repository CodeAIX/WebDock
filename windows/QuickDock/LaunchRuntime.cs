using System.ComponentModel;
using System.Diagnostics;
using System.Runtime.InteropServices;
using System.Security.Cryptography;
using System.Text;
using System.Text.Json;
using QuickDock.Core;

namespace QuickDock;

internal sealed partial class LaunchRuntime : IDisposable
{
    private const int MaximumOutput = 32 * 1024;
    private readonly Dictionary<Guid, LiveProcess> live = [];
    private readonly string root;
    private string Receipts => Path.Combine(root, "ManagedInstances.json");

    private sealed record Receipt(Guid Id, string Path, int Pid, long StartedUtc, string Fingerprint, bool Independent);

    private sealed record LiveProcess(Process Process, Receipt Receipt, bool Managed);

    internal sealed record ScriptResult(int ExitCode, DateTime Started, string Output);

    internal LaunchRuntime(string root)
    {
        this.root = root;
        if (!File.Exists(Receipts))
            return;
        try
        {
            foreach (var receipt in JsonSerializer.Deserialize<Receipt[]>(Library.ReadBytes(Receipts), Library.Json) ?? [])
            {
                if (receipt is not { Independent: true } || live.ContainsKey(receipt.Id))
                    continue;
                try
                {
                    var process = Process.GetProcessById(receipt.Pid);
                    if (Matches(process, receipt))
                        live.Add(receipt.Id, new(process, receipt, true));
                    else
                        process.Dispose();
                }
                catch (ArgumentException) { /* The saved process has already exited. */ }
            }
        }
        catch (Exception error) when (error is IOException or JsonException or UnauthorizedAccessException
            or InvalidDataException)
        {
            // A damaged or inaccessible receipt never grants process ownership.
        }
    }

    internal void TrackUnmanaged(Guid id, Process? process)
    {
        if (process is null)
            return;
        if (live.Remove(id, out var old))
            old.Process.Dispose();
        if (TryReceipt(id, process, "", false) is { } receipt)
            live[id] = new(process, receipt, false);
        else
            process.Dispose();
    }

    internal bool Open(LocalLaunch launch, ProxyPreset? proxy)
    {
        if (launch.InstalledAppId is { } id)
        {
            TrackUnmanaged(launch.Id, InstalledApps.Open(id, launch.Arguments));
            return true;
        }

        string? dir = launch.Independent
            ? Path.Combine(root, "AppData", "Chromium", launch.Id.ToString("N")) : null;
        if (dir is not null && !LaunchOptions.IsChromium(launch.Path))
            throw new ArgumentException(Words.T("Independent instances require a supported Chromium executable.",
                "独立实例需要受支持的 Chromium 浏览器。"));
        var options = LaunchOptions.Resolve(launch, proxy, dir);
        var command = LaunchService.Command(launch, options, false);
        string fingerprint = Convert.ToHexString(SHA256.HashData(
            JsonSerializer.SerializeToUtf8Bytes(new { launch.Path, command.WorkingDirectory, options }, Library.Json)));
        Prune();
        if (live.TryGetValue(launch.Id, out var already))
        {
            if (already.Receipt.Fingerprint != fingerprint)
                throw new InvalidOperationException(Words.T("Close the running instance before applying new launch settings.",
                    "请先退出正在运行的实例，再应用新的启动设置。"));
            BringToFront(already.Process);
            return false;
        }

        bool hasConfig = options.Arguments.Length != 0 || options.Environment.Count != 0
            || !string.IsNullOrWhiteSpace(launch.WorkDirectory);
        if (dir is null && FindRunningByPath(launch.Path))
        {
            if (hasConfig)
                throw new InvalidOperationException(Words.T("This application is already running. Close it before applying launch settings.",
                    "应用已经在运行。请退出后再应用启动设置。"));
            return false;
        }

        if (dir is not null)
            Directory.CreateDirectory(dir);
        var process = Process.Start(command) ?? throw new InvalidOperationException("The application could not be started.");
        if (TryReceipt(launch.Id, process, fingerprint, dir is not null) is { } receipt)
        {
            live[launch.Id] = new(process, receipt, true);
            if (receipt.Independent)
                SaveReceipts();
        }
        else
        {
            process.Dispose();
        }
        return true;
    }

    internal async Task<ScriptResult> RunScript(LocalLaunch launch, ProxyPreset? proxy)
    {
        var command = LaunchService.Command(launch, LaunchOptions.Resolve(launch, proxy, null), true);
        DateTime started = DateTime.Now;
        using var process = Process.Start(command) ?? throw new InvalidOperationException("The script could not be started.");
        var output = new StringBuilder();
        async Task Capture(StreamReader stream)
        {
            char[] buffer = new char[2048];
            int count;
            while ((count = await stream.ReadAsync(buffer.AsMemory()).ConfigureAwait(false)) > 0)
            {
                lock (output)
                {
                    output.Append(buffer, 0, count);
                    if (output.Length > MaximumOutput)
                        output.Remove(0, output.Length - MaximumOutput);
                }
            }
        }
        await Task.WhenAll(Capture(process.StandardOutput), Capture(process.StandardError), process.WaitForExitAsync());
        var bytes = Encoding.UTF8.GetBytes(output.ToString());
        int start = Math.Max(0, bytes.Length - MaximumOutput);
        while (start < bytes.Length && (bytes[start] & 0xC0) == 0x80)
            start++;
        return new(process.ExitCode, started, Encoding.UTF8.GetString(bytes.AsSpan(start)));
    }

    internal bool Running(Guid id) => live.TryGetValue(id, out var item) && Matches(item.Process, item.Receipt);
    internal Guid[] ManagedIds() => live.Where(x => x.Value.Managed && Matches(x.Value.Process, x.Value.Receipt))
        .Select(x => x.Key).ToArray();

    internal bool Quit(Guid id, bool force)
    {
        if (!live.TryGetValue(id, out var target) || !Matches(target.Process, target.Receipt))
            return false;
        if (force && !target.Managed)
            return false;
        try
        {
            if (!force)
                return target.Process.CloseMainWindow();
            target.Process.Kill();
            return true;
        }
        catch (InvalidOperationException) { return false; }
    }

    internal bool Prune()
    {
        var stale = live.Where(x => !Matches(x.Value.Process, x.Value.Receipt)).ToArray();
        foreach (var (id, item) in stale)
        {
            live.Remove(id);
            item.Process.Dispose();
        }
        if (stale.Any(x => x.Value.Receipt.Independent))
            SaveReceipts();
        return stale.Length > 0;
    }

    private void SaveReceipts()
    {
        var receipts = live.Values.Where(x => x.Receipt.Independent).Select(x => x.Receipt).ToArray();
        Library.AtomicWrite(Receipts, JsonSerializer.SerializeToUtf8Bytes(receipts, Library.Json));
    }

    private static Receipt? TryReceipt(Guid id, Process process, string fingerprint, bool independent)
    {
        try
        {
            return !process.HasExited && process.MainModule?.FileName is { } path
                ? new(id, path, process.Id, process.StartTime.ToUniversalTime().Ticks, fingerprint, independent)
                : null;
        }
        catch (Exception error) when (error is Win32Exception or InvalidOperationException or NotSupportedException)
        { return null; }
    }

    private static bool Matches(Process process, Receipt receipt)
    {
        var current = TryReceipt(receipt.Id, process, receipt.Fingerprint, receipt.Independent);
        return current is not null && current.Pid == receipt.Pid && current.StartedUtc == receipt.StartedUtc
            && current.Path.Equals(receipt.Path, StringComparison.OrdinalIgnoreCase);
    }

    private static bool FindRunningByPath(string path)
    {
        bool found = false;
        foreach (var process in Process.GetProcessesByName(Path.GetFileNameWithoutExtension(path)))
        {
            using (process)
            {
                if (TryReceipt(Guid.Empty, process, "", false)?.Path.Equals(path, StringComparison.OrdinalIgnoreCase) != true)
                    continue;
                found = true;
                BringToFront(process);
            }
        }
        return found;
    }

    private static void BringToFront(Process process)
    {
        try
        {
            process.Refresh();
            if (process.MainWindowHandle == 0)
                return;
            ShowWindowAsync(process.MainWindowHandle, 9);
            SetForegroundWindow(process.MainWindowHandle);
        }
        catch (InvalidOperationException) { }
    }

    public void Dispose()
    {
        foreach (var record in live.Values)
            record.Process.Dispose();
    }

    [LibraryImport("user32.dll")]
    [return: MarshalAs(UnmanagedType.Bool)]
    private static partial bool ShowWindowAsync(nint hWnd, int command);

    [LibraryImport("user32.dll")]
    [return: MarshalAs(UnmanagedType.Bool)]
    private static partial bool SetForegroundWindow(nint hWnd);
}
