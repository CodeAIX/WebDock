using QuickDock.Core;

namespace QuickDock;

internal static class Words
{
    internal static string Language { get; set; } = "";
    internal static string T(string english, string chinese) =>
        (Language == "zh" || (Language.Length == 0
            && System.Globalization.CultureInfo.CurrentUICulture.TwoLetterISOLanguageName == "zh")) ? chinese : english;
}

internal sealed class Fields : Form
{
    private readonly TableLayoutPanel rows = new() { ColumnCount = 2, Dock = DockStyle.Fill, AutoScroll = true };

    internal Fields(string title, int height = 380)
    {
        Text = title;
        StartPosition = FormStartPosition.CenterParent;
        ClientSize = new Size(610, height);
        MinimumSize = new Size(520, Math.Min(height, 300));
        MinimizeBox = false;
        ShowInTaskbar = false;
        Padding = new Padding(18);
        AutoScaleMode = AutoScaleMode.Dpi;
        rows.ColumnStyles.Add(new ColumnStyle(SizeType.Absolute, 136));
        rows.ColumnStyles.Add(new ColumnStyle(SizeType.Percent, 100));
        var footer = new FlowLayoutPanel { Dock = DockStyle.Bottom, Height = 42, FlowDirection = FlowDirection.RightToLeft };
        var ok = new Button { Text = Words.T("OK", "确定"), DialogResult = DialogResult.OK, AutoSize = true };
        var cancel = new Button { Text = Words.T("Cancel", "取消"), DialogResult = DialogResult.Cancel, AutoSize = true };
        footer.Controls.AddRange([ok, cancel]);
        Controls.Add(rows);
        Controls.Add(footer);
        AcceptButton = ok;
        CancelButton = cancel;
    }

    internal T Add<T>(string title, T control) where T : Control
    {
        int row = rows.RowCount++;
        rows.RowStyles.Add(new RowStyle(SizeType.AutoSize));
        var label = new Label { Text = title, AutoSize = true, Anchor = AnchorStyles.Left };
        control.Dock = DockStyle.Top;
        control.Margin = new Padding(3, 5, 3, 8);
        control.AccessibleName = title;
        rows.Controls.Add(label, 0, row);
        rows.Controls.Add(control, 1, row);
        return control;
    }

    internal TextBox Field(string title, string? value = null, bool multiline = false, bool secret = false)
        => Add(title, new TextBox { Text = value ?? "", Multiline = multiline, Height = multiline ? 66 : 26,
            ScrollBars = multiline ? ScrollBars.Vertical : ScrollBars.None, UseSystemPasswordChar = secret });

    internal TextBox Picker(string title, string? value, string? filter)
    {
        var box = new TextBox { Text = value ?? "", Dock = DockStyle.Fill, AccessibleName = title };
        var browse = new Button { Text = Words.T("Browse…", "浏览…"), AutoSize = true, Dock = DockStyle.Right };
        var field = new Panel { Height = 30 };
        field.Controls.Add(box);
        field.Controls.Add(browse);
        browse.Click += (_, _) =>
        {
            if (filter is null)
            {
                using var folder = new FolderBrowserDialog();
                if (folder.ShowDialog(this) == DialogResult.OK)
                    box.Text = folder.SelectedPath;
                return;
            }
            using var file = new OpenFileDialog { Filter = filter };
            if (file.ShowDialog(this) == DialogResult.OK)
                box.Text = file.FileName;
        };
        Add(title, field);
        return box;
    }

    internal static ComboBox Choices() => new() { DropDownStyle = ComboBoxStyle.DropDownList };
}

internal static class Editors
{
    internal record GroupOption(Guid? Id, string Name)
    {
        public override string ToString() => Name;
    }

