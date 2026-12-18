<div align="center">
  <img src="Resources/Assets.xcassets/AppIcon.appiconset/icon_128x128_2x.png" width="112" height="112" alt="MacDiskGuard Icon" />
  <h1>MacDiskGuard</h1>
  <p><strong>Free macOS Uninstaller, System Data Inspector &amp; Disk Cleaner</strong></p>
  <p>Safely uninstall Mac apps with leftovers, Containers, Preferences, and LaunchAgents moved to Trash. Also pinpoint System Data bloat, clean caches with Trash-first guardrails, and offload heavy toolchains to external APFS drives via symlinks.</p>

  <p>
    <strong>English</strong> &nbsp;|&nbsp; <a href="README_CN.md">简体中文</a>
  </p>

  <p>
    <img src="https://img.shields.io/badge/macOS-12.0%2B-black?logo=apple" alt="macOS 12+" />
    <img src="https://img.shields.io/badge/Arch-Universal%20(Apple%20Silicon%20%26%20Intel)-D4A238" alt="Universal" />
    <img src="https://img.shields.io/badge/Apple-Notarized%20%26%20Signed-34C759?logo=apple" alt="Apple Notarized" />
    <img src="https://img.shields.io/badge/UI-English%20%2F%20%E7%AE%80%E4%BD%93%E4%B8%AD%E6%96%87-0A84FF" alt="Bilingual" />
    <img src="https://img.shields.io/badge/License-MIT-blue" alt="MIT License" />
  </p>

  <p>
    <a href="https://github.com/arbortian/MacDiskGuard/releases/latest">
      <strong>⬇️ Download Latest Universal Installer (v1.3.2 DMG · Apple Notarized)</strong>
    </a>
    &nbsp;·&nbsp;
    <a href="https://arbortian.github.io/MacDiskGuard/">Website</a>
  </p>
</div>

---

## Screenshots

### Overview · Instant Breakdown of System Data & Top Storage Hogs
![Overview](docs/screenshots/dashboard.png)

### App Storage · True Per-App Footprint, Safe Uninstall & Leftover Detection
![MacDiskGuard safe Mac app uninstaller and leftover detection](docs/screenshots/app-storage.png)

---

## Why MacDiskGuard?

Millions of 256 GB and 512 GB Mac users watch macOS **"System Data"** balloon to 60–150 GB with zero explanation — and traditional cache cleaners barely make a dent:

| Common Myth | Reality on Modern macOS |
|-------------|-------------------------|
| *"Clearing `~/Library/Caches` is enough"* | On many Macs, `Caches` is only a few hundred MB while the real bloat lives in Simulator runtimes, AI IDE databases, diagnostics, and upgrade leftovers |
| *"Dragging an `.app` to Trash uninstalls it completely"* | Multi-gigabyte sandbox `Containers`, `Group Containers`, and `Application Support` folders often stay behind forever |
| *"Heavy dev toolchains must be deleted to save space"* | Folders like `~/.platformio`, `~/.espressif`, `Xcode Archives`, `~/.cargo`, and `~/.npm` can be **losslessly offloaded** to an external APFS SSD via POSIX symlinks |

---

## Six Core Modules

### 1. Storage Overview & Menu Bar Monitor
- Live internal disk capacity, usage ring, and low/critical space warnings
- Top storage consumers ranked across 5 categories
- Automatic detection of mounted external APFS / HFS+ drives ready for offloading
- Lightweight menu bar indicator showing live free space

### 2. Smart Clean (3-Tier Risk Engine)
Targeted rules across 5 major macOS bloat categories:
1. **Caches & Logs**: `~/Library/Caches`, `Logs`, `HTTPStorages`, `WebKit`, `Saved Application State`, `/private/var/folders`
2. **Xcode & Simulators**: `DerivedData`, `iOS DeviceSupport`, `Archives`, unavailable Simulator devices (via official `xcrun simctl delete unavailable`), and `AssetsV2` Simulator runtime visibility
3. **AI IDEs & Desktop Apps**: Cursor (`snapshots`, `WebStorage`, `CachedData`, plus safe `state.vscdb` SQLite health guidance), VS Code / Electron apps, Trae, Postman, Doubao, Bilibili
4. **Toolchains & Packages**: npm, pnpm, Homebrew, PlatformIO, ESP-IDF, Gradle, Cargo, `~/.cache`
5. **System Data & Upgrade Leftovers**: `/Users/Shared/Previously Relocated Items`, `/private/var/db/diagnostics`, `/System/Library/AssetsV2`

