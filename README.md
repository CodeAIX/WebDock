<p align="center"><img src="Sources/WebDock/Resources/WebDock.icon/Assets/WebDock.png" width="128" alt="QuickDock 图标"></p>

# QuickDock

**一个 Dock 图标，集中启动网页、应用和脚本。**

[English](README.en.md) · **简体中文** · [下载 QuickDock 1.1.0](https://github.com/CodeAIX/WebDock/releases/tag/quickdock-v1.1.0)

QuickDock 是原生 macOS 启动器。可按名称搜索快捷方式，为网页指定浏览器和账号，为应用和脚本设置启动参数及环境变量。网页规则可在多台 Mac 间同步。

支持 **macOS 13.0 及以上**，通用安装包同时支持 **Intel 和 Apple Silicon**。

## 下载与安装

[QuickDock 1.1.0 发布页](https://github.com/CodeAIX/WebDock/releases/tag/quickdock-v1.1.0)提供以下文件。

| 文件 | 用途 |
| --- | --- |
| `QuickDock-1.1.0-macos-universal.dmg` | 打开后将 QuickDock 拖入 Applications |
| `QuickDock-1.1.0-macos-universal.zip` | 解压后将 QuickDock.app 移入 Applications |
| `QuickDock-1.1.0-source.zip` | 对应版本的源代码 |
| `QuickDock.icns` | 独立应用图标 |
| `SHA256SUMS.txt` | 下载文件的 SHA-256 校验值 |

安装包使用 ad-hoc 签名，尚未进行 Developer ID 签名及 Apple 公证。首次打开若被系统拦截，请确认下载来源后参考 [Apple 的应用打开说明](https://support.apple.com/en-us/102445)。

从 WebDock 升级时，先退出旧版，再将 QuickDock 放入 Applications。QuickDock 会沿用原资料库。升级前可在「设置 → 备份」中创建备份。

## 开始使用

1. 打开 QuickDock，点击启动器顶栏的 `+`，选择新建网页、应用或脚本。
2. 网页快捷方式填入 HTTP/HTTPS 地址，可选择浏览器和账号。应用和脚本快捷方式从本机选择文件。
3. 点击图标启动，或搜索名称后按回车。资料库可按网页、应用和脚本筛选。
4. 点击书签图标进入资料库，编辑快捷方式。「设置 → 关于」显示版本、构建号和快速上手说明。

## Launcher 与资料库

- 单个 Dock 入口；点击 Dock 图标可显示或隐藏 Launcher。
- 搜索网站及分组，使用方向键导航、Return 打开网站。
- 在未筛选的「所有」中拖动排序，重启后保留。
- 新建、编辑、复制和删除网站；未保存的编辑具有草稿保护。
- 自动获取网站图标，也可选择本地图片；显示浏览器和解析警告标识。

## 应用与脚本

- 应用可配置启动参数、环境变量和代理预设。需要把修改后的启动配置应用到已经运行的应用时，退出目标应用后再启动，也可以为支持多实例的应用启用独立实例。
- 脚本可指定解释器、工作目录、参数和环境变量，并可在成功结束后打开指定的应用快捷方式。
- 在「基本 → 语言与时区」中选择城市、UTC、跟随系统或自定义。40 个城市按大洲、国家或地区分组，同一国家内按当地时间排列。应用前可预览变更并选择要替换的字段。
- 应用、脚本和代理预设保存在本机。

## 全局快捷键

QuickDock 运行时，按 **⌃⌥W（Control + Option + W）** 可从其他应用唤出 Launcher。

在「设置 → 通用 → 全局快捷键」中启用、关闭、录制新组合或恢复默认。快捷键仅保存在本机，重启后保留；占用时会提示并保留原设置。录制时按 Esc 可取消。

| 快捷键 | 操作 |
| --- | --- |
| `⌃⌥W` | 全局唤出 Launcher，可自定义 |
| `⌘1` | 在 QuickDock 中打开 Launcher |
| `⌘2` | 打开资料库 |
| `⌘N` | 新建快捷方式 |
| `⌘F` | 在 Launcher 中搜索 |
| `⌘,` | 打开设置 |

## 浏览器与账号

可以选择系统默认浏览器，或指定 Safari、Chrome、Chromium、Edge、Firefox、Brave、Arc、Vivaldi。

Chrome、Chromium、Edge、Brave、Vivaldi 支持按本机已登录账号的邮箱匹配浏览器配置。相同邮箱在不同 Mac 上可以对应不同的本地配置目录。

- 找不到目标账号时，使用所选浏览器的默认配置并显示警告。
- 找不到浏览器时，使用系统默认浏览器并显示警告。
- 账号匹配不唯一时，可以在资料库的「本机」区域指定本机覆盖，不影响其他 Mac。

macOS 可能要求授权读取浏览器配置元数据。在「设置 → 账号」中使用「授权 / 重新扫描」，并按系统提示处理「文件与文件夹」权限。QuickDock 无法替你开启系统授权。

## 备份与恢复

- 自动本机快照：每天最多一次，保留最近 20 份自动快照。
- 手动备份，以及便携 `.webdockbackup` 导出。
- 支持替换或合并恢复；恢复前先创建安全快照。
- 便携备份包含网站、浏览器偏好、账号邮箱、分组、排序和网站图标，不包含本机浏览器路径、Profile 目录或本机覆盖设置。

## 多 Mac 同步

在「设置 → 同步」中选择一个同步方式：

| 方式 | 设置方法 |
| --- | --- |
| 同步文件夹 | 选择由 iCloud Drive、Dropbox、OneDrive、Syncthing 或 NAS 等工具管理的普通文件夹 |
| WebDAV | 填写现有文件夹地址、用户名和密码／应用密码，保存凭据后测试连接并同步 |

两种方式均交换 `WebDockSync.json`。网站规则、分组、排序和网站图标可同步；本机浏览器解析、覆盖设置、显示偏好、全局快捷键和应用自定义图标保留在各自 Mac 上。WebDAV 密码保存在 macOS 钥匙串中。

## 语言与外观

- 简体中文和 English，默认跟随系统，也可在通用设置中手动选择。
- 界面语言即时更新；重新启动后，macOS 菜单和系统对话框完整使用所选语言。
- 跟随系统、浅色和深色外观；调整网格密度、副标题、侧栏及标识。
- 使用蓝底、薄荷绿叠卡和启动箭头默认图标。
- 外观设置可选择本机 ICNS，自定义运行中的 Dock／⌘Tab 图标，并支持恢复默认。Finder 显示安装包提供的默认图标。

## 隐私与数据

QuickDock 只读取匹配账号所需的浏览器配置元数据，不读取 Cookie、密码、浏览历史或网页内容。自动获取网站图标会向对应网站请求公开图标信息，不使用浏览器 Cookie 或凭据。

资料库位于 `~/Library/Application Support/WebDock/`。便携备份及同步数据可能包含你设置的网站地址、账号邮箱和网站图标；请自行选择可信的保存位置与同步服务。WebDAV 远程连接建议使用 HTTPS。

## 常见问题

**全局快捷键没有反应？** 确认 QuickDock 正在运行，并在通用设置中检查开关和占用提示，必要时重新录制其他组合。

**更新后读不到浏览器账号？** 保留 Applications 中的一个 QuickDock 副本，退出其他副本后重新授权／扫描。ad-hoc 签名的不同版本可能需要重新授权，系统权限由 macOS 管理。

**可以导入浏览器导出的快捷方式文件吗？** 请直接新建网站规则；不支持导入 `.crwebloc`、`.webloc` 或 `.url` 文件。

**同步后是否会复制浏览器登录状态？** 不会。每台 Mac 必须自行安装浏览器并登录账号；QuickDock 只同步启动规则。

## 其他资料

[构建与校验](docs/BUILDING.md) · [同步与数据结构](docs/SYNC_AND_DEVICE_RESOLUTION.md) · [使用限制](docs/KNOWN_LIMITATIONS.md) · [报告问题](https://github.com/CodeAIX/WebDock/issues)
