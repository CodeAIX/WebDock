using System.ComponentModel;
using System.Runtime.InteropServices;
using QuickDock.Core;

namespace QuickDock;

internal sealed partial class Launcher : Form
{
    private const int HotKeyId = 41;
    private const int WmHotKey = 0x0312;
    private readonly Library library;
    private readonly NotifyIcon tray;
    private readonly TextBox search = new() { Dock = DockStyle.Fill };
    private readonly ComboBox category = Fields.Choices();
    private readonly ListView list = new()
    {
        Dock = DockStyle.Fill, View = View.Details, FullRowSelect = true, MultiSelect = false,
        HideSelection = false, HeaderStyle = ColumnHeaderStyle.Nonclickable
    };
    private readonly ToolStripStatusLabel status = new() { Spring = true, TextAlign = ContentAlignment.MiddleLeft };
    private readonly ToolStrip actions = new() { GripStyle = ToolStripGripStyle.Hidden, Padding = new Padding(0, 4, 0, 4) };
    private readonly LaunchRuntime runtime;
    private readonly System.Windows.Forms.Timer activityTimer = new() { Interval = 1250 };
    private readonly System.Windows.Forms.Timer automaticSync = new() { Interval = 45000 };
    private readonly Dictionary<Guid, LaunchRuntime.ScriptResult> scriptResults = [];
    private readonly HashSet<Guid> runningScripts = [];
    private readonly Dictionary<Guid, string> launchWarnings = [];
    private readonly ImageList rowIcons = new() { ColorDepth = ColorDepth.Depth32Bit, ImageSize = new Size(20, 20) };
    private readonly List<Bitmap> rowImageSources = [];
    private Icon? customIcon;
    private Snapshot snapshot;
    private DeviceSettings settings;
    private LocalLaunch[] local;
    private bool exiting;
    private bool resourcesDisposed;
    private bool syncing;
    private bool registered;

    private sealed record Filter(string Name, int Kind, Guid? GroupId = null)
    {
        public override string ToString() => Name;
    }