Built-in Safety Guardrails:
- 🟢 **Safe** (Trash-first, recoverable) / 🟡 **Review** / 🔴 **Protected (Inspect Only)**
- **Dry Run Mode** to preview estimated recovery without touching a single file
- **Running App Detection** to prevent cleaning caches while an app has open SQLite/Lock files

### 3. App Storage Governance & Safe Mac Uninstaller
Aggregates every app's **true total footprint** across 7 macOS locations:
- `.app` bundle, Sandbox `Containers` (with UUID `.com.apple.containermanagerd.metadata.plist` resolution), `Group Containers`, `Application Support`, `Caches`, `Logs`, and `HTTPStorages`
- **One-Click Safe Cache Clean**: Moves only safe caches & logs to Trash — never touches accounts, settings, or user databases
- **Offline App Profiles & Risk Warnings**: Identifies common apps, shared vendor folders (Google/Microsoft/Adobe/JetBrains), version, source, and last-used time to prevent accidental deletion
- **Checklist-Based Safe Uninstaller**: Dragging an `.app` to Trash is not a complete uninstall. MacDiskGuard quits the running app, lists the bundle plus Containers, Application Support, Preferences, and LaunchAgents, lets you keep high-risk data, and moves the checked items to macOS Trash so a mistaken uninstall can be restored
- **Uninstalled Orphan Detection**: Merges and highlights leftover data belonging to apps you already deleted
- **WeChat Storage Specialist**: Safely separates cache/Mini Program files from received videos & documents, supports archiving media to an external drive, and warns against symlinking sandboxed Mac App Store containers

### 4. Lossless External Drive Offload (Symlink)
Move huge "cannot delete, too big for internal SSD" directories to an external APFS/HFS+ drive:
- Enforces POSIX-compatible filesystem check (APFS / HFS+; prevents exFAT corruption)
- Safe pipeline: `ditto` full copy → file count & size integrity check → rename original to `.macdiskguard.bak` → create POSIX symlink
- Verify your apps/IDEs work seamlessly, then click **Delete Backup** to reclaim internal SSD space — or click **Instant Rollback** / **Restore to Internal** anytime

### 5. Storage Growth Radar
Take lightweight directory snapshots over time and compare net deltas (1 day / 3 days / 7 days) to immediately identify what is silently eating your SSD.

### 6. Space Explorer + Audit Log + Bilingual UI
- Drill down into `~/Library`, `Application Support`, `Developer`, `AssetsV2`, and `/Users/Shared`
- Scanner enforces single-volume boundaries (`volumeIdentifierKey`), skips virtual filesystems (`CoreDevice/DeviceFS`), and deduplicates hardlinks (`fileResourceIdentifierKey`)
- Full persistent **Audit Log** of every dry run, cleanup, offload, and rollback
- **Native English & Simplified Chinese (简体中文)** — automatically follows macOS system language with instant live in-app switching

---

## Installation

### Option A: Download Universal `.dmg` (Recommended)
1. Download `MacDiskGuard-1.3.2-Universal.dmg` from [GitHub Releases](https://github.com/arbortian/MacDiskGuard/releases/latest) (Apple Silicon & Intel, Developer ID signed & Apple Notarized).
2. Double-click the DMG and drag `MacDiskGuard.app` into **Applications**.
3. On first launch, grant **Full Disk Access** via the top banner so MacDiskGuard can inspect sandboxed Containers and System Data.

### Option B: Build From Source (SwiftPM)

```bash
# 1. Build Universal Binary (arm64 + x86_64)
./scripts/build_app.sh

# 2. Build styled Universal DMG
./scripts/build_dmg.sh
```

For fast single-architecture local builds:
```bash
BUILD_UNIVERSAL=0 ./scripts/build_app.sh
```

### Option C: Open in Xcode
Double-click `MacDiskGuard.xcodeproj` to inspect assets, customize signing, and run with `⌘R`.

---

## Safety & Privacy

- **100% Local & Offline**: Zero telemetry, zero analytics, zero cloud uploads.
- **Trash-First Deletion**: User-space cleanups move files to macOS Trash (`FileManager.trashItem`) so you can always undo.
- **Non-Destructive Offloading**: Keeps `.macdiskguard.bak` until you confirm the symlinked toolchain works properly.
- **Disclaimer**: Provided "AS IS" under the MIT License. Always keep backups of critical personal data before performing bulk storage maintenance.

---

## License

[MIT License](./LICENSE) © 2026 Tian Guo
