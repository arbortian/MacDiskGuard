<div align="center">
  <img src="Resources/Assets.xcassets/AppIcon.appiconset/icon_128x128_2x.png" width="112" height="112" alt="MacDiskGuard Icon" />
  <h1>MacDiskGuard</h1>
  <p><strong>面向 macOS 的「系统数据」透视、应用空间治理与外置盘无损迁移工具</strong></p>
  <p>不只是清缓存，而是：找出谁在往系统数据里塞垃圾 → 按 App 拆解治理 → 分级安全清理 → 把大体积工具链无损迁到外置盘</p>

  <p>
    <img src="https://img.shields.io/badge/macOS-14.0%2B-black?logo=apple" alt="macOS 14+" />
    <img src="https://img.shields.io/badge/Arch-Universal%20(Apple%20Silicon%20%26%20Intel)-D4A238" alt="Universal" />
    <img src="https://img.shields.io/badge/Apple-Notarized%20%26%20Signed-34C759?logo=apple" alt="Apple Notarized" />
    <img src="https://img.shields.io/badge/License-MIT-blue" alt="MIT License" />
  </p>

  <p>
    <a href="https://github.com/arbortian/MacDiskGuard/releases/latest">
      <strong>⬇️ 下载最新通用安装包（v1.2.0 Universal DMG · Apple 公证免弹窗）</strong>
    </a>
  </p>
</div>

---

## 界面预览

### 磁盘总览 · 系统数据分布一目了然
![磁盘总览](docs/screenshots/dashboard.png)

### 应用空间 · 按 App 汇总真实占用与已卸载残留
![应用空间](docs/screenshots/app-storage.png)

---

## 为什么做这个工具

很多 256GB / 512GB 的 Mac 用户经常遇到「系统数据」动辄占几十上百 GB、过几天硬盘就满的困扰，但普通清缓存工具几乎无效：

| 常见误区 | 真实情况 |
|------|----------|
| 「清一下 `~/Library/Caches` 就够了」 | 很多机器上 `Caches` 只有几十到几百 MB，真正大头在别处 |
| 「把 App 拖进废纸篓就删干净了」 | 真正占数十 GB 的沙盒容器与数据目录常残留在 `~/Library/Containers` / `Application Support` |
| 「大工具链只能删」 | 如 `~/.espressif`、`~/.platformio`、Xcode Archives 可无损迁移到外置 APFS 硬盘并用软链接挂回 |

---

## 六大核心功能

### 1. 磁盘总览
- 实时显示内置盘总容量、已用与剩余空间（带低空间预警配色）
- 五大分类占用汇总与 Top 占用大户
- 自动识别已挂载的外置 APFS / HFS+ 磁盘

### 2. 专项清理
覆盖五大高频膨胀场景：
1. **缓存与日志**：系统与应用缓存、日志、HTTPStorages、WebKit、窗口状态
2. **Xcode 与模拟器**：`DerivedData`、`iOS DeviceSupport`、`Archives`、模拟器不可用设备（走官方 `xcrun simctl`）、`AssetsV2` 模拟器资产透视
3. **AI IDE 与桌面应用**：Cursor / VS Code / Trae / Doubao / Postman / bilibili 等缓存与 SQLite 状态库体检
4. **工具链与包管理**：npm / pnpm / Homebrew / PlatformIO / ESP-IDF / Gradle / Cargo
5. **系统数据与升级残留**：`Previously Relocated Items`、系统诊断日志、离线模型透视

安全护栏：
- 🟢 安全清理（默认移入废纸篓可还原） / 🟡 建议确认 / 🔴 受保护仅展示
- 内置 **演练模式（Dry Run）**，先看预计释放体积再决定
- 自动检测目标 App 是否正在运行，避免写入冲突

### 3. 应用空间（v1.2 新增）
按单个 App 汇总分散在 macOS 7 处目录的真实总占用：
- App 本体、沙盒容器（自动解析 UUID 容器元数据）、共享容器、Application Support、Caches、Logs、HTTPStorages
- **一键仅清缓存**：只把该 App 的纯缓存与日志移入废纸篓，不动账号与聊天记录
- **已卸载孤儿残留检测**：标出 App 本体已删但后台残留数十 MB~数 GB 的目录，一键清理
- **微信专项拆解**：区分缓存/小程序缓存与聊天视频/文件，支持将历史媒体归档备份至外置硬盘，并提醒避免直接软链沙盒版微信容器

### 4. 外置盘无损迁移（Symlink）
把「不能删但非常占内置盘空间」的大目录迁到外置 APFS 硬盘，并在原路径建符号链接：
- 校验外置盘必须支持 POSIX 权限与软链接（APFS / HFS+），防止误迁到 exFAT
- 流程：`ditto` 完整拷贝 → 体积完整性校验 → 原目录暂存备份 → 原位置建立软链接
- 支持验证可用后再「删除旧备份释放空间」，也支持「撤销回滚」与「迁回内置盘」

