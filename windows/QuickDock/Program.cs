using System.Runtime.InteropServices;
using QuickDock.Core;

namespace QuickDock;

internal static partial class Program
{
    private const string Product = "CodeAIX.QuickDock.Windows";
    private const uint AllowAnyProcess = uint.MaxValue;

    [LibraryImport("user32.dll")]
    [return: MarshalAs(UnmanagedType.Bool)]
    private static partial bool AllowSetForegroundWindow(uint processId);

    [STAThread]
    private static void Main()
    {
        ApplicationConfiguration.Initialize();
        string session = $@"Local\{Product}.{Environment.UserName}";
        using var signal = new EventWaitHandle(false, EventResetMode.AutoReset, session + ".activate");
        using var instance = new Mutex(false, session);
        bool own;
        try { own = instance.WaitOne(0); }
        catch (AbandonedMutexException) { own = true; }
        if (!own)
        {
            AllowSetForegroundWindow(AllowAnyProcess);
            signal.Set();
            return;
        }

        try
        {
            var root = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),
                "CodeAIX", "QuickDock");
            var library = new Library(root);
            Words.Language = library.ReadSettings().Language;
            using var window = new Launcher(library);
            RegisteredWaitHandle? wait = null;
            window.Shown += (_, _) =>
            {
                wait = ThreadPool.RegisterWaitForSingleObject(signal, (_, _) =>
                {
                    if (!window.IsDisposed)
                    {
                        try { window.BeginInvoke(window.Reveal); }
                        catch (InvalidOperationException) { }
                    }
                }, null, Timeout.Infinite, executeOnlyOnce: false);
            };
            try { Application.Run(window); }
            finally { wait?.Unregister(null); }
        }
        catch (Exception error)
        {
            MessageBox.Show(Words.T("QuickDock could not open the local library.\n\n",
                "QuickDock 无法打开本机资料库。\n\n") + error.Message, "QuickDock",
                MessageBoxButtons.OK, MessageBoxIcon.Error);
        }
        finally
        {
            instance.ReleaseMutex();
        }
    }
}
