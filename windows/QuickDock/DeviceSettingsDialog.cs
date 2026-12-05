using QuickDock.Core;

namespace QuickDock;

internal static class DeviceSettingsDialog
{
    private sealed record Choice(string Id, string Name)
    {
        public override string ToString() => Name;
    }

    internal static DeviceSettings? Choose(Form owner, DeviceSettings settings)
    {
        using var dialog = new Fields(Words.T("QuickDock settings", "QuickDock 设置"), 490) { Icon = owner.Icon };
        var language = Select(dialog, Words.T("Interface language", "界面语言"), settings.Language,
            new("", Words.T("System", "跟随系统")), new("en", "English"), new("zh", "简体中文"));
        var theme = Select(dialog, Words.T("Appearance", "外观"), settings.Theme,
            new("", Words.T("System", "跟随系统")), new("light", Words.T("Light", "浅色")), new("dark", Words.T("Dark", "深色")));
        var captions = Select(dialog, Words.T("Website captions", "网页副标题"), settings.Captions,
            new("account", Words.T("Account and browser", "账号和浏览器")),
            new("domain", Words.T("Domain and browser", "域名和浏览器")), new("off", Words.T("Hidden", "隐藏")));
        var compact = dialog.Add(Words.T("Compact rows", "紧凑列表"), new CheckBox { Checked = settings.Compact });
        var badges = dialog.Add(Words.T("Status badges", "显示状态标记"), new CheckBox { Checked = settings.Badges });
        var enabled = dialog.Add(Words.T("Global hotkey", "全局快捷键"), new CheckBox { Checked = settings.HotKeyEnabled });
        int captured = settings.HotKey;
        var key = dialog.Add(Words.T("Shortcut", "快捷键"), new TextBox
            { ReadOnly = true, Text = KeysText(captured), ShortcutsEnabled = false });
        key.KeyDown += (_, args) =>
        {
            if (args.KeyCode is Keys.Escape or Keys.Tab)
                return;
            args.SuppressKeyPress = true;
            if ((args.Control || args.Alt) && args.KeyCode is not (Keys.ControlKey or Keys.Menu or Keys.ShiftKey or Keys.None))
            {
                captured = (int)args.KeyData;
                key.Text = KeysText(captured);
            }
        };
        var reset = dialog.Add("", new Button { AutoSize = true, Text = Words.T("Restore default hotkey", "恢复默认快捷键") });
        reset.Click += (_, _) =>
        {
            captured = DeviceSettings.Default.HotKey;
            key.Text = KeysText(captured);
        };
        var auto = dialog.Add(Words.T("Automatic sync", "自动同步"), new CheckBox { Checked = settings.AutoSync });
        var off = dialog.Add("", new CheckBox { AutoSize = true, Text = Words.T("Disconnect current sync provider", "断开当前同步连接") });
        if (dialog.ShowDialog(owner) != DialogResult.OK)
            return null;

        return settings with
        {
            Language = Id(language),
            Theme = Id(theme),
            Captions = Id(captions),
            Compact = compact.Checked,
            Badges = badges.Checked,
            HotKeyEnabled = enabled.Checked,
            HotKey = captured,
            AutoSync = auto.Checked,
            SyncProvider = off.Checked ? "" : settings.SyncProvider
        };
    }

    internal static ProxyPreset[]? EditProxies(Form owner, ProxyPreset[] current)
    {
        using var dialog = new Fields(Words.T("Reusable proxy presets", "可复用代理预设"), 355) { Icon = owner.Icon };
        var presets = current.ToList();
        var list = dialog.Add(Words.T("Presets", "预设"), new ListBox { Height = 173, DisplayMember = "Name" });
        void Reload() => list.DataSource = presets.OrderBy(x => x.Name).ToArray();
        var actions = new FlowLayoutPanel { Height = 37 };
        var add = new Button { Text = Words.T("Add", "新建"), AutoSize = true };
        var edit = new Button { Text = Words.T("Edit", "编辑"), AutoSize = true };
        var delete = new Button { Text = Words.T("Remove", "删除"), AutoSize = true };
        actions.Controls.AddRange([add, edit, delete]);
        dialog.Add("", actions);
        add.Click += (_, _) =>
        {
            if (Proxy(dialog, null) is { } item) { presets.Add(item); Reload(); }
        };
        edit.Click += (_, _) =>
        {
            if (list.SelectedItem is ProxyPreset selected && Proxy(dialog, selected) is { } item)
            { presets[presets.IndexOf(selected)] = item; Reload(); }
        };
        delete.Click += (_, _) =>
        {
            if (list.SelectedItem is ProxyPreset selected && MessageBox.Show(dialog,
                Words.T("Remove this proxy from all launch profiles?", "从所有启动配置移除此代理？"),
                "QuickDock", MessageBoxButtons.YesNo, MessageBoxIcon.Question, MessageBoxDefaultButton.Button2) == DialogResult.Yes)
            { presets.Remove(selected); Reload(); }
        };
        Reload();
        return dialog.ShowDialog(owner) == DialogResult.OK ? presets.ToArray() : null;
    }

    private static ProxyPreset? Proxy(Form owner, ProxyPreset? previous)
    {
        using var dialog = new Fields(Words.T("Proxy preset", "代理预设"), 290);
        var name = dialog.Field(Words.T("Name", "名称"), previous?.Name);
        var endpoint = dialog.Field(Words.T("Proxy endpoint", "代理地址"), previous?.Endpoint);
        endpoint.PlaceholderText = "http://127.0.0.1:7890";
        var bypass = dialog.Field(Words.T("Bypass hosts", "绕过地址"), previous?.Bypass ?? "localhost,127.0.0.1,::1");
        var method = Select(dialog, Words.T("Method", "应用方式"), previous?.BrowserFlags == true ? "args" : "env",
            new("env", Words.T("Environment variables", "环境变量")),
            new("args", Words.T("Chromium arguments", "Chromium 参数")));
        dialog.FormClosing += (_, e) =>
        {
            if (dialog.DialogResult == DialogResult.OK && (name.Text.Trim().Length == 0 || !ProxyPreset.ValidEndpoint(endpoint.Text.Trim())))
            {
                e.Cancel = true;
                MessageBox.Show(dialog, Words.T("Enter a name and an HTTP(S) or SOCKS URL without credentials.",
                    "请输入名称和不含账号密码的 HTTP(S) 或 SOCKS 地址。"), "QuickDock");
            }
        };
        return dialog.ShowDialog(owner) == DialogResult.OK
            ? new(previous?.Id ?? Guid.NewGuid(), name.Text.Trim(), endpoint.Text.Trim(), bypass.Text, Id(method) == "args")
            : null;
    }

    private static ComboBox Select(Fields form, string label, string value, params Choice[] choices)
    {
        var box = form.Add(label, Fields.Choices());
        box.DataSource = choices;
        box.SelectedItem = choices.FirstOrDefault(x => x.Id == value) ?? choices[0];
        return box;
    }

    private static string Id(ComboBox box) => ((Choice)box.SelectedItem!).Id;
    internal static string KeysText(int value) => new KeysConverter().ConvertToString((Keys)value) ?? "";
}
