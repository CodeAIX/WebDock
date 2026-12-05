using System.Diagnostics;
using System.Text.Json;
using QuickDock.Core;

namespace QuickDock;

internal static class WindowsSmoke
{
    private sealed record Result(string[] Args, string? Environment, string? Proxy, string WorkingDirectory);

    [STAThread]
    private static void Main(string[] args)
    {
        if (args is ["--probe", var target, .. var received])
        {
            File.WriteAllText(target, JsonSerializer.Serialize(new Result(received, Environment.GetEnvironmentVariable("QUICKDOCK_PROBE"),
                Environment.GetEnvironmentVariable("HTTPS_PROXY"), Environment.CurrentDirectory)));
            return;
        }

        string root = Path.Combine(Path.GetTempPath(), "QuickDock Runtime Smoke " + Guid.NewGuid().ToString("N"));
        Directory.CreateDirectory(root);
        try
        {
            string probe = Path.Combine(root, "QuickDockArgumentProbe.exe");
            File.Copy(Environment.ProcessPath!, probe);
            string resultPath = Path.Combine(root, "result.json");
            string[] payload = ["with spaces", "中文参数", "a\"b", ""];
            var launch = new LocalLaunch(Guid.NewGuid(), "Argument probe", probe, null, root,
                ["--probe", resultPath, .. payload], new() { ["QUICKDOCK_PROBE"] = "env 值" });
            var proxy = new ProxyPreset(Guid.NewGuid(), "Fixture", "http://127.0.0.1:7890", "localhost", false);
            using var runtime = new LaunchRuntime(root);
            Require(runtime.Open(launch, proxy), "start a real Windows executable");
            WaitUntil(() => File.Exists(resultPath) && new FileInfo(resultPath).Length > 0);
            var result = JsonSerializer.Deserialize<Result>(File.ReadAllText(resultPath))!;
            Require(result.Args.SequenceEqual(payload) && result.Environment == "env 值"
                && result.Proxy == proxy.Endpoint && result.WorkingDirectory == root,
                "child received exact arguments, UTF-8 environment, proxy preset and working directory");
            Require(Environment.GetEnvironmentVariable("QUICKDOCK_PROBE") is null, "launch variables do not leak to QuickDock");
            WaitUntil(() => !runtime.Running(launch.Id));

            string batch = Path.Combine(root, "test script.cmd");
            File.WriteAllText(batch, "@echo off\r\necho Argument=[%~1]\r\necho Environment=[%QUICKDOCK_SCRIPT%]\r\nexit /b 7\r\n");
            var script = new LocalLaunch(Guid.NewGuid(), "Script fixture", batch, null, root,
                ["argument with spaces"], new() { ["QUICKDOCK_SCRIPT"] = "captured" });
            var scriptResult = runtime.RunScript(script, null).GetAwaiter().GetResult();
            Require(scriptResult.ExitCode == 7 && scriptResult.Output.Contains("Argument=[argument with spaces]")
                && scriptResult.Output.Contains("Environment=[captured]"), "batch launch, bounded output capture and exit result");

            if (args.Contains("--headless"))
                return;

            VerifyLegacyWindow(root);

            string address = "https://example.test/" + Guid.NewGuid().ToString("N");
            WebCredential.Save(address, "test", "sample");
            try { Require(WebCredential.Read(address, "test") == "sample", "WebDAV credential round trip"); }
            finally { WebCredential.Save(address, "test", ""); }
            Require(WebCredential.Read(address, "test") == "", "WebDAV credential deletion");

            var catalog = InstalledApps.Enumerate();
            Require(catalog.Length > 0 && catalog.Any(x => x.Path is not null), "enumerate installed app entries and desktop executable choices");
            var calculator = catalog.FirstOrDefault(x => x.AppId?.StartsWith("Microsoft.WindowsCalculator_", StringComparison.Ordinal) == true);
            if (calculator?.AppId is { } id)
            {
                bool wasRunning = CalculatorRunning();
                using var activated = InstalledApps.Open(id, []);
                WaitUntil(CalculatorRunning);
                Require(!wasRunning, "activate a packaged app from its catalog ID");
                foreach (var process in Process.GetProcessesByName("CalculatorApp"))
                {
                    using (process)
                        process.CloseMainWindow();
                }
            }
            else
            {
                Console.WriteLine("SKIP packaged app activation: the system calculator is absent");
            }
        }
        finally { Directory.Delete(root, recursive: true); }
    }

    private static void VerifyLegacyWindow(string root)
    {
        ApplicationConfiguration.Initialize();
        Application.SetUnhandledExceptionMode(UnhandledExceptionMode.ThrowException);
        using var handleMonitor = new System.Windows.Forms.Timer { Interval = 50 };
        var library = new Library(Path.Combine(root, "legacy"));
        library.WriteLocal([new(Guid.NewGuid(), "Legacy explorer entry",
            Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.Windows), "explorer.exe"),
            null, null, [], new())]);
        bool opened = false;
        using var window = new Launcher(library);
        handleMonitor.Tick += (_, _) =>
        {
            var list = window.Controls.OfType<ListView>().Single();
            opened = window.Visible && list.Items.Count == 1 && list.Items[0].Text == "Legacy explorer entry"
                && list.SmallImageList?.Handle != 0;
            handleMonitor.Stop();
            Application.ExitThread();
        };
        handleMonitor.Start();
        Application.Run(window);
        Require(opened, "open the launcher with a legacy shortcut and native icon");
    }

    private static bool CalculatorRunning()
    {
        var processes = Process.GetProcessesByName("CalculatorApp");
        foreach (var process in processes)
            process.Dispose();
        return processes.Length > 0;
    }

    private static void WaitUntil(Func<bool> ready)
    {
        for (int n = 0; n < 100; n++)
        {
            if (ready())
                return;
            Thread.Sleep(100);
        }
        throw new TimeoutException("Windows smoke test timed out.");
    }

    private static void Require(bool passed, string name)
    {
        if (!passed)
            throw new InvalidOperationException("FAIL " + name);
        Console.WriteLine("PASS " + name);
    }
}
