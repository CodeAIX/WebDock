using System.Runtime.InteropServices;
using System.ComponentModel;
using Microsoft.Win32;
using QuickDock.Core;

namespace QuickDock;

internal sealed partial class Launcher
{
    private ProxyPreset? ProxyFor(LocalLaunch launch) => settings.Proxies.FirstOrDefault(x => x.Id == launch.ProxyId);

    private void LaunchApp(LocalLaunch launch)
    {
        status.Text = runtime.Open(launch, ProxyFor(launch))
            ? Words.T("Started ", "已启动 ") + launch.Name
            : Words.T("Already running ", "已在运行 ") + launch.Name;
        RefreshList();
    }

    private async Task RunScript(LocalLaunch launch)
    {
        if (!runningScripts.Add(launch.Id))
            return;
        status.Text = Words.T("Running ", "正在运行 ") + launch.Name;
        RefreshList();
        try
        {
            var result = await runtime.RunScript(launch, ProxyFor(launch));
            if (IsDisposed)
                return;
            scriptResults[launch.Id] = result;
            status.Text = launch.Name + $"  ·  {Words.T("Exit code", "退出码")} {result.ExitCode}";
            if (result.ExitCode == 0 && local.FirstOrDefault(x => x.Id == launch.FollowUpId && !x.IsScript()) is { } followUp)
                LaunchApp(followUp);
        }
        catch (Exception error) when (Expected(error))
        {
            if (!IsDisposed)
                Report(error);
        }
        finally
        {
            runningScripts.Remove(launch.Id);
            if (!IsDisposed)
                RefreshList();
        }
    }

    private void ShowScriptOutput()
    {
        if (Selected is not LocalLaunch launch || !scriptResults.TryGetValue(launch.Id, out var result))
            return;
        using var form = new Fields(launch.Name + " · " + Words.T("Last script run", "上次脚本运行"), 440);
        form.Add(Words.T("Exit code", "退出码"), new Label { Text = $"{result.ExitCode} · {result.Started:g}", AutoSize = true });
        form.Add(Words.T("Output", "输出"), new TextBox { Height = 285, Multiline = true, ReadOnly = true,
            ScrollBars = ScrollBars.Both, WordWrap = false, Text = result.Output });
        form.ShowDialog(this);
    }

    private void Quit(bool all, bool force)
    {
        Guid[] ids = all ? runtime.ManagedIds() : Selected switch
        {
            Website site when !force => [site.Id],
            LocalLaunch app when !app.IsScript() => [app.Id],
            _ => []
        };
        var names = ids.Where(runtime.Running).Select(id =>
            (Id: id, Name: local.FirstOrDefault(x => x.Id == id)?.Name
            ?? snapshot.Shortcuts.FirstOrDefault(x => x.Id == id)?.DisplayName ?? id.ToString())).ToArray();
        if (names.Length == 0)
            return;
        string caption = force ? Words.T("Force quit these processes?", "强制退出以下进程？")
            : Words.T("Close these processes and their windows?", "关闭以下进程及其窗口？");
        if (!Confirm(caption + Environment.NewLine + Environment.NewLine + string.Join(Environment.NewLine, names.Select(x => x.Name))))
            return;
        var failures = names.Where(x => !runtime.Quit(x.Id, force)).Select(x => x.Name).ToArray();
        if (failures.Length > 0)
            status.Text = Words.T("Could not close ", "无法关闭 ") + string.Join(", ", failures);
        RefreshList();
    }

    private void DuplicateSelected()
    {
        if (Selected is LocalLaunch launch)
        {
            SaveLocal([.. local, launch with { Id = Guid.NewGuid(), Name = launch.Name + Words.T(" copy", " 副本") }]);
        }
        if (Selected is Website site)
        {
            var copy = site with { Id = Guid.NewGuid(), DisplayName = site.DisplayName + Words.T(" copy", " 副本"),
                SortIndex = NextWebsiteIndex(), CreatedAt = Library.Now, UpdatedAt = Library.Now };
            SetSnapshot(snapshot with { Shortcuts = [.. snapshot.Shortcuts, copy], GeneratedAt = Library.Now });
        }
    }