    internal Launcher(Library library)
    {
        this.library = library;
        snapshot = library.Read();
        settings = library.ReadSettings();
        runtime = new LaunchRuntime(library.Root);
        local = library.ReadLocal();
        Text = "QuickDock";
        Icon = Icon.ExtractAssociatedIcon(Application.ExecutablePath);
        StartPosition = FormStartPosition.CenterScreen;
        ClientSize = new Size(830, 530);
        MinimumSize = new Size(670, 410);
        AutoScaleMode = AutoScaleMode.Dpi;
        KeyPreview = true;
        Font = new Font("Segoe UI", 10);
        BackColor = SystemColors.Window;
        Padding = new Padding(18, 10, 18, 10);

        var heading = new Label
        {
            Text = "QuickDock", Font = new Font(Font.FontFamily, 21, FontStyle.Bold),
            Dock = DockStyle.Top, Height = 55, TextAlign = ContentAlignment.MiddleLeft
        };
        var filters = new TableLayoutPanel { ColumnCount = 2, Dock = DockStyle.Top, Height = 42, Padding = new Padding(0, 6, 0, 6) };
        filters.ColumnStyles.Add(new ColumnStyle(SizeType.Absolute, 206));
        filters.ColumnStyles.Add(new ColumnStyle(SizeType.Percent, 100));
        category.Dock = DockStyle.Fill;
        category.AccessibleName = Words.T("Filter library", "筛选资料库");
        search.PlaceholderText = Words.T("Search shortcuts", "搜索快捷方式");
        search.AccessibleName = search.PlaceholderText;
        filters.Controls.Add(category, 0, 0);
        filters.Controls.Add(search, 1, 0);

        list.Columns.Add(Words.T("Name", "名称"), 243);
        list.Columns.Add(Words.T("Type", "类型"), 95);
        list.Columns.Add(Words.T("Destination", "目标"), 380);
        list.Columns.Add(Words.T("Group", "分组"), 105);
        list.Columns.Add(Words.T("Status", "状态"), 100);
        list.SmallImageList = rowIcons;
        list.ShowItemToolTips = true;
        list.AccessibleName = Words.T("QuickDock shortcuts", "QuickDock 快捷方式");
        list.DoubleClick += (_, _) => Run(OpenSelected);
        list.AllowDrop = true;
        list.ItemDrag += (_, e) =>
        {
            if (CanReorder && e.Item is ListViewItem { Tag: Website site })
                list.DoDragDrop(site.Id.ToString(), DragDropEffects.Move);
        };
        list.DragOver += (sender, e) => e.Effect = CanReorder && e.Data?.GetData(typeof(string)) is string text
            && Guid.TryParse(text, out _) ? DragDropEffects.Move : DragDropEffects.None;
        list.DragDrop += (_, e) => Run(() =>
        {
            var point = list.PointToClient(new Point(e.X, e.Y));
            if (CanReorder && e.Data?.GetData(typeof(string)) is string text && Guid.TryParse(text, out Guid source)
                && list.GetItemAt(point.X, point.Y)?.Tag is Website destination)
                ReorderWebsites(source, destination.Id);
        });
        var listMenu = new ContextMenuStrip();
        listMenu.Items.Add(Item(Words.T("Open", "打开"), OpenSelected));
        listMenu.Items.Add(Item(Words.T("Edit", "编辑"), EditSelected));
        listMenu.Items.Add(Item(Words.T("Delete", "删除"), DeleteSelected));
        listMenu.Items.Add(Item(Words.T("Duplicate", "复制"), DuplicateSelected));
        listMenu.Items.Add(Item(Words.T("Move website up", "网页上移"), () => MoveWebsite(-1)));
        listMenu.Items.Add(Item(Words.T("Move website down", "网页下移"), () => MoveWebsite(1)));
        listMenu.Items.Add(Item(Words.T("Local browser profile…", "本机浏览器配置…"), EditProfile));
        var icons = new ToolStripMenuItem(Words.T("Website icon", "网页图标"));
        icons.DropDownItems.Add(Item(Words.T("Choose image…", "选择图片…"), PickWebsiteIcon));
        var fetch = new ToolStripMenuItem(Words.T("Fetch website icon", "获取网站图标"));
        fetch.Click += async (_, _) => await FetchWebsiteIcon();
        icons.DropDownItems.Add(fetch);
        icons.DropDownItems.Add(Item(Words.T("Reset website icon", "恢复默认网页图标"), ResetWebsiteIcon));
        listMenu.Items.Add(icons);
        listMenu.Items.Add(Item(Words.T("Last script run…", "上次脚本运行…"), ShowScriptOutput));
        listMenu.Items.Add(Item(Words.T("Quit process…", "退出进程…"), () => Quit(false, false)));
        listMenu.Items.Add(Item(Words.T("Force quit process…", "强制退出进程…"), () => Quit(false, true)));
        list.ContextMenuStrip = listMenu;

        var add = new ToolStripDropDownButton(Words.T("+ New", "+ 新建"));
        add.DropDownItems.Add(Item(Words.T("Website", "网页"), () => EditWebsite(null)));
        add.DropDownItems.Add(Item(Words.T("Application", "应用"), () => EditLocal(null, false)));
        add.DropDownItems.Add(Item(Words.T("Script", "脚本"), () => EditLocal(null, true)));
        add.DropDownItems.Add(Item(Words.T("Group", "分组"), () => EditGroup(false)));
        add.DropDownItems.Add(Item(Words.T("Rename selected group…", "重命名所选分组…"), () => EditGroup(true)));
        add.DropDownItems.Add(Item(Words.T("Delete selected group…", "删除所选分组…"), DeleteGroup));
        var backup = new ToolStripDropDownButton(Words.T("Backup", "备份"));
        backup.DropDownItems.Add(Item(Words.T("Import and merge…", "导入并合并…"), () => Import(false)));
        backup.DropDownItems.Add(Item(Words.T("Import and replace websites…", "导入并替换网页规则…"), () => Import(true)));
        backup.DropDownItems.Add(Item(Words.T("Export websites…", "导出网页规则…"), Export));
        backup.DropDownItems.Add(Item(Words.T("Create local backup…", "创建本机完整备份…"), BackupDevice));
        backup.DropDownItems.Add(Item(Words.T("Restore local backup…", "恢复本机备份…"), RestoreDevice));
        var sync = new ToolStripDropDownButton(Words.T("Sync", "同步"));
        sync.DropDownItems.Add(Item(Words.T("Sync with folder…", "通过文件夹同步…"), SyncFolder));
        var webDav = new ToolStripMenuItem(Words.T("Sync with WebDAV…", "通过 WebDAV 同步…"));
        webDav.Click += async (_, _) => await SyncWebDav();
        sync.DropDownItems.Add(webDav);
        var syncNow = new ToolStripMenuItem(Words.T("Sync now", "立即同步"));
        syncNow.Click += async (_, _) => await SyncCurrent(false);
        sync.DropDownItems.Add(syncNow);
        var preferences = new ToolStripDropDownButton(Words.T("Settings", "设置"));
        preferences.DropDownItems.Add(Item(Words.T("General…", "通用…"), EditSettings));
        preferences.DropDownItems.Add(Item(Words.T("Browser accounts…", "浏览器账号…"), ListProfiles));
        preferences.DropDownItems.Add(Item(Words.T("Proxy presets…", "代理预设…"), EditProxies));
        preferences.DropDownItems.Add(Item(Words.T("Change QuickDock icon…", "更换 QuickDock 图标…"), ChooseAppIcon));
        preferences.DropDownItems.Add(Item(Words.T("Reset QuickDock icon", "恢复默认 QuickDock 图标"), ResetAppIcon));
        preferences.DropDownItems.Add(Item(Words.T("About and privacy…", "关于与隐私…"), ShowAbout));
        var stop = new ToolStripDropDownButton(Words.T("Quit", "退出进程"));
        stop.DropDownItems.Add(Item(Words.T("Quit managed apps…", "退出受管应用…"), () => Quit(true, false)));
        stop.DropDownItems.Add(Item(Words.T("Force quit managed apps…", "强制退出受管应用…"), () => Quit(true, true)));

        actions.Items.AddRange([add, Button(Words.T("Open", "打开"), OpenSelected),
            Button(Words.T("Edit", "编辑"), EditSelected), Button(Words.T("Delete", "删除"), DeleteSelected),
            new ToolStripSeparator(), stop, backup, sync, preferences]);
        var footer = new StatusStrip { SizingGrip = false };
        footer.Items.Add(status);
        Controls.Add(list);
        Controls.Add(filters);
        Controls.Add(actions);
        Controls.Add(heading);
        Controls.Add(footer);

        var trayMenu = new ContextMenuStrip();
        trayMenu.Items.Add(Item(Words.T("Open QuickDock", "打开 QuickDock"), Reveal));
        trayMenu.Items.Add(Item(Words.T("Exit", "退出"), () =>
        {
            if (syncing)
                return;
            exiting = true;
            Close();
        }));
        tray = new NotifyIcon { Icon = Icon, Visible = true, Text = "QuickDock", ContextMenuStrip = trayMenu };
        tray.MouseClick += (_, e) => { if (e.Button == MouseButtons.Left) Reveal(); };
        search.TextChanged += (_, _) => RefreshList();
        category.SelectedIndexChanged += (_, _) => RefreshList();
        ReloadFilters();
        ApplyAppearance();
        LoadAppIcon();
        activityTimer.Tick += (_, _) => Run(() => { if (runtime.Prune()) RefreshList(); });
        activityTimer.Start();
        automaticSync.Tick += async (_, _) => await SyncCurrent(true);
        automaticSync.Start();
        Shown += async (_, _) =>
        {
            TryAutomaticBackup();
            await SyncCurrent(true);
        };
    }

