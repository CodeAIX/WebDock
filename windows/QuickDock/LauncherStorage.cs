using QuickDock.Core;

namespace QuickDock;

internal sealed partial class Launcher
{
    private static string DeviceBackupFilter => Words.T("QuickDock Windows backup|*.quickdockdevice",
        "QuickDock Windows 本机备份|*.quickdockdevice");

    private void TryAutomaticBackup()
    {
        if (snapshot.Shortcuts.Length + snapshot.Groups.Length + local.Length == 0)
            return;
        try { library.SaveAutomaticBackup(snapshot, local, settings); }
        catch (Exception error) when (Expected(error)) { status.Text = error.Message; }
    }

    private void BackupDevice()
    {
        using var picker = new SaveFileDialog { Filter = DeviceBackupFilter,
            FileName = $"QuickDock-{DateTime.Today:yyyy-MM-dd}.quickdockdevice" };
        if (picker.ShowDialog(this) == DialogResult.OK)
            library.ExportDevice(picker.FileName, snapshot, local, settings);
    }

    private void RestoreDevice()
    {
        using var picker = new OpenFileDialog { Filter = DeviceBackupFilter };
        if (picker.ShowDialog(this) != DialogResult.OK)
            return;
        var imported = library.ImportDevice(picker.FileName);
        if (!Confirm(Words.T("Replace websites, local shortcuts and launch presets from this backup?",
            "使用这份备份替换网页、本机快捷方式和启动预设？")))
            return;
        var safe = Path.Combine(library.BackupsPath, $"Before-{Guid.NewGuid():N}.quickdockdevice");
        library.ExportDevice(safe, snapshot, local, settings);
        try
        {
            library.Write(imported.Websites);
            library.WriteLocal(imported.Launches);
            // Connection and global keyboard settings are bound to this user session.
            library.WriteSettings(settings with { Profiles = imported.Settings.Profiles, Proxies = imported.Settings.Proxies });
        }
        catch
        {
            library.Write(snapshot);
            library.WriteLocal(local);
            library.WriteSettings(settings);
            throw;
        }
        snapshot = imported.Websites;
        local = imported.Launches;
        settings = library.ReadSettings();
        rowIcons.Images.Clear();
        ReloadFilters();
        status.Text = Words.T("Local library and launch presets restored.", "已恢复本机资料库和启动预设。");
    }

    private void SyncFolder()
    {
        using var folder = new FolderBrowserDialog { InitialDirectory = settings.SyncFolder ?? "" };
        if (folder.ShowDialog(this) != DialogResult.OK)
            return;
        SaveSettings(settings with { SyncProvider = "folder", SyncFolder = folder.SelectedPath });
        _ = SyncCurrent(false);
    }

    private async Task SyncWebDav()
    {
        if (syncing)
            return;
        using var form = new Fields(Words.T("WebDAV sync", "WebDAV 同步"), 240) { Icon = Icon };
        var address = form.Field(Words.T("Folder URL", "文件夹网址"), settings.WebDavUrl);
        var username = form.Field(Words.T("Username", "用户名"), settings.WebDavUser);
        using var password = form.Field(Words.T("Password", "密码"), secret: true);
        try
        {
            if (settings.WebDavUrl is { } previous)
                password.Text = WebCredential.Read(previous, settings.WebDavUser ?? "");
            if (form.ShowDialog(this) != DialogResult.OK)
                return;
            if (!Uri.TryCreate(address.Text.Trim(), UriKind.Absolute, out var uri) || uri.Scheme != Uri.UriSchemeHttps
                || uri.UserInfo.Length != 0 || uri.Fragment.Length != 0 || uri.Query.Length != 0)
                throw new ArgumentException(Words.T("Enter the HTTPS URL of the WebDAV folder.", "请输入 WebDAV 文件夹的 HTTPS 地址。"));
            string user = username.Text.Trim();
            if (user.Contains(':'))
                throw new ArgumentException(Words.T("The WebDAV username cannot contain a colon.", "WebDAV 用户名不能包含冒号。"));
            WebCredential.Save(uri.AbsoluteUri, user, password.Text);
            SaveSettings(settings with { SyncProvider = "webdav", WebDavUrl = uri.AbsoluteUri, WebDavUser = user });
            await SyncCurrent(false);
        }
        catch (Exception error) when (Expected(error)) { Report(error); }
    }

    private async Task SyncCurrent(bool scheduled)
    {
        if (syncing || (scheduled && !settings.AutoSync) || settings.SyncProvider.Length == 0)
            return;
        syncing = true;
        actions.Enabled = false;
        status.Text = Words.T("Synchronizing website rules…", "正在同步网页规则…");
        var source = snapshot;
        bool safetyCopy = false;
        void BeforeUpdate(Snapshot _)
        {
            if (!safetyCopy)
            {
                library.SaveSafetyCopy(source);
                safetyCopy = true;
            }
        }

        try
        {
            var updated = settings.SyncProvider == "folder" && settings.SyncFolder is { } directory
                ? await Task.Run(() => Sync.InFolder(directory, source, BeforeUpdate))
                : settings is { SyncProvider: "webdav", WebDavUrl: not null }
                    ? await Sync.OverWebDav(new Uri(settings.WebDavUrl), settings.WebDavUser ?? "",
                        WebCredential.Read(settings.WebDavUrl, settings.WebDavUser ?? ""), source, BeforeUpdate)
                    : throw new InvalidOperationException("Configure a sync connection first.");
            if (!IsDisposed)
            {
                if (!source.SameLibrary(updated))
                    SetSnapshot(updated);
                status.Text = Words.T("Website rules synchronized.", "网页规则已同步。");
            }
        }
        catch (Exception error) when (Expected(error))
        {
            if (!IsDisposed)
            {
                status.Text = Words.T("Sync failed. ", "同步失败。") + error.Message;
                if (!scheduled)
                    Report(error);
            }
        }
        finally
        {
            syncing = false;
            if (!IsDisposed)
                actions.Enabled = true;
        }
    }
}