    private double NextWebsiteIndex() => snapshot.Shortcuts.Select(x => x.SortIndex).DefaultIfEmpty(-1).Max() + 1;

    private bool CanReorder => !syncing && search.TextLength == 0 && category.SelectedItem is Filter { Kind: 0 or 1 };

    private void MoveWebsite(int offset)
    {
        if (Selected is not Website site || !CanReorder)
            return;
        var active = snapshot.Shortcuts.Where(x => x.DeletedAt is null).OrderBy(x => x.SortIndex).ToArray();
        int from = Array.FindIndex(active, x => x.Id == site.Id);
        int to = from + offset;
        if (from >= 0 && to >= 0 && to < active.Length)
            ReorderWebsites(site.Id, active[to].Id);
    }

    private void ReorderWebsites(Guid source, Guid destination)
    {
        var active = snapshot.Shortcuts.Where(x => x.DeletedAt is null).OrderBy(x => x.SortIndex).ToList();
        int from = active.FindIndex(x => x.Id == source);
        int to = active.FindIndex(x => x.Id == destination);
        if (from < 0 || to < 0 || from == to)
            return;
        var moved = active[from];
        active.RemoveAt(from);
        active.Insert(to, moved);
        var ordered = active.Select((item, index) => item.SortIndex == index ? item
            : item with { SortIndex = index, UpdatedAt = Library.NextEdit(item.UpdatedAt) });
        SetSnapshot(snapshot with { Shortcuts = [.. ordered, .. snapshot.Shortcuts.Where(x => x.DeletedAt is not null)],
            GeneratedAt = Library.Now });
    }

    private Group? SelectedGroup => category.SelectedItem is Filter { GroupId: Guid id }
        ? snapshot.Groups.FirstOrDefault(x => x.Id == id && x.DeletedAt is null) : null;

    private void EditGroup(bool rename)
    {
        var group = rename ? SelectedGroup : null;
        if (rename && group is null)
            return;
        using var form = new Fields(rename ? Words.T("Rename website group", "重命名网页分组")
            : Words.T("Create website group", "新建网页分组"), 120) { Icon = Icon };
        var field = form.Field(Words.T("Name", "名称"), group?.Name);
        if (form.ShowDialog(this) != DialogResult.OK || Editors.NullIfEmpty(field.Text) is not { } name)
            return;
        var now = Library.Now;
        var edited = group is null
            ? new Group(Guid.NewGuid(), name, snapshot.Groups.Select(x => x.SortIndex).DefaultIfEmpty(-1).Max() + 1, now, now, null)
            : group with { Name = name, UpdatedAt = Library.NextEdit(group.UpdatedAt) };
        SetSnapshot(snapshot with { Groups = [.. snapshot.Groups.Where(x => x.Id != edited.Id), edited], GeneratedAt = now });
    }

    private void DeleteGroup()
    {
        if (SelectedGroup is not { } group || !Confirm(Words.T("Remove this group and keep its website shortcuts?",
            "移除此分组并保留其中的网页快捷方式？")))
            return;
        var time = Library.NextEdit(group.UpdatedAt);
        SetSnapshot(snapshot with
        {
            Groups = snapshot.Groups.Select(x => x.Id == group.Id ? x with { UpdatedAt = time, DeletedAt = time } : x).ToArray(),
            Shortcuts = snapshot.Shortcuts.Select(x => x.GroupID == group.Id && x.DeletedAt is null
                ? x with { GroupID = null, UpdatedAt = Library.NextEdit(x.UpdatedAt) } : x).ToArray(),
            GeneratedAt = Library.Now
        });
    }