    internal void Reveal()
    {
        if (!Visible)
            Show();
        WindowState = FormWindowState.Normal;
        Activate();
        if (!syncing)
        {
            search.Focus();
            search.SelectAll();
        }
    }

    protected override void OnHandleCreated(EventArgs e)
    {
        base.OnHandleCreated(e);
        registered = TryRegister(settings);
        status.Text = HotKeyStatus(settings, registered);
    }

    protected override void OnHandleDestroyed(EventArgs e)
    {
        if (registered)
            UnregisterHotKey(Handle, HotKeyId);
        registered = false;
        base.OnHandleDestroyed(e);
    }

    protected override void WndProc(ref Message m)
    {
        if (m.Msg == WmHotKey && m.WParam == HotKeyId)
            Reveal();
        base.WndProc(ref m);
    }

    protected override bool ProcessCmdKey(ref Message msg, Keys keyData)
    {
        if (syncing)
            return base.ProcessCmdKey(ref msg, keyData);

        switch (keyData)
        {
            case Keys.Control | Keys.F:
                search.Focus();
                search.SelectAll();
                return true;
            case Keys.Control | Keys.Oemcomma:
                Run(EditSettings);
                return true;
            case Keys.Control | Keys.N:
                Run(() => EditWebsite(null));
                return true;
            case Keys.Enter when search.Focused || list.Focused:
                Run(OpenSelected);
                return true;
            case Keys.Down when search.Focused && list.Items.Count > 0:
                list.Focus();
                return true;
            case Keys.Escape:
                Hide();
                return true;
            default:
                return base.ProcessCmdKey(ref msg, keyData);
        }
    }