    internal static Website? Website(Form owner, Website? existing, Group[] groups, double order)
    {
        using var form = new Fields(Words.T("Website shortcut", "网页快捷方式"), 310) { Icon = owner.Icon };
        var name = form.Field(Words.T("Name", "名称"), existing?.DisplayName);
        var address = form.Field(Words.T("Website address", "网页地址"), existing?.NormalizedURLString);
        var browser = form.Add(Words.T("Browser", "浏览器"), Fields.Choices());
        var options = LaunchService.Browsers.ToList();
        if (existing?.PreferredBrowserFamilyRaw is { Length: > 0 } raw && options.All(x => x.Id != raw))
            options.Add(new Browser(raw, raw + Words.T(" (unavailable)", "（不可用）"), "", "", null));
        browser.DataSource = options;
        browser.SelectedItem = options.FirstOrDefault(x => x.Id == existing?.PreferredBrowserFamilyRaw)
            ?? LaunchService.Default;
        var email = form.Field(Words.T("Account email", "账号邮箱"), existing?.TargetAccountEmail);
        var group = form.Add(Words.T("Group", "分组"), Fields.Choices());
        var groupOptions = new List<GroupOption> { new(null, Words.T("No group", "无分组")) };
        groupOptions.AddRange(groups.Where(x => x.DeletedAt is null).OrderBy(x => x.SortIndex)
            .Select(x => new GroupOption(x.Id, x.Name)));
        if (existing?.GroupID is Guid id && groupOptions.All(x => x.Id != id))
            groupOptions.Add(new(id, Words.T("Unavailable group", "不可用的分组")));
        group.DataSource = groupOptions;
        group.SelectedItem = groupOptions.First(x => x.Id == existing?.GroupID);
        form.FormClosing += (_, args) =>
        {
            if (form.DialogResult == DialogResult.OK && (name.Text.Trim().Length == 0 || !Library.IsWebAddress(address.Text.Trim())))
            {
                args.Cancel = true;
                MessageBox.Show(form, Words.T("Enter a name and an HTTP or HTTPS address.",
                    "请输入名称和 HTTP 或 HTTPS 网址。"), "QuickDock");
            }
        };

        if (form.ShowDialog(owner) != DialogResult.OK)
            return null;

        var now = existing is null ? Library.Now : Library.NextEdit(existing.UpdatedAt);
        var selected = (Browser)browser.SelectedItem!;
        return (existing ?? new Website(Guid.NewGuid(), "", order, now, now, null, "", null, null, null)) with
        {
            DisplayName = name.Text.Trim(),
            NormalizedURLString = address.Text.Trim(),
            PreferredBrowserFamilyRaw = NullIfEmpty(selected.Id),
            TargetAccountEmail = NullIfEmpty(email.Text),
            GroupID = ((GroupOption)group.SelectedItem!).Id,
            UpdatedAt = now
        };
    }

    private sealed record ProxyOption(Guid? Id, string Name)
    {
        public override string ToString() => Name;
    }