    private void EditProfile()
    {
        if (Selected is Website site && ProfileDialog(site) is { } choice)
        {
            var profiles = new Dictionary<Guid, LocalProfile>(settings.Profiles);
            if (choice.Profile is null)
                profiles.Remove(site.Id);
            else
                profiles[site.Id] = choice.Profile;
            SaveSettings(settings with { Profiles = profiles });
            launchWarnings.Remove(site.Id);
            RefreshList();
        }
    }

    private void ListProfiles() => ProfileDialog(null);

    private sealed record ProfileChoice(LocalProfile? Profile);

    private ProfileChoice? ProfileDialog(Website? site)
    {
        using var dialog = new Fields(site is null ? Words.T("Browser accounts", "浏览器账号")
            : Words.T("Local browser profile override", "本机浏览器配置覆盖"), 370);
        var browsers = dialog.Add(Words.T("Browser", "浏览器"), Fields.Choices());
        browsers.DataSource = LaunchService.Browsers.Where(x => x.DataPath is not null).ToArray();
        var choices = dialog.Add(Words.T("Detected profiles", "已发现的配置"), new ListBox { Height = 160 });
        var notice = dialog.Add("", new Label { AutoSize = true });
        var scan = dialog.Add("", new Button { Text = Words.T("Rescan", "重新扫描"), AutoSize = true });
        scan.Click += (_, _) => Load();
        browsers.SelectedIndexChanged += (_, _) => Load();
        var reset = dialog.Add(Words.T("Use website rule", "使用原网页规则"), new CheckBox { Checked = true });
        choices.SelectedIndexChanged += (_, _) => { if (choices.SelectedIndex >= 0) reset.Checked = false; };
        if (site is not null && settings.Profiles.TryGetValue(site.Id, out var profile))
            browsers.SelectedItem = LaunchService.Browsers.FirstOrDefault(x => x.Id == profile.BrowserId);
        Load();
        var configured = site is null ? null : settings.Profiles.GetValueOrDefault(site.Id);
        choices.ClearSelected();
        if (configured is not null)
            choices.SelectedItem = choices.Items.OfType<LaunchService.BrowserProfile>()
                .FirstOrDefault(x => x.Directory == configured.Directory);
        reset.Checked = choices.SelectedItem is null;
        if (site is null)
            reset.Enabled = false;

        if (dialog.ShowDialog(this) != DialogResult.OK || site is null)
            return null;
        if (reset.Checked)
            return new(null);
        return choices.SelectedItem is LaunchService.BrowserProfile selected && browsers.SelectedItem is Browser browser
            ? new(new(browser.Id, selected.Directory)) : null;

        void Load()
        {
            if (browsers.SelectedItem is not Browser selected)
                return;
            try
            {
                choices.DataSource = LaunchService.GetProfiles(selected);
                notice.Text = Words.T("Only account and profile metadata are read.", "仅仅读取账号和浏览器配置元数据。");
            }
            catch (FileNotFoundException)
            {
                choices.DataSource = Array.Empty<LaunchService.BrowserProfile>();
                notice.Text = Words.T("No browser profile was found.", "未发现浏览器配置。");
            }
            catch (Exception error) when (Expected(error))
            {
                choices.DataSource = Array.Empty<LaunchService.BrowserProfile>();
                notice.Text = error.Message;
            }
        }
    }

    private void EditProxies()
    {
        if (DeviceSettingsDialog.EditProxies(this, settings.Proxies) is { } proxies)
        {
            SaveSettings(settings with { Proxies = proxies });
            var ids = proxies.Select(x => x.Id).ToHashSet();
            SaveLocal(local.Select(x => x.ProxyId is Guid id && !ids.Contains(id) ? x with { ProxyId = null } : x).ToArray());
        }
    }