    protected override void OnFormClosing(FormClosingEventArgs e)
    {
        if (!exiting && e.CloseReason == CloseReason.UserClosing)
        {
            e.Cancel = true;
            Hide();
        }
        base.OnFormClosing(e);
    }

    protected override void Dispose(bool disposing)
    {
        if (disposing && tray is not null && !resourcesDisposed)
        {
            resourcesDisposed = true;
            activityTimer.Dispose();
            automaticSync.Dispose();
            runtime.Dispose();
            ClearRowIcons();
            rowIcons.Dispose();
            customIcon?.Dispose();
            tray.Visible = false;
            tray.ContextMenuStrip?.Dispose();
            tray.Dispose();
            list.ContextMenuStrip?.Dispose();
        }
        base.Dispose(disposing);
    }

    private ToolStripMenuItem Item(string name, Action handler)
    {
        var item = new ToolStripMenuItem(name);
        item.Click += (_, _) => Run(handler);
        return item;
    }

    private ToolStripButton Button(string name, Action handler)
    {
        var button = new ToolStripButton(name);
        button.Click += (_, _) => Run(handler);
        return button;
    }

    private void Run(Action handler)
    {
        if (syncing)
            return;
        try { handler(); }
        catch (Exception error) when (Expected(error)) { Report(error); }
    }

    private static bool Expected(Exception error) => error is IOException or ArgumentException
        or UnauthorizedAccessException or InvalidDataException or InvalidOperationException or Win32Exception or HttpRequestException
        or OperationCanceledException or System.Text.Json.JsonException or COMException
        or System.Runtime.InteropServices.ExternalException;

    private void Report(Exception error) => MessageBox.Show(this, error.Message, "QuickDock",
        MessageBoxButtons.OK, MessageBoxIcon.Warning);

    private static bool IsScript(LocalLaunch item) => item.IsScript();

    private object? Selected => list.SelectedItems.Count > 0 ? list.SelectedItems[0].Tag : null;

    private void ReloadFilters()
    {
        var selected = category.SelectedItem as Filter;
        var filters = new List<Filter>
        {
            new(Words.T("All shortcuts", "所有快捷方式"), 0),
            new(Words.T("Websites", "网页"), 1),
            new(Words.T("Applications", "应用"), 2),
            new(Words.T("Scripts", "脚本"), 3)
        };
        filters.AddRange(snapshot.Groups.Where(x => x.DeletedAt is null).OrderBy(x => x.SortIndex)
            .Select(x => new Filter(x.Name, 4, x.Id)));
        category.DataSource = filters;
        category.SelectedItem = filters.FirstOrDefault(x => x.Kind == selected?.Kind && x.GroupId == selected?.GroupId)
            ?? filters[0];
        RefreshList();
    }

