<div align="center">

<img src="./RClick/Assets.xcassets/AppIcon.appiconset/AppIcon@1x.png" alt="RClick2 icon" width="128" />

# RClick2

**Custom actions for the macOS Finder context menu**

English | [简体中文](./README.zh-CN.md)

[![Swift 6.2](https://img.shields.io/badge/Swift-6.2-ED523F.svg?style=flat)](https://swift.org/)
[![SwiftUI](https://img.shields.io/badge/SwiftUI-✓-orange)](https://developer.apple.com/xcode/swiftui/)
[![macOS 15.6+](https://img.shields.io/badge/macOS-15.6%2B-green)](https://www.apple.com/macos/)
[![Xcode 26+](https://img.shields.io/badge/Xcode-26%2B-blue)](https://developer.apple.com/xcode/)
[![License: GPL-3.0](https://img.shields.io/badge/License-GPL--3.0-blue.svg)](LICENSE)

A fork of [wflixu/RClick](https://github.com/wflixu/RClick) that keeps all existing features and adds two new file-moving actions: **Cut** and **Move to…**.

</div>

---

## ✨ Features

### New in this fork

- **Cut & Paste** — **Cut** writes the selected files/folders to the system clipboard as file URLs; right-click the destination folder (or the blank area inside it) and choose **Paste** to move them there. **Paste** also works with files copied normally in Finder (⌘C), in which case it creates copies rather than moving the originals. Finder's own **⌥⌘V** and **⌘V** shortcuts remain compatible with the clipboard. Cut is a pure clipboard operation and still works when the main app is offline (the same offline fast path as Copy Path); Paste runs in the main app, asks for folder access when needed, and auto-renames conflicts Finder-style.
- **Move to…** — Opens a folder picker and moves the selected items straight into the chosen folder:
  - The destination folder is granted through `NSOpenPanel` and saved as a security-scoped bookmark for later use
  - Name conflicts are auto-renamed the way Finder does (`Report.xlsx` → `Report 2.xlsx`, folder `archive.v2` → `archive.v2 2`) without overwriting anything
  - Items already in the destination folder and folders moved into themselves are skipped with a notice
  - Moves run on a background thread; cross-volume moves copy and then delete; a single failure does not affect the other items and errors are summarized at the end

> Note: macOS Finder has no native "cut" clipboard marker. RClick2 marks cut file URLs with a custom pasteboard type: **Paste** moves marked items and copies ordinary files copied with ⌘C, so copies are never moved by mistake.

### Existing features

- **Open with External App** — Open files or directories with any installed application, with support for custom arguments and environment variables. Ships with presets for popular editors, terminals and IDEs, per-app visibility for the toolbar and context menus, and none/simple/original icon styles.
- **Copy Path / Copy File Name** — Copy the full paths or just the file names of all selected items to the clipboard, one per line. Copy Path keeps working when the main app is offline.
- **Delete Direct** — Delete files or folders directly, bypassing Trash. RClick2 asks for confirmation first; hold **Option** while choosing the action to skip it.
- **Hide / Unhide** — Toggle file visibility in Finder.
- **AirDrop** — Share files instantly via AirDrop.
- **Create New Files** — Generate new files from templates directly in Finder. Supports `.txt`, `.json`, `.md`, `.docx`, `.pptx`, `.xlsx`, as well as Apple iWork formats: `.pages`, `.key`, `.numbers`. Newly created files open in rename mode (requires Accessibility permission).
- **Quick Access Folders** — Pin frequently used directories to the right-click menu.
- **Terminal-aware Opening** — Terminal presets hand the containing folder to the app by default, with an automatic/on/off override per app.
- **Settings Backup** — Export and import settings as JSON, and export app logs.
- **Dark Mode** — Full light/dark appearance support with adaptive icons and SF Symbols.
- **Localization** — English, Simplified Chinese, Japanese, Spanish and French, following the system language automatically.

## 📸 Screenshot

![RClick screenshot](./images/rclick-v2.0.1-screenshot.png)

## 📦 Installation & Building

### Build locally (Xcode)

```bash
git clone https://github.com/Journey17/RClick2.git
cd RClick2
open RClick.xcodeproj
```

- Requires **Xcode 26+** and **macOS 15.6+**
- Select the **RClick** scheme and press ⌘B to build; the FinderSync extension is registered automatically
- The project uses its own Bundle ID (`com.journey17.RClick2`), extension Bundle ID (`com.journey17.RClick2.FinderSyncExt`) and App Group (`group.com.journey17.RClick2`). Replace them and the Team ID if your signing account requires different identifiers

Command-line build and tests:

```bash
# Debug / Release build
xcodebuild -project RClick.xcodeproj -scheme RClick -destination 'platform=macOS'
xcodebuild -project RClick.xcodeproj -scheme RClick -configuration Release

# Run unit tests
xcodebuild test -project RClick.xcodeproj -scheme RClick -destination 'platform=macOS' -only-testing:RClickTests
```

### First use

1. Drag `RClick2.app` into Applications and launch it
2. Enable the Finder extension in **System Settings → Privacy & Security → Extensions → Added Extensions**
3. Right-click in Finder to open the RClick2 menu

### Permissions

| Permission | Purpose |
|---|---|
| **Folder Access** | Per-folder authorization under App Sandbox (`security-scoped bookmark`). RClick2 prompts the first time an unauthorized folder is needed for delete, hide, move and similar operations; granted folders can be managed in Settings |
| **Accessibility** | Automatically starts renaming a newly created file in Finder; everything else works without it |
| **Finder Extension** | Must be enabled in System Settings before the context menu appears |

## 🏗 Architecture

RClick2 uses a dual-process architecture:

| Component | Responsibility |
|---|---|
| **Main App** `RClick/` | SwiftUI menu bar app: settings UI, configuration persistence, file operations (`ActionService`), permissions (`BookmarkManager`), updater |
| **FinderSync Extension** `FinderSyncExt/` | Thin layer injected into Finder: builds the context menu, caches icons, forwards click events; Copy Path and Cut still work when the main app is offline |
| **Shared Layer** `Shared/` | IPC protocol and signing (`Messager`, `MessageSecurity`), model DTOs (`RCBase`), clipboard (`Clipboard`), app presets, localization lookup |

- **IPC**: `DistributedNotificationCenter`, with HMAC-SHA256-signed messages encoded as JSON
- **Persistence**: SwiftData in a shared App Group container; configuration reads/writes are split between `AppState` and `ConfigService`
- **Permission model**: App Sandbox + security-scoped bookmarks (`BookmarkManager`)
- **File moving**: `FileMovePlanner` handles pure logic (path containment, conflict numbering), and `FileMoveExecutor` performs moves item by item in the background

### Project structure

```
RClick2/
├── RClick/                   # Main app
│   ├── Runtime/              # ActionService, FileMover (move planning/execution), ConfigService, MenuService, …
│   ├── Model/                # SwiftData entities
│   ├── Settings/             # Settings views
│   └── Shared/               # BookmarkManager, Updater, LaunchAtLogin, …
├── FinderSyncExt/            # Finder Sync extension
├── Shared/                   # Code shared by both processes
├── RClickTests/              # Swift Testing unit tests (15 files, 69 tests)
├── scripts/                  # check-localization.py
├── specs/                    # Design and contract docs
└── RClick.xcodeproj
```

## 🔧 Development

### Tech stack

- **Swift 6.2** (full concurrency checking) and **SwiftUI**
- **AppKit** for system integration only (`NSWorkspace`, `NSPasteboard`, `NSOpenPanel`, …)
- **SwiftData** persistence in a shared App Group container
- **FinderSync** for the Finder extension
- **DistributedNotificationCenter** for inter-process communication
- **Swift Testing** for unit tests

### Localization

All user-facing strings use English keys and are managed by two `Localizable.xcstrings` catalogs (one for the main app, one for the extension). Five languages are supported — `en`, `zh-Hans`, `ja`, `es` and `fr` — selected automatically from the system language; there is no manual language picker.

Validate the string catalogs after editing:

```bash
python3 scripts/check-localization.py --languages en es fr ja zh-Hans
```

## 📄 Credits & License

- Forked from [wflixu/RClick](https://github.com/wflixu/RClick). Thanks to the original author and all upstream contributors
- This project and the upstream project are licensed under [GPL-3.0](LICENSE)
- Similar projects: [SzContext](https://github.com/RoadToDream/SzContext), [MenuHelper](https://github.com/Kyle-Ye/MenuHelper), [SwiftyMenu](https://github.com/lexrus/SwiftyMenu), [OpenInTerminal](https://github.com/Ji4n1ng/OpenInTerminal)
