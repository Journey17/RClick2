<div align="center">

<img src="./RClick/Assets.xcassets/AppIcon.appiconset/AppIcon@1x.png" alt="RClick2 icon" width="128" />

# RClick2

**增强 macOS 访达（Finder）右键菜单的自定义动作工具**

[![Swift 6.2](https://img.shields.io/badge/Swift-6.2-ED523F.svg?style=flat)](https://swift.org/)
[![SwiftUI](https://img.shields.io/badge/SwiftUI-✓-orange)](https://developer.apple.com/xcode/swiftui/)
[![macOS 15.6+](https://img.shields.io/badge/macOS-15.6%2B-green)](https://www.apple.com/macos/)
[![Xcode 26+](https://img.shields.io/badge/Xcode-26%2B-blue)](https://developer.apple.com/xcode/)
[![License: GPL-3.0](https://img.shields.io/badge/License-GPL--3.0-blue.svg)](LICENSE)
[![macOS Build](https://github.com/Journey17/RClick2/actions/workflows/macos-build.yml/badge.svg)](https://github.com/Journey17/RClick2/actions/workflows/macos-build.yml)

基于 [wflixu/RClick](https://github.com/wflixu/RClick) 的 fork，在保留原有全部功能的基础上，新增了「剪切」和「移动到…」两个文件移动动作，并接入了 GitHub Actions 的 macOS 构建流水线。

</div>

---

## ✨ 功能特性

### 本 fork 新增

- **剪切（Cut）** — 把选中文件/文件夹的 file URL 写入系统剪贴板，然后到 Finder 目标文件夹按 **⌥⌘V** 即可移动过去（普通 ⌘V 仍然复制）。纯剪贴板操作，**主程序未运行时也可用**（与「复制路径」一样的离线快链路）。
- **移动到…（Move to…）** — 右键选中项后弹出文件夹选择器，直接移动到目标文件夹：
  - 目标文件夹通过 `NSOpenPanel` 授权并保存为安全书签，后续无需重复授权
  - 重名自动改名（Finder 风格）：`报表.xlsx` → `报表 2.xlsx`，目录 `archive.v2` → `archive.v2 2`，不覆盖已有文件
  - 自动跳过已在目标目录内、以及会把文件夹移进自身内部的项，并给出提示
  - 在后台线程执行，跨卷移动自动「复制后删除」；单项失败不影响其余项，结束后汇总提示

> 说明：macOS 的 Finder 没有剪贴板层面的原生「剪切」标记，第三方工具里的「剪切」通常都是写入文件 URL 后由 Finder 以 ⌥⌘V 执行移动；菜单标题中的「（按 ⌥⌘V 移动）」会一直提示对应快捷键。

### 原有功能

- **Open with External App** — 用任意已安装应用打开文件或目录，支持自定义参数与环境变量；内置编辑器/终端/IDE 预设、每应用独立的工具栏与右键可见性开关、无图标/简单图标/原始图标三种图标风格。
- **Copy Path / Copy File Name** — 复制全部选中项的完整路径或文件名，每行一个；主程序离线时 Copy Path 仍可用。
- **Delete Direct** — 绕过废纸篓直接删除，默认二次确认；按住 **Option** 点击可跳过确认。
- **Hide / Unhide** — 切换 Finder 中的文件可见性。
- **AirDrop** — 通过隔空投送分享文件。
- **Create New Files** — 从模板新建 `.txt`、`.json`、`.md`、`.docx`、`.pptx`、`.xlsx`、`.pages`、`.key`、`.numbers`；新建后自动进入重命名（需要辅助功能权限）。
- **Quick Access Folders** — 把常用目录固定到右键菜单。
- **Terminal-aware Opening** — 终端类应用默认打开选中项所在目录，可按应用覆盖为自动/开/关。
- **Settings Backup** — 设置导出/导入 JSON，以及日志导出。
- **Dark Mode** — 适配浅色/深色外观，自适应图标与 SF Symbols。
- **多语言** — English、简体中文、日本語、Español、Français，跟随系统语言自动切换。

## 📸 截图

![RClick 截图](./images/rclick-v2.0.1-screenshot.png)

## 📦 获取与构建

### GitHub Actions 构建产物

仓库内置了 macOS 构建工作流，每次 push 到 `main` 或手动触发 `workflow_dispatch` 时会自动执行：

1. 打开 [Actions → macOS Build](https://github.com/Journey17/RClick2/actions/workflows/macos-build.yml)
2. 选择最近一次成功的运行
3. 在页面底部的 **Artifacts** 中下载 `RClick-macOS-unsigned`

产物是 **未签名、未公证** 的 Release 构建（arm64，`CODE_SIGNING_ALLOWED=NO`），适合验证编译/测试结果。直接运行可能被 Gatekeeper 拦截，且沙盒 App Group 需要 provisioning profile 支持，启动时可能报共享数据库不可用 —— 要得到可正常安装的版本请使用下面的本地签名构建或配置 `release.yml` 所需的 Apple Developer secrets。

### 本地构建（Xcode）

```bash
git clone https://github.com/Journey17/RClick2.git
cd RClick2
open RClick.xcodeproj
```

- 需要 **Xcode 26+** 与 **macOS 15.6+**
- 选择 **RClick** scheme 后按 ⌘B 构建，FinderSync 扩展会自动注册
- 工程当前沿用上游的 Bundle ID（`cn.wflixu.RClick`）、App Group（`group.cn.wflixu.RClick`）与 Team ID；使用自己的签名账号构建时请一并替换为自己的标识

命令行构建与测试：

```bash
# Debug / Release 构建
xcodebuild -project RClick.xcodeproj -scheme RClick -destination 'platform=macOS'
xcodebuild -project RClick.xcodeproj -scheme RClick -configuration Release

# 运行单元测试
xcodebuild test -project RClick.xcodeproj -scheme RClick -destination 'platform=macOS' -only-testing:RClickTests
```

### 首次使用

1. 把 `RClick.app` 拖入「应用程序」并启动
2. 在 **系统设置 → 隐私与安全性 → 扩展 → 添加的扩展** 中启用 Finder 扩展
3. 在 Finder 中右键即可看到 RClick 菜单

### 权限说明

| 权限 | 用途 |
|---|---|
| **文件夹访问授权** | 沙盒下按目录授权（`security-scoped bookmark`），首次对未授权目录执行删除/隐藏/移动等操作时会弹窗；可在设置页管理已授权目录 |
| **辅助功能（Accessibility）** | 新建文件后自动在 Finder 中触发重命名；不授权也可以正常使用其他功能 |
| **Finder 扩展** | 必须在系统设置中启用后才会显示右键菜单 |

## 🏗 架构

RClick2 采用双进程架构：

| 组件 | 职责 |
|---|---|
| **主程序** `RClick/` | SwiftUI 菜单栏应用：设置界面、配置持久化、文件操作（`ActionService`）、权限服务（`BookmarkManager`）、更新器 |
| **FinderSync 扩展** `FinderSyncExt/` | 注入 Finder 的薄渲染层：构建右键菜单、缓存图标、转发点击事件；离线时仍可执行复制路径/剪切 |
| **共享层** `Shared/` | IPC 协议与签名（`Messager`、`MessageSecurity`）、模型 DTO（`RCBase`）、剪贴板（`Clipboard`）、应用预设、本地化查找等 |

- **进程间通信**：`DistributedNotificationCenter`，消息经 HMAC-SHA256 签名并以 JSON 传输
- **持久化**：SwiftData，数据库放在 App Group 共享容器中；配置在 `AppState` 与 `ConfigService` 之间读写分离
- **权限模型**：App Sandbox + 安全作用域书签（`BookmarkManager`）
- **文件移动**：`FileMovePlanner` 负责纯逻辑（路径包含判断、重名编号），`FileMoveExecutor` 负责后台逐项移动

### 目录结构

```
RClick2/
├── .github/workflows/
│   ├── pr-build.yml          # PR：构建 + 单元测试
│   ├── macos-build.yml       # push main / 手动：Release 构建 + 测试 + 上传产物
│   └── release.yml           # 推送 v* 标签：签名、公证、DMG/ZIP、GitHub Release
├── RClick/                   # 主程序
│   ├── Runtime/              # ActionService、FileMover（Move 计划/执行）、ConfigService、MenuService 等
│   ├── Model/                # SwiftData 实体
│   ├── Settings/             # 设置页
│   └── Shared/               # BookmarkManager、Updater、LaunchAtLogin 等
├── FinderSyncExt/            # Finder Sync 扩展
├── Shared/                   # 双进程共享代码
├── RClickTests/              # Swift Testing 单元测试（14 个文件，59 个用例）
├── scripts/                  # check-localization.py
├── specs/                    # 设计与契约文档
└── RClick.xcodeproj
```

## 🔧 开发

### 技术栈

- **Swift 6.2**（完整并发检查）与 **SwiftUI**
- **AppKit** 仅用于系统集成（`NSWorkspace`、`NSPasteboard`、`NSOpenPanel` 等）
- **SwiftData** 持久化（App Group 共享容器）
- **FinderSync** 框架实现 Finder 扩展
- **DistributedNotificationCenter** 进程间通信
- **Swift Testing** 单元测试

### 本地化

所有用户可见文案使用英文 key，通过两个 `Localizable.xcstrings`（主程序与扩展各一份）管理，支持 `en`、`zh-Hans`、`ja`、`es`、`fr` 五种语言，跟随系统语言自动切换，无手动语言选择器。

修改字符串目录后可运行校验脚本：

```bash
python3 scripts/check-localization.py --languages en es fr ja zh-Hans
```

### CI / CD

| 工作流 | 触发条件 | 内容 |
|---|---|---|
| `pr-build.yml` | Pull Request（`main` / `dev`） | 无签名 arm64 构建 + `RClickTests` 单元测试 |
| `macos-build.yml` | Push `main`、`workflow_dispatch` | 无签名 Release 构建 + 单元测试 + 上传 `RClick-macOS-unsigned` artifact |
| `release.yml` | 推送 `v*` 标签 | Developer ID 签名、公证、生成 DMG / `.app.zip` / `.sha256` 并创建 GitHub Release |

`release.yml` 需要配置 Apple Developer 相关 secrets：`MACOS_CERT_P12`、`MACOS_CERT_PASSWORD`、`MACOS_APP_PROVISIONING_PROFILE`、`MACOS_EXTENSION_PROVISIONING_PROFILE`、`APPLE_TEAM_ID`、`NOTARY_KEY_ID`、`NOTARY_ISSUER_ID`、`NOTARY_PRIVATE_KEY`。

## 📄 上游与许可

- 本项目 fork 自 [wflixu/RClick](https://github.com/wflixu/RClick)，感谢原作者及所有上游贡献者
- 本项目与原上游均采用 [GPL-3.0](LICENSE) 许可证
- 类似项目：[SzContext](https://github.com/RoadToDream/SzContext)、[MenuHelper](https://github.com/Kyle-Ye/MenuHelper)、[SwiftyMenu](https://github.com/lexrus/SwiftyMenu)、[OpenInTerminal](https://github.com/Ji4n1ng/OpenInTerminal)
