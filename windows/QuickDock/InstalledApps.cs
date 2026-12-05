using System.Diagnostics;
using System.Runtime.InteropServices;
using System.ComponentModel;

namespace QuickDock;

internal sealed record InstalledApp(string Name, string? AppId, string? Path,
    string[] Arguments, string? WorkDirectory)
{
    public override string ToString() => Name + "  ·  " + (AppId is null
        ? Words.T("Desktop executable", "桌面程序") : Words.T("Windows app entry", "Windows 应用入口"));
}

internal static partial class InstalledApps
{
    private const string AppsFolder = "shell:::{4234D49B-0245-4DF3-B780-3893943456E1}";
    private static readonly Guid ActivationClass = new("45BA127D-10A8-46EA-8AB7-56EA9078943C");

    internal static InstalledApp? Choose(Form owner)
    {
        using var dialog = new Fields(Words.T("Installed applications", "已安装的应用"), 385);
        dialog.Icon = owner.Icon;
        var search = dialog.Field(Words.T("Search by name", "按名称搜索"));
        var choices = dialog.Add(Words.T("Application", "应用"), new ListBox { Height = 225, IntegralHeight = false });
        var entries = Enumerate();
        void Filter()
        {
            choices.DataSource = entries.Where(x => x.Name.Contains(search.Text.Trim(),
                StringComparison.CurrentCultureIgnoreCase)).ToArray();
        }
        search.TextChanged += (_, _) => Filter();
        choices.DoubleClick += (_, _) => { if (choices.SelectedItem != null) dialog.DialogResult = DialogResult.OK; };
        Filter();
        return dialog.ShowDialog(owner) == DialogResult.OK ? choices.SelectedItem as InstalledApp : null;
    }

    internal static InstalledApp[] Enumerate()
    {
        var entries = new List<InstalledApp>();
        try
        {
            dynamic shell = Activator.CreateInstance(Type.GetTypeFromProgID("Shell.Application", true)!)!;
            dynamic? folder = shell.NameSpace(AppsFolder);
            if (folder != null)
                foreach (object raw in folder.Items())
                {
                    dynamic item = raw;
                    string id = (string)item.Path;
                    if (ValidId(id))
                        entries.Add(new((string)item.Name, id, null, [], null));
                }
        }
        catch (COMException) { /* Desktop links below remain available. */ }

        try
        {
            dynamic shortcutReader = Activator.CreateInstance(Type.GetTypeFromProgID("WScript.Shell", true)!)!;
            foreach (var location in new[] { Environment.SpecialFolder.Programs, Environment.SpecialFolder.CommonPrograms })
            {
                string root = Environment.GetFolderPath(location);
                if (!Directory.Exists(root))
                    continue;
                foreach (string link in Directory.EnumerateFiles(root, "*.lnk", new EnumerationOptions
                         { RecurseSubdirectories = true, IgnoreInaccessible = true, AttributesToSkip = FileAttributes.ReparsePoint }))
                {
                    try
                    {
                        dynamic shortcut = shortcutReader.CreateShortcut(link);
                        string exe = Environment.ExpandEnvironmentVariables((string)shortcut.TargetPath);
                        if (!Path.IsPathFullyQualified(exe) || !File.Exists(exe)
                            || !Path.GetExtension(exe).Equals(".exe", StringComparison.OrdinalIgnoreCase))
                            continue;
                        string[] args = SplitArguments((string)shortcut.Arguments);
                        string directory = Environment.ExpandEnvironmentVariables((string)shortcut.WorkingDirectory);
                        entries.Add(new(Path.GetFileNameWithoutExtension(link), null, exe, args,
                            Path.IsPathFullyQualified(directory) && Directory.Exists(directory) ? directory : null));
                    }
                    catch (COMException) { /* Skip malformed or inaccessible shortcuts. */ }
                }
            }
        }
        catch (COMException) { /* The Windows apps folder remains available. */ }

        return entries.DistinctBy(x => (x.Name, x.AppId, x.Path, string.Join('\0', x.Arguments)))
            .OrderBy(x => x.Name, StringComparer.CurrentCultureIgnoreCase)
            .ThenBy(x => x.AppId is not null).ToArray();
    }

    internal static bool ValidId(string? id) => id is { Length: > 0 and <= 512 }
        && !id.Any(c => char.IsControl(c) || c is '\\' or '/' or '"' or ':');

    internal static bool SupportsActivationArguments(string? id) => id?.Contains('!') == true;

    internal static Process? Open(string id, string[] args)
    {
        if (!ValidId(id))
            throw new ArgumentException(Words.T("Select the installed application again.", "请重新选择已安装应用。"));
        if (SupportsActivationArguments(id))
        {
            var manager = (ActivationManager)Activator.CreateInstance(Type.GetTypeFromCLSID(ActivationClass, true)!)!;
            try
            {
                int result = manager.ActivateApplication(id, string.Join(' ', args.Select(QuoteArgument)), 0, out uint processId);
                if (result < 0)
                    throw new InvalidOperationException(Words.T("Windows could not activate the selected app. Check that it is still installed.",
                        "Windows 无法启动所选应用，请确认该应用仍已安装。"), Marshal.GetExceptionForHR(result));
                try { return processId == 0 ? null : Process.GetProcessById(checked((int)processId)); }
                catch (ArgumentException) { return null; }
            }
            finally { Marshal.ReleaseComObject(manager); }
        }

        if (args.Length != 0)
            throw new ArgumentException(Words.T("Choose a desktop executable to pass arguments to this application.",
                "请选用桌面程序入口来传递参数。"));
        var command = new ProcessStartInfo(Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.Windows), "explorer.exe"));
        command.ArgumentList.Add(@"shell:AppsFolder\" + id);
        using var process = Process.Start(command);
        return null;
    }

    internal static string QuoteArgument(string value)
    {
        if (value.Length > 0 && !value.Any(c => char.IsWhiteSpace(c) || c is '"'))
            return value;
        var escaped = new System.Text.StringBuilder().Append('"');
        int slashes = 0;
        foreach (char ch in value)
        {
            if (ch == '\\')
            {
                slashes++;
                continue;
            }
            escaped.Append('\\', slashes * (ch == '"' ? 2 : 1) + (ch == '"' ? 1 : 0));
            escaped.Append(ch);
            slashes = 0;
        }
        return escaped.Append('\\', slashes * 2).Append('"').ToString();
    }

    private static string[] SplitArguments(string arguments)
    {
        if (string.IsNullOrWhiteSpace(arguments))
            return [];
        nint argv = CommandLineToArgv("quickdock " + arguments, out int count);
        if (argv == 0)
            throw new Win32Exception();
        try
        {
            return Enumerable.Range(1, count - 1).Select(i => Marshal.PtrToStringUni(Marshal.ReadIntPtr(argv, i * IntPtr.Size))!)
                .ToArray();
        }
        finally { LocalFree(argv); }
    }

    [ComImport, Guid("2E941141-7F97-4756-BA1D-9DECDE894A3D"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    private interface ActivationManager
    {
        [PreserveSig]
        int ActivateApplication([MarshalAs(UnmanagedType.LPWStr)] string appUserModelId,
            [MarshalAs(UnmanagedType.LPWStr)] string arguments, uint options, out uint processId);
    }

    [LibraryImport("shell32.dll", EntryPoint = "CommandLineToArgvW", StringMarshalling = StringMarshalling.Utf16, SetLastError = true)]
    private static partial nint CommandLineToArgv(string commandLine, out int count);

    [LibraryImport("kernel32.dll")]
    private static partial nint LocalFree(nint pointer);
}