    private void EditSettings()
    {
        if (DeviceSettingsDialog.Choose(this, settings) is not { } updated)
            return;
        if (settings.HotKey != updated.HotKey || settings.HotKeyEnabled != updated.HotKeyEnabled)
        {
            if (registered)
                UnregisterHotKey(Handle, HotKeyId);
            registered = TryRegister(updated);
            if (updated.HotKeyEnabled && !registered)
            {
                registered = TryRegister(settings);
                status.Text = HotKeyStatus(settings, registered);
                throw new InvalidOperationException(Words.T("That global shortcut is unavailable. The original setting was kept.",
                    "该全局快捷键不可用，已保留原设置。"));
            }
        }

        try { SaveSettings(updated); }
        catch
        {
            if (registered)
                UnregisterHotKey(Handle, HotKeyId);
            registered = TryRegister(settings);
            throw;
        }
        status.Text = HotKeyStatus(settings, registered);
        ApplyAppearance();
        RefreshList();
        if (Words.Language != settings.Language)
            MessageBox.Show(this, Words.T("Restart QuickDock to use the new interface language.",
                "重启 QuickDock 后应用新的界面语言。"), "QuickDock");
    }

    private bool TryRegister(DeviceSettings value)
    {
        if (!value.HotKeyEnabled)
            return false;
        var key = (Keys)value.HotKey;
        uint modifier = 0x4000;
        if (key.HasFlag(Keys.Alt)) modifier |= 0x0001;
        if (key.HasFlag(Keys.Control)) modifier |= 0x0002;
        if (key.HasFlag(Keys.Shift)) modifier |= 0x0004;
        return (modifier & 3) != 0 && RegisterHotKey(Handle, HotKeyId, modifier, (uint)(key & Keys.KeyCode));
    }

    private static string HotKeyStatus(DeviceSettings value, bool active)
        => active ? $"{DeviceSettingsDialog.KeysText(value.HotKey)} · {Words.T("Open QuickDock", "唤出 QuickDock")}"
            : value.HotKeyEnabled ? Words.T("Hotkey unavailable. Open QuickDock from the tray.", "快捷键不可用，可从托盘打开。")
            : Words.T("Open QuickDock from the tray.", "从托盘打开 QuickDock。");

    private void SaveSettings(DeviceSettings updated)
    {
        library.WriteSettings(updated);
        settings = updated;
    }

    private void ApplyAppearance()
    {
        bool dark = settings.Theme == "dark" || (settings.Theme == "" &&
            Registry.GetValue(@"HKEY_CURRENT_USER\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize",
                "AppsUseLightTheme", 1) is 0);
        Color background = dark ? Color.FromArgb(32, 34, 38) : SystemColors.Window;
        Color text = dark ? Color.FromArgb(235, 238, 244) : SystemColors.WindowText;
        BackColor = background;
        ForeColor = text;
        list.BackColor = background;
        list.ForeColor = text;
        search.BackColor = background;
        search.ForeColor = text;
        category.BackColor = background;
        category.ForeColor = text;
        actions.BackColor = background;
        actions.ForeColor = text;
        foreach (ToolStripItem item in actions.Items)
            item.ForeColor = text;
        list.Font = new Font(Font.FontFamily, settings.Compact ? 9f : 11f);
    }

    private void ChooseAppIcon()
    {
        using var picker = new OpenFileDialog { Filter = Words.T("Windows icon|*.ico", "Windows 图标|*.ico") };
        if (picker.ShowDialog(this) != DialogResult.OK)
            return;
        var bytes = Library.ReadBytes(picker.FileName);
        if (bytes.Length > 16 * 1024 * 1024)
            throw new InvalidDataException("The icon exceeds 16 MiB.");
        using var stream = new MemoryStream(bytes);
        using var icon = new Icon(stream);
        Library.AtomicWrite(library.CustomIconPath, bytes);
        LoadAppIcon();
    }

    private void ResetAppIcon()
    {
        if (File.Exists(library.CustomIconPath))
            File.Delete(library.CustomIconPath);
        LoadAppIcon();
    }