    internal static LocalLaunch? Local(Form owner, LocalLaunch? existing, bool script, ProxyPreset[] proxies,
        LocalLaunch[] launches)
    {
        using var form = new Fields(script ? Words.T("Script shortcut", "脚本快捷方式")
            : Words.T("Application shortcut", "应用快捷方式"), 665) { Icon = owner.Icon };
        string? appId = existing?.InstalledAppId;
        var name = form.Field(Words.T("Name", "名称"), existing?.Name);
        var path = form.Picker(Words.T("File", "文件"), existing?.Path, script
            ? Words.T("Scripts|*.ps1;*.py;*.js;*.cmd;*.bat|All files|*.*", "脚本|*.ps1;*.py;*.js;*.cmd;*.bat|所有文件|*.*")
            : Words.T("Applications|*.exe", "应用|*.exe"));
        Button? installed = script ? null : form.Add(Words.T("Installed apps", "已安装的应用"),
            new Button { Text = Words.T("Search installed apps…", "搜索已安装应用…"), AutoSize = true });
        var clear = script ? null : form.Add("", new Button
            { Text = Words.T("Switch to a desktop executable", "改用桌面程序文件"), AutoSize = true });
        var interpreter = script ? form.Picker(Words.T("Interpreter (.exe)", "解释器 (.exe)"), existing?.Interpreter,
            Words.T("Executables|*.exe", "可执行文件|*.exe")) : null;
        var directory = form.Picker(Words.T("Working directory", "工作目录"), existing?.WorkDirectory, null);
        var proxy = form.Add(Words.T("Proxy preset", "代理预设"), Fields.Choices());
        var choices = new List<ProxyOption> { new(null, Words.T("No preset", "不使用预设")) };
        choices.AddRange(proxies.Select(x => new ProxyOption(x.Id, x.Name)));
        proxy.DataSource = choices;
        proxy.SelectedItem = choices.FirstOrDefault(x => x.Id == existing?.ProxyId) ?? choices[0];
        var language = form.Field(Words.T("Launch language", "启动语言"), existing?.Locale);
        var zone = form.Field(Words.T("Launch time zone", "启动时区"), existing?.TimeZone);
        var locale = form.Add("", new Button { Text = Words.T("Choose language and time zone…", "选择语言和时区…"), AutoSize = true });
        locale.Click += (_, _) => PresetPicker.PickLocale(form, language, zone);
        var independent = form.Add(Words.T("Separate browser", "独立浏览器"),
            new CheckBox { Checked = existing?.Independent == true, Visible = !script });
        ComboBox? follow = null;
        if (script)
        {
            follow = form.Add(Words.T("On success, open", "成功后打开"), Fields.Choices());
            var apps = new List<ProxyOption> { new(null, Words.T("Nothing", "无")) };
            apps.AddRange(launches.Where(x => !x.IsScript()).OrderBy(x => x.Name)
                .Select(x => new ProxyOption(x.Id, x.Name)));
            follow.DataSource = apps;
            follow.SelectedItem = apps.FirstOrDefault(x => x.Id == existing?.FollowUpId) ?? apps[0];
        }
        var args = form.Field(Words.T("Arguments (one per line)", "参数（每行一个）"),
            existing is null ? null : string.Join(Environment.NewLine, existing.Arguments.Select(x => x.Length == 0 ? "\"\"" : x)),
            multiline: true);
        var argPresets = form.Add("", new Button { Text = Words.T("Argument presets…", "启动参数预设…"), AutoSize = true });
        var env = form.Field(Words.T("Environment (KEY=value)", "环境变量 (KEY=value)"),
            existing is null ? null : string.Join(Environment.NewLine, existing.Environment.Select(x => x.Key + "=" + x.Value)),
            multiline: true);
        var envPresets = form.Add("", new Button { Text = Words.T("Environment presets…", "环境变量预设…"), AutoSize = true });

        Guid? ProxyId() => ((ProxyOption)proxy.SelectedItem!).Id;
        argPresets.Click += (_, _) => PresetPicker.Insert(form, args, false, path.Text, independent.Checked, ProxyId() is not null);
        envPresets.Click += (_, _) => PresetPicker.Insert(form, env, true, path.Text, independent.Checked, ProxyId() is not null);
        var note = form.Add("", new Label { AutoSize = true });
        void UpdateControls()
        {
            bool fileLaunch = appId is null;
            path.Parent!.Enabled = fileLaunch;
            if (clear is not null) clear.Enabled = !fileLaunch;
            directory.Parent!.Enabled = fileLaunch;
            env.Enabled = envPresets.Enabled = proxy.Enabled = language.Enabled = zone.Enabled = locale.Enabled = fileLaunch;
            independent.Enabled = !script && fileLaunch && LaunchOptions.IsChromium(path.Text);
            args.Enabled = argPresets.Enabled = fileLaunch || InstalledApps.SupportsActivationArguments(appId);
            note.Text = fileLaunch
                ? Words.T("Settings apply to a new process. Support depends on the target app.",
                    "设置随新进程传入，是否生效由目标程序决定。")
                : Words.T("Windows will activate this app. Only app-supported activation arguments apply.",
                    "由 Windows 激活应用。仅传递目标应用支持的激活参数。");
        }
        path.TextChanged += (_, _) => UpdateControls();
        if (installed is not null)
            installed.Click += (_, _) =>
            {
                try
                {
                    if (InstalledApps.Choose(form) is not { } app)
                        return;
                    appId = app.AppId;
                    if (name.Text.Length == 0)
                        name.Text = app.Name;
                    path.Text = app.Path ?? app.Name;
                    directory.Text = app.WorkDirectory ?? "";
                    args.Lines = app.Arguments;
                    UpdateControls();
                }
                catch (Exception error) when (error is System.Runtime.InteropServices.COMException or IOException
                    or UnauthorizedAccessException or System.ComponentModel.Win32Exception)
                {
                    MessageBox.Show(form, error.Message, "QuickDock");
                }
            };
        if (clear is not null)
            clear.Click += (_, _) =>
            {
                appId = null;
                path.Clear();
                UpdateControls();
            };
        if (appId is not null && path.Text.Length == 0)
            path.Text = existing!.Name;
        UpdateControls();

        LocalLaunch? result = null;
        form.FormClosing += (_, e) =>
        {
            if (form.DialogResult != DialogResult.OK)
                return;
            try
            {
                string file = appId is null ? path.Text.Trim() : "";
                string title = name.Text.Trim();
                string? host = NullIfEmpty(interpreter?.Text);
                string? work = appId is null ? NullIfEmpty(directory.Text) : null;
                var variables = env.Enabled ? LaunchOptions.ParseEnvironment(env.Lines) : [];
                if (title.Length == 0 || (appId is null && (!Path.IsPathFullyQualified(file) || !File.Exists(file))))
                    throw new ArgumentException(Words.T("Enter a name and choose an existing file or application.",
                        "请输入名称并选择现有文件或应用。"));
                var extension = Path.GetExtension(file).ToLowerInvariant();
                if (appId is null && !script && extension != ".exe")
                    throw new ArgumentException(Words.T("Choose a Windows .exe application.", "请选择 Windows .exe 应用。"));
                if (script && host is null && extension == ".ps1")
                    host = Path.Combine(Environment.SystemDirectory, @"WindowsPowerShell\v1.0\powershell.exe");
                if (script && host is null && extension is not (".cmd" or ".bat"))
                    throw new ArgumentException(Words.T("Choose an interpreter for this script.", "请为此脚本选择解释器。"));
                if (host is not null && (!Path.IsPathFullyQualified(host) || !File.Exists(host)
                    || !Path.GetExtension(host).Equals(".exe", StringComparison.OrdinalIgnoreCase)))
                    throw new ArgumentException(Words.T("Choose an existing .exe interpreter.", "请选择现有的 .exe 解释器。"));
                if (work is not null && (!Path.IsPathFullyQualified(work) || !Directory.Exists(work)))
                    throw new ArgumentException(Words.T("Choose an existing working directory.", "请选择现有的工作目录。"));
                var arguments = args.Enabled ? args.Lines.Where(x => x.Length > 0).Select(x => x == "\"\"" ? "" : x).ToArray() : [];
                result = new LocalLaunch(existing?.Id ?? Guid.NewGuid(), title, file, host, work, arguments, variables,
                    appId, proxy.Enabled ? ProxyId() : null, language.Enabled ? NullIfEmpty(language.Text) : null,
                    zone.Enabled ? NullIfEmpty(zone.Text) : null, independent.Enabled && independent.Checked,
                    (follow?.SelectedItem as ProxyOption)?.Id);
                if (appId is null)
                    LaunchOptions.Resolve(result, proxies.FirstOrDefault(x => x.Id == result.ProxyId),
                        result.Independent ? "preview" : null);
            }
            catch (ArgumentException error)
            {
                result = null;
                e.Cancel = true;
                MessageBox.Show(form, error.Message, "QuickDock");
            }
        };
        return form.ShowDialog(owner) == DialogResult.OK ? result : null;
    }

    internal static string? NullIfEmpty(string? value) => value?.Trim() is { Length: > 0 } text ? text : null;
}