### 5. 空间增长雷达
对关键目录拍摄轻量快照，对比 1 天 / 3 天 / 7 天后的净增量，直接揪出持续往「系统数据」吐垃圾的目录。

### 6. 系统数据透视镜 + 菜单栏常驻 + 清理审计日志
- 从 `~/Library`、`Application Support`、`Developer`、`AssetsV2` 等快捷入口逐层下钻
- 扫描引擎强制单卷边界（`volumeIdentifierKey`）、跳过虚拟挂载并做硬链接去重，防止卡死和虚高统计
- 顶部菜单栏实时显示剩余空间，所有清理/迁移操作写入本地审计日志

---

## 安装与使用

### 方式 A：下载 `.dmg` 安装（推荐）
1. 下载最新通用版 `MacDiskGuard-1.2.0-Universal.dmg`（同时支持 Apple Silicon 与 Intel Mac）
2. 双击打开 DMG，将 `MacDiskGuard.app` 拖入右侧「应用程序」文件夹
3. 首次打开后，点击顶部橙色提示条授予 **「完全磁盘访问权限」**，即可完整扫描沙盒容器与系统数据

### 方式 B：从源码编译打包（Universal Binary + DMG）

```bash
# 1. 编译通用架构 App（arm64 + x86_64）
./scripts/build_app.sh

# 2. 生成带拖拽安装界面的发布版 DMG
./scripts/build_dmg.sh
```

如需仅编译本机单架构用于快速调试：
```bash
BUILD_UNIVERSAL=0 ./scripts/build_app.sh
```

### 方式 C：使用 Xcode 打开
直接双击 `MacDiskGuard.xcodeproj`，即可在 Xcode 中配置签名证书、编辑 `Resources/Assets.xcassets` 图标集并 `⌘R` 运行调试。

---

## 官网 / GitHub 公证发布流程（面向开发者）

使用你自己的 `Developer ID Application` 证书完成签名后，只需执行一次苹果公证（Notarization），用户从网站或 GitHub 下载即可双击免弹窗打开：

```bash
# 首次保存 Apple 公证凭证（只需做一次）
xcrun notarytool store-credentials "MacDiskGuard-Notary" \
  --apple-id "your-apple-id@example.com" \
  --team-id "YOUR_TEAM_ID" \
  --password "app-specific-password"

# 一键打包 Universal App + 制作 DMG + 提交苹果公证与装订
REBUILD_APP=1 ./scripts/build_dmg.sh
./scripts/notarize.sh dist/MacDiskGuard-1.2.0-Universal.dmg
```

---

## 外置盘迁移目录形态示例

```text
~/.espressif   →  符号链接  →  /Volumes/<你的APFS外置盘>/MacOffload/.espressif
~/.platformio  →  符号链接  →  /Volumes/<你的APFS外置盘>/MacOffload/.platformio
```

原路径完全不变，IDE 与命令行工具链无需修改配置。

---

## 本地数据存储位置

```text
~/Library/Application Support/MacDiskGuard/
├── snapshots.json              # 增长雷达快照
├── audit_logs.json             # 清理与迁移审计日志
└── custom_offload_dirs.json    # 自定义迁移目录
```

---

## 工程结构

```text
MacDiskGuard/
├── Package.swift                      # SwiftPM 工程配置
├── MacDiskGuard.xcodeproj/            # Xcode 工程（签名 / 图标 / 调试）
├── Resources/
│   ├── Assets.xcassets/               # AppIcon + AccentColor
│   ├── AppIcon.icns                   # 多分辨率 macOS 应用图标
│   ├── dmg-background.tiff            # Retina DMG 拖拽安装背景
│   ├── Info.plist
│   └── MacDiskGuard.entitlements
├── Sources/MacDiskGuard/
│   ├── MacDiskGuardApp.swift          # 主窗口 + 菜单栏入口
│   ├── Models/                        # 数据模型
│   ├── Services/                      # 扫描 / 应用统计 / 清理 / 增长 / 迁移引擎
│   ├── ViewModels/                    # AppViewModel
│   └── Views/                         # SwiftUI 界面
└── scripts/
    ├── build_app.sh                   # Universal Binary App 构建与签名
    ├── build_dmg.sh                   # 带拖拽背景的 DMG 打包与签名
    └── notarize.sh                    # Apple Notarization 公证与装订
```

---

## 安全声明与注意事项

- 本工具为系统磁盘治理用途，默认关闭 App Sandbox 并依赖用户主动授予「完全磁盘访问权限」。
- 所有用户目录清理默认优先移入系统废纸篓（`FileManager.trashItem`），可随时在废纸篓还原。
- 外置盘迁移默认保留本地 `.macdiskguard.bak` 备份，建议确认工具链可用后再删除备份。
- 请勿手动强制删除受 SIP 保护的系统目录或沙盒版微信容器本体。
- 免责声明：本软件按 MIT 协议按“现状（AS IS）”开源提供，涉及磁盘文件清理与迁移操作，请务必提前做好重要数据备份。

---

## License

[MIT License](./LICENSE) © 2026 Tian Guo