    private void LoadAppIcon()
    {
        var previous = customIcon;
        try
        {
            customIcon = File.Exists(library.CustomIconPath) ? new Icon(library.CustomIconPath)
                : Icon.ExtractAssociatedIcon(Application.ExecutablePath);
        }
        catch (Exception error) when (Expected(error))
        {
            customIcon = Icon.ExtractAssociatedIcon(Application.ExecutablePath);
        }
        Icon = tray.Icon = customIcon;
        previous?.Dispose();
    }

    private void ShowAbout() => MessageBox.Show(this,
        Words.T("QuickDock for Windows · v1\n\nBrowser matching reads local profile names and email only. Website icon fetching does not use browser credentials. Windows backups can include local launch paths and custom environment values.",
            "QuickDock Windows 正式版 1\n\n浏览器匹配仅读取本机配置名称和邮箱。获取网站图标时不使用浏览器凭据。Windows 本机备份可能含启动路径和自定义环境变量。"),
        "QuickDock");

    private void AddRowImage(string key, Bitmap image)
    {
        try
        {
            rowIcons.Images.Add(key, image);
            rowImageSources.Add(image);
        }
        catch
        {
            image.Dispose();
            throw;
        }
    }

    private void ClearRowIcons()
    {
        rowIcons.Images.Clear();
        foreach (var source in rowImageSources)
            source.Dispose();
        rowImageSources.Clear();
    }

    private string DefaultRowIcon(string target)
    {
        string key = "type:" + target;
        if (!rowIcons.Images.ContainsKey(key))
        {
            Icon? icon = null;
            try
            {
                if (Path.IsPathFullyQualified(target) && File.Exists(target))
                    icon = Icon.ExtractAssociatedIcon(target);
                AddRowImage(key, (icon ?? (target == "website" ? SystemIcons.Information : SystemIcons.Application)).ToBitmap());
            }
            catch (Exception error) when (Expected(error))
            {
                AddRowImage(key, SystemIcons.Application.ToBitmap());
            }
            finally { icon?.Dispose(); }
        }
        return key;
    }

    private string? GetImageKey(string id, byte[] bytes)
    {
        if (rowIcons.Images.ContainsKey(id))
            return id;
        try
        {
            using var stream = new MemoryStream(bytes);
            using var image = Image.FromStream(stream);
            AddRowImage(id, new Bitmap(image, rowIcons.ImageSize));
            return id;
        }
        catch (Exception error) when (error is ArgumentException or ExternalException)
        { return null; }
    }

    private void PickWebsiteIcon()
    {
        if (Selected is not Website web)
            return;
        using var picker = new OpenFileDialog { Filter = Words.T("Image|*.png;*.jpg;*.jpeg;*.ico", "图片|*.png;*.jpg;*.jpeg;*.ico") };
        if (picker.ShowDialog(this) == DialogResult.OK)
            SetSnapshot(WebsiteIcons.Assign(snapshot, web, WebsiteIcons.Normalize(Library.ReadBytes(picker.FileName)), null));
    }

    private Task FetchWebsiteIcon() => Selected is Website web ? FetchWebsiteIcon(web, true) : Task.CompletedTask;

    private async Task FetchWebsiteIcon(Website web, bool userRequested)
    {
        if (syncing)
            return;
        try
        {
            var (data, source) = await WebsiteIcons.Fetch(web.NormalizedURLString);
            if (!IsDisposed && !syncing && snapshot.Shortcuts.FirstOrDefault(x => x.Id == web.Id && x.DeletedAt is null
                && x.NormalizedURLString == web.NormalizedURLString && x.UpdatedAt == web.UpdatedAt) is { } latest)
                SetSnapshot(WebsiteIcons.Assign(snapshot, latest, data, source));
        }
        catch (Exception error) when (Expected(error))
        {
            if (!IsDisposed && userRequested)
                Report(error);
        }
    }

    private void ResetWebsiteIcon()
    {
        if (Selected is Website web)
            SetSnapshot(WebsiteIcons.Assign(snapshot, web, null, null));
    }
}