    private void RefreshList()
    {
        Guid? selected = Selected switch { Website site => site.Id, LocalLaunch launch => launch.Id, _ => null };
        var filter = category.SelectedItem as Filter ?? new("", 0);
        string term = search.Text.Trim();
        bool Matches(params string?[] values) => values.Any(x => x?.Contains(term, StringComparison.CurrentCultureIgnoreCase) == true);
        var groups = snapshot.Groups.Where(x => x.DeletedAt is null).ToDictionary(x => x.Id, x => x.Name);
        list.BeginUpdate();
        try
        {
            list.Items.Clear();
            if (filter.Kind is 0 or 1 or 4)
            {
                foreach (var site in snapshot.Shortcuts.Where(x => x.DeletedAt is null).OrderBy(x => x.SortIndex))
                {
                    if (filter.Kind == 4 && site.GroupID != filter.GroupId)
                        continue;
                    var group = groups.GetValueOrDefault(site.GroupID ?? Guid.Empty);
                    var browser = LaunchService.Browsers.FirstOrDefault(x => x.Id == site.PreferredBrowserFamilyRaw)?.Name
                        ?? site.PreferredBrowserFamilyRaw;
                    if (!Matches(site.DisplayName, site.NormalizedURLString, group, browser, site.TargetAccountEmail))
                        continue;
                    string? caption = settings.Captions switch
                    {
                        "off" => null,
                        "domain" => new Uri(site.NormalizedURLString).Host,
                        _ => site.TargetAccountEmail?.Split('@')[0]
                    };
                    string detail = settings.Captions == "off" ? "" :
                        string.Join("  ·  ", new[] { caption, browser }.Where(x => !string.IsNullOrEmpty(x)));
                    AddRow(site, site.Id, site.DisplayName, Words.T("Website", "网页"), detail, group);
                    if (site.IconAssetID is { } iconId && snapshot.IconAssets?.TryGetValue(iconId, out var image) == true
                        && GetImageKey(iconId, image) is { } key)
                        list.Items[^1].ImageKey = key;
                    else
                        list.Items[^1].ImageKey = DefaultRowIcon("website");
                    list.Items[^1].ToolTipText = site.NormalizedURLString + (site.TargetAccountEmail is null ? "" : "\n" + site.TargetAccountEmail);
                    if (launchWarnings.TryGetValue(site.Id, out string? warning))
                        list.Items[^1].ToolTipText += "\n" + warning;
                }
            }

            if (filter.Kind is 0 or 2 or 3)
            {
                foreach (var entry in local.OrderBy(x => x.Name, StringComparer.CurrentCultureIgnoreCase))
                {
                    bool script = IsScript(entry);
                    if ((filter.Kind == 2 && script) || (filter.Kind == 3 && !script) || !Matches(entry.Name, entry.Path, entry.InstalledAppId))
                        continue;
                    var detail = string.Join("  ·  ", new[] { entry.InstalledAppId ?? entry.Path, entry.TimeZone,
                        entry.ProxyId is not null ? "VPN" : null }.Where(x => !string.IsNullOrEmpty(x)));
                    AddRow(entry, entry.Id, entry.Name, script ? Words.T("Script", "脚本") : Words.T("App", "应用"), detail, null);
                    list.Items[^1].ToolTipText = detail;
                    list.Items[^1].ImageKey = DefaultRowIcon(script ? "script" : entry.Path);
                }
            }

            if (list.SelectedItems.Count == 0 && list.Items.Count > 0)
            {
                list.Items[0].Selected = true;
                list.Items[0].Focused = true;
            }
        }
        finally { list.EndUpdate(); }

        void AddRow(object data, Guid id, string name, string type, string detail, string? group)
        {
            bool running = runtime.Running(id) || runningScripts.Contains(id);
            string badge = !settings.Badges ? "" : running ? "● " + Words.T("Running", "运行中")
                : launchWarnings.ContainsKey(id) ? Words.T("Check", "注意")
                : scriptResults.TryGetValue(id, out var result) ? $"Exit {result.ExitCode}" : "";
            var row = new ListViewItem([name, type, detail, group ?? "", badge]) { Tag = data };
            if (settings.Badges && running)
            {
                row.UseItemStyleForSubItems = false;
                row.SubItems[4].ForeColor = Color.ForestGreen;
            }
            list.Items.Add(row);
            if (id == selected)
            {
                row.Selected = true;
                row.Focused = true;
            }
        }
    }

