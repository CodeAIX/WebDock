# QuickDock Windows 正式版 1

QuickDock 1.0.0 是面向 Windows x64 的托盘启动器，包含 .NET 桌面运行时，以当前用户权限安装。安装后从「开始」菜单打开。关闭窗口或按 Esc 可隐藏到托盘，默认按 Ctrl+Alt+W 唤出。安装程序最低接受 Windows 10 x64 1607。Windows 版本和版本类型还需要符合微软对所包含 .NET 10 运行时的支持范围。

## 应用与脚本

- 「新建 → 应用 → 搜索已安装应用」可按名称选中桌面程序或 Windows 应用入口。例如，如果 ChatGPT 已为当前用户注册，就可以按名称选择。Windows 应用入口使用系统应用 ID，可以在程序安装目录受保护的情况下正常激活。
- 选择「桌面程序」入口或浏览到 .exe，即可传递逐行参数、工作目录和环境变量。搜索式预设包含 Chromium、Firefox、VS Code、Git、Python、Node.js、Java 和 .NET 等常见选项，插入后可编辑。用一行 `""` 表示空参数。
- 「设置 → 代理预设」可复用代理地址和绕过列表。支持进程环境变量方式或 Chromium 参数方式。语言和时区预设使用目标应用支持的启动参数和环境变量。已运行的进程需要退出后重新启动，才能取得新的环境变量。Windows 应用入口由系统激活，只传递目标应用接收的激活参数。
- 支持适用的 Chromium 浏览器使用独立资料目录。已确认的进程可显示运行状态。批量退出和强制退出只作用于 QuickDock 直接启动并确认的受管进程。共享浏览器和 Windows 系统激活的应用可以在确认身份时显示运行状态。
- 脚本可设置解释器和工作目录，记录退出码和最近 32 KiB 输出。脚本成功时可打开指定的应用快捷方式。PowerShell 脚本沿用 Windows 执行策略。

## 网页、备份与同步

- 网页可按账号邮箱选择浏览器配置，也可在本机指定配置覆盖。结果不可用时回退到对应浏览器或系统默认，并在启动器提示。账号扫描仅读取浏览器配置元数据。
- 可新建、修改、复制、分组和排序网页。网页图标可下载、从本机选择或恢复默认。图标和网页规则可以通过 Mac 版兼容的 `.webdockbackup` 文件导入、导出并同步。
- 可选择同步文件夹或 HTTPS WebDAV。自动同步可在设置中启用。WebDAV 密码保存在 Windows 凭据管理器。还支持每日自动备份、手动备份和从 `.quickdockdevice` 恢复本机网页、应用、脚本和启动预设。
- 应用路径、Windows 应用 ID、浏览器本机配置、启动参数和环境变量保存在 `%LOCALAPPDATA%\CodeAIX\QuickDock`。卸载保留该目录。若已通过旧 MSI 安装，请先在 Windows「已安装的应用」卸载 MSI，再运行 EXE。旧 EXE 可直接覆盖安装。

## 启动器与外观

支持搜索、快捷键录制、简体中文／英文、浅色／深色、列表密度、网页副标题、状态标记及本机 ICO 图标。界面语言在下次启动时完整应用。

## Windows usage

QuickDock Windows v1 provides a tray launcher for websites, installed apps and scripts. Pick a desktop executable to pass arguments, environment and a working directory to a new process. The installed apps picker can also activate apps such as ChatGPT through Windows. Windows-activated apps only accept arguments recognized by that app. The editor has reusable proxy profiles and searchable argument and environment presets.

Website backups and folder or WebDAV synchronization use the Mac-compatible format. Windows device backups hold local launch configuration. App-specific process settings and browser profile bindings stay local. The installer is self-contained, per-user, x64 and unsigned.

## Build and verify

Use the .NET 10 SDK and 64-bit Inno Setup 7. Run these commands from the repository root in Windows PowerShell. Substitute the actual compiler path if needed.

```powershell
dotnet run --project windows/tests/QuickDock.Tests.csproj -c Release
dotnet publish windows/QuickDock/QuickDock.csproj -c Release -o windows/publish/app
& "${env:ProgramFiles}\Inno Setup 7\ISCC.exe" windows/installer/QuickDock.iss
dotnet publish windows/tests/WindowsSmoke/QuickDock.WindowsSmoke.csproj -c Release -o windows/publish/smoke
& windows/publish/smoke/QuickDock.WindowsSmoke.exe
```

The EXE is written to `windows\publish`. To package an existing published application, pass `/DPayloadDir=absolute-path` to ISCC. The legacy WiX installer definition is retained for that build format. The release uses the EXE. Production browser account routing, a specific app's activation parameters and production WebDAV providers require device-level checks.