    private void OpenSelected()
    {
        switch (Selected)
        {
            case Website site:
                var warning = LaunchService.Open(site, settings.Profiles.GetValueOrDefault(site.Id), out var browser);
                runtime.TrackUnmanaged(site.Id, browser);
                if (warning is null)
                    launchWarnings.Remove(site.Id);
                else
                    launchWarnings[site.Id] = warning;
                status.Text = warning ?? Words.T("Opened ", "已打开 ") + site.DisplayName;
                RefreshList();
                break;
            case LocalLaunch launch when launch.IsScript():
                _ = RunScript(launch);
                break;
            case LocalLaunch launch:
                LaunchApp(launch);
                break;
        }
    }

    private void EditSelected()
    {
        switch (Selected)
        {
            case Website site: EditWebsite(site); break;
            case LocalLaunch launch: EditLocal(launch, IsScript(launch)); break;
        }
    }

    private void EditWebsite(Website? previous)
    {
        double order = snapshot.Shortcuts.Select(x => x.SortIndex).DefaultIfEmpty(-1).Max() + 1;
        if (Editors.Website(this, previous, snapshot.Groups, order) is not { } site)
            return;
        SetSnapshot(snapshot with
        {
            Shortcuts = [.. snapshot.Shortcuts.Where(x => x.Id != site.Id), site],
            GeneratedAt = Library.Now
        });
        if (previous is null)
            _ = FetchWebsiteIcon(site, false);
    }

    private void EditLocal(LocalLaunch? previous, bool script)
    {
        if (Editors.Local(this, previous, script, settings.Proxies, local) is not { } edited)
            return;
        SaveLocal([.. local.Where(x => x.Id != edited.Id), edited]);
    }

    private void DeleteSelected()
    {
        if (Selected is not { } target || !Confirm(Words.T("Delete this shortcut?", "删除此快捷方式？")))
            return;
        if (target is LocalLaunch launch)
        {
            SaveLocal(local.Where(x => x.Id != launch.Id).ToArray());
            return;
        }
        var site = (Website)target;
        var now = Library.NextEdit(site.UpdatedAt);
        SetSnapshot((snapshot with
        {
            Shortcuts = snapshot.Shortcuts.Select(x => x.Id == site.Id ? x with { UpdatedAt = now, DeletedAt = now } : x).ToArray(),
            GeneratedAt = Library.Now
        }).WithReferencedIcons());
    }

    private void SaveLocal(LocalLaunch[] records)
    {
        library.WriteLocal(records);
        local = records;
        RefreshList();
        TryAutomaticBackup();
    }

    private void SetSnapshot(Snapshot updated)
    {
        library.Write(updated);
        snapshot = updated;
        ClearRowIcons();
        ReloadFilters();
        TryAutomaticBackup();
    }

    private void Import(bool replace)
    {
        using var picker = new OpenFileDialog { Filter = BackupFilter };
        if (picker.ShowDialog(this) != DialogResult.OK)
            return;
        var imported = Library.Import(picker.FileName);
        if (replace && !Confirm(Words.T("Replace the current website library with this backup?",
            "使用这份备份替换当前网页资料库？")))
            return;
        library.SaveSafetyCopy(snapshot);
        SetSnapshot(replace ? imported : snapshot.Merge(imported));
        status.Text = Words.T("Website backup imported.", "已导入网页备份。");
    }

    private void Export()
    {
        using var picker = new SaveFileDialog { Filter = BackupFilter, FileName = "QuickDock.webdockbackup" };
        if (picker.ShowDialog(this) != DialogResult.OK)
            return;
        Library.Export(picker.FileName, snapshot);
        status.Text = Words.T("Website backup exported.", "已导出网页备份。");
    }

    private static string BackupFilter => Words.T("QuickDock backup|*.webdockbackup", "QuickDock 备份|*.webdockbackup");

    private bool Confirm(string message) => MessageBox.Show(this, message, "QuickDock",
        MessageBoxButtons.YesNo, MessageBoxIcon.Question, MessageBoxDefaultButton.Button2) == DialogResult.Yes;

    [LibraryImport("user32.dll", SetLastError = true)]
    [return: MarshalAs(UnmanagedType.Bool)]
    private static partial bool RegisterHotKey(nint window, int id, uint modifiers, uint key);

    [LibraryImport("user32.dll", SetLastError = true)]
    [return: MarshalAs(UnmanagedType.Bool)]
    private static partial bool UnregisterHotKey(nint window, int id);
}
