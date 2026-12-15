import Foundation

enum RuleCatalog {
    static func allRules() -> [CleanRule] {
        var rules: [CleanRule] = []
        rules.append(contentsOf: cacheAndLogRules())
        rules.append(contentsOf: developerXcodeRules())
        rules.append(contentsOf: aiAndDesktopAppRules())
        rules.append(contentsOf: toolchainAndPackageRules())
        rules.append(contentsOf: systemDataInsightRules())
        return rules
    }

    // MARK: - 1. 缓存与日志
    private static func cacheAndLogRules() -> [CleanRule] {
        [
            CleanRule(
                id: "user-caches",
                title: "用户应用缓存 (~/Library/Caches)",
                category: .cachesAndLogs,
                risk: .safe,
                action: .trashContents,
                targetPath: "~/Library/Caches",
                description: "macOS 各应用程序生成的临时缓存，删除后应用会自动重建。",
                advice: "可放心定期清理。",
                defaultSelected: true
            ),
            CleanRule(
                id: "user-logs",
                title: "用户应用日志 (~/Library/Logs)",
                category: .cachesAndLogs,
                risk: .safe,
                action: .trashContents,
                targetPath: "~/Library/Logs",
                description: "应用崩溃报告和运行日志，日常使用无需保留。",
                advice: "可放心定期清理。",
                defaultSelected: true
            ),
            CleanRule(
                id: "user-http-storages",
                title: "系统网络缓存 (HTTPStorages)",
                category: .cachesAndLogs,
                risk: .safe,
                action: .trashContents,
                targetPath: "~/Library/HTTPStorages",
                description: "系统 URLSession 请求缓存与临时网络存储。",
                advice: "清理后部分应用可能需要重新加载静态资源。",
                defaultSelected: true
            ),
            CleanRule(
                id: "user-webkit-cache",
                title: "WebKit 网页缓存",
                category: .cachesAndLogs,
                risk: .safe,
                action: .trashContents,
                targetPath: "~/Library/WebKit",
                description: "内置 WebView 与 Safari 渲染组件生成的网页缓存。",
                advice: "删除后网页资源会重新加载。",
                defaultSelected: true
            ),
            CleanRule(
                id: "saved-app-state",
                title: "应用窗口恢复状态",
                category: .cachesAndLogs,
                risk: .safe,
                action: .trashContents,
                targetPath: "~/Library/Saved Application State",
                description: "记录上次退出时窗口位置和状态的临时快照。",
                advice: "可安全清理。",
                defaultSelected: true
            ),
            CleanRule(
                id: "var-folders-temp",
                title: "系统临时缓存 (/private/var/folders)",
                category: .cachesAndLogs,
                risk: .caution,
                action: .inspectOnly,
                targetPath: "/private/var/folders",
                description: "macOS 按用户分配的底层临时目录（重启 Mac 后系统会自动清理大部分）。",
                advice: "建议通过重启 Mac 让系统自动回收，不要在运行中暴力删除。"
            )
        ]
    }

    // MARK: - 2. Xcode 与模拟器
    private static func developerXcodeRules() -> [CleanRule] {
        [
            CleanRule(
                id: "xcode-derived-data",
                title: "Xcode 编译缓存 (DerivedData)",
                category: .developerXcode,
                risk: .safe,
                action: .trashContents,
                targetPath: "~/Library/Developer/Xcode/DerivedData",
                description: "Xcode 编译索引与中间产物，清理后仅下次首次编译稍慢。",
                advice: "最安全、最常释放数 GB 空间的开发缓存。",
                relatedAppKeywords: ["Xcode"],
                defaultSelected: true
            ),
            CleanRule(
                id: "xcode-ios-device-support",
                title: "iOS 真机调试符号 (iOS DeviceSupport)",
                category: .developerXcode,
                risk: .caution,
                action: .trashContents,
                targetPath: "~/Library/Developer/Xcode/iOS DeviceSupport",
                description: "每次连接不同版本 iPhone 调试时抽取的符号表，动辄 5~15 GB。",
                advice: "清理旧版本无影响；再次连接真机时 Xcode 会自动重新拉取当前版本。",
                relatedAppKeywords: ["Xcode"]
            ),
            CleanRule(
                id: "xcode-archives",
                title: "Xcode 历史打包归档 (Archives)",
                category: .developerXcode,
                risk: .caution,
                action: .trashContents,
                targetPath: "~/Library/Developer/Xcode/Archives",
                description: "历史打出的 .xcarchive 安装包与 dSYM 符号归档。",
                advice: "如果不再需要排查旧版线上崩溃，可将旧归档移至外置硬盘或清理。",
                relatedAppKeywords: ["Xcode"]
            ),
            CleanRule(
                id: "coresimulator-devices",
                title: "iOS 模拟器设备数据 (CoreSimulator/Devices)",
                category: .developerXcode,
                risk: .caution,
                action: .command(
                    executable: "/usr/bin/xcrun",
                    arguments: ["simctl", "delete", "unavailable"],
                    displayCommand: "xcrun simctl delete unavailable"
                ),
                targetPath: "~/Library/Developer/CoreSimulator/Devices",
                description: "各版本 iOS 模拟器内的 App 与系统数据，其中常包含大量已失效的旧模拟器。",
                advice: "点击清理将安全执行官方命令移除不可用的旧模拟器（保留当前可用模拟器）。",
                relatedAppKeywords: ["Simulator", "Xcode"]
            ),
            CleanRule(
                id: "coresimulator-images",
                title: "模拟器镜像安装包 (CoreSimulator/Images)",
                category: .developerXcode,
                risk: .caution,
                action: .inspectOnly,
                targetPath: "/Library/Developer/CoreSimulator/Images",
                description: "下载并挂载的 iOS 模拟器 Runtime 磁盘镜像（.dmg），常单个高达 7~8 GB。",
                advice: "建议在终端运行 `xcrun simctl runtime list` 查看后，用 `xcrun simctl runtime delete <ID>` 安全卸载冗余版本。"
            ),
            CleanRule(
                id: "mobileasset-simulator-runtime",
                title: "系统模拟器运行时资产 (AssetsV2 SimulatorRuntime)",
                category: .developerXcode,
                risk: .protected,
                action: .inspectOnly,
                targetPath: "/System/Library/AssetsV2/com_apple_MobileAsset_iOSSimulatorRuntime",
                description: "macOS 系统托管的 iOS 模拟器运行时资产，是「系统数据」暴涨的头号元凶。",
                advice: "切勿手动 rm 删除！请通过「系统设置 -> 通用 -> 储存空间 -> 开发者」或 `xcrun simctl runtime delete` 移除不需要的 iOS 版本。"
            ),
            CleanRule(
                id: "mobileasset-apple-dev-docs",
                title: "Apple 开发者离线文档资产",
                category: .developerXcode,
                risk: .protected,
                action: .inspectOnly,
                targetPath: "/System/Library/AssetsV2/com_apple_MobileAsset_AppleDeveloperDocumentation",
                description: "系统下载的离线 Apple Developer 文档包。",
                advice: "由系统 MobileAsset 托管，仅作占用透视展示。"
            )
        ]
    }

    // MARK: - 3. AI IDE 与桌面应用数据
    private static func aiAndDesktopAppRules() -> [CleanRule] {
        [
            CleanRule(
                id: "cursor-caches",
                title: "Cursor 可清理缓存与历史快照",
                category: .aiAndDesktopApps,
                risk: .caution,
                action: .trashPath,
                targetPath: "~/Library/Application Support/Cursor/snapshots",
                description: "Cursor 生成的旧版文件快照缓存，会随日常对话持续增长。",
                advice: "建议退出 Cursor 后清理；不会影响你的代码仓库和核心设置。",
                relatedAppKeywords: ["Cursor"]
            ),
            CleanRule(
                id: "cursor-webstorage",
                title: "Cursor WebStorage 与分区缓存",
                category: .aiAndDesktopApps,
                risk: .caution,
                action: .trashPath,
                targetPath: "~/Library/Application Support/Cursor/WebStorage",
                description: "Electron 内置浏览器网页存储缓存。",
                advice: "建议退出 Cursor 后清理。",
                relatedAppKeywords: ["Cursor"]
            ),
            CleanRule(
                id: "cursor-cached-data",
                title: "Cursor 编译脚本缓存 (CachedData)",
                category: .aiAndDesktopApps,
                risk: .safe,
                action: .trashContents,
                targetPath: "~/Library/Application Support/Cursor/CachedData",
                description: "V8 字节码编译缓存，更新版本后会残留旧版本缓存。",
                advice: "建议退出 Cursor 后清理，重启会自动重建。",
                relatedAppKeywords: ["Cursor"],
                defaultSelected: true
            ),
            CleanRule(
                id: "cursor-state-db",
                title: "Cursor 核心状态库 (state.vscdb)",
                category: .aiAndDesktopApps,
                risk: .protected,
                action: .inspectOnly,
                targetPath: "~/Library/Application Support/Cursor/User/globalStorage/state.vscdb",
                description: "保存 Cursor 历史对话上下文、工作区状态的 SQLite 数据库，长期使用会膨胀至数 GB。",
                advice: "禁止直接删除！建议在 Cursor 内删除不需要的旧聊天记录，或退出 Cursor 后先备份再用 `sqlite3 state.vscdb 'VACUUM;'` 压缩。"
            ),
            CleanRule(
                id: "dot-grok-data",
                title: "Grok 本地数据 (~/.grok)",
                category: .aiAndDesktopApps,
                risk: .protected,
                action: .inspectOnly,
                targetPath: "~/.grok",
                description: "隐藏目录 ~/.grok 中的本地模型/缓存/运行数据（计入「系统数据」）。",
                advice: "可点击右侧「在 Finder 中打开」检查内部大文件后按需清理。"
            ),
            CleanRule(
                id: "doubao-app-data",
                title: "豆包 (Doubao) 应用支持数据",
                category: .aiAndDesktopApps,
                risk: .caution,
                action: .inspectOnly,
                targetPath: "~/Library/Application Support/Doubao",
                description: "豆包桌面客户端缓存、离线资源及对话数据。",
                advice: "建议在豆包 App 内设置中清理缓存，或在 Finder 中查看其 Cache 子目录。",
                relatedAppKeywords: ["Doubao", "豆包"]
            ),
            CleanRule(
                id: "trae-cn-data",
                title: "Trae CN 应用支持数据",
                category: .aiAndDesktopApps,
                risk: .caution,
                action: .inspectOnly,
                targetPath: "~/Library/Application Support/Trae CN",
                description: "Trae CN IDE 的插件、缓存和历史状态数据。",
                advice: "若不再使用 Trae CN，可彻底清理其 Application Support 与 ~/.trae-cn。",
                relatedAppKeywords: ["Trae"]
            ),
            CleanRule(
                id: "bilibili-cache",
                title: "哔哩哔哩桌面端数据",
                category: .aiAndDesktopApps,
                risk: .caution,
                action: .inspectOnly,
                targetPath: "~/Library/Application Support/bilibili",
                description: "B 站客户端的视频封面、离线缓存和播放缓存。",
                advice: "建议打开 B 站客户端清理缓存，或直接在 Finder 检查缓存目录。",
                relatedAppKeywords: ["bilibili"]
            ),
            CleanRule(
                id: "postman-data",
                title: "Postman 应用缓存与数据",
                category: .aiAndDesktopApps,
                risk: .caution,
                action: .inspectOnly,
                targetPath: "~/Library/Application Support/Postman",
                description: "Postman 客户端的历史请求日志、Partition 与 Electron 缓存。",
                advice: "账号已云同步的情况下可在 Finder 中清理其 Cache / Partitions 目录。",
                relatedAppKeywords: ["Postman"]
            )
        ]
    }

    // MARK: - 4. 工具链与包管理
    private static func toolchainAndPackageRules() -> [CleanRule] {
        [
            CleanRule(
                id: "npm-cache",
                title: "npm 包缓存 (~/.npm)",
                category: .toolchainsAndPackages,
                risk: .caution,
                action: .trashContents,
                targetPath: "~/.npm",
                description: "Node.js npm 下载的历史依赖包压缩缓存。",
                advice: "清理不影响现有项目 node_modules，下次装包会重新下载。"
            ),
            CleanRule(
                id: "pnpm-store",
                title: "pnpm 依赖存储 (~/Library/pnpm)",
                category: .toolchainsAndPackages,
                risk: .caution,
                action: .inspectOnly,
                targetPath: "~/Library/pnpm",
                description: "pnpm 全局内容寻址存储。",
                advice: "推荐使用 `pnpm store prune` 仅清理未被引用的孤儿包。"
            ),
            CleanRule(
                id: "homebrew-cache",
                title: "Homebrew 下载缓存",
                category: .toolchainsAndPackages,
                risk: .safe,
                action: .trashContents,
                targetPath: "~/Library/Caches/Homebrew",
                description: "brew 安装软件时留下的历史安装包压缩文件。",
                advice: "可安全清理，不影响已安装软件。",
                defaultSelected: true
            ),
            CleanRule(
                id: "platformio-toolchain",
                title: "PlatformIO 嵌入式工具链 (~/.platformio)",
                category: .toolchainsAndPackages,
                risk: .protected,
                action: .inspectOnly,
                targetPath: "~/.platformio",
                description: "嵌入式开发 SDK、编译器和平台包，全部计入「系统数据」。",
                advice: "强烈建议通过「外置盘迁移」功能移至外置 APFS 硬盘并用软链接挂回 ~/.platformio，可立刻释放数 GB 空间！"
            ),
            CleanRule(
                id: "espressif-toolchain",
                title: "ESP-IDF 工具链 (~/.espressif)",
                category: .toolchainsAndPackages,
                risk: .protected,
                action: .inspectOnly,
                targetPath: "~/.espressif",
                description: "乐鑫 ESP32 编译工具链与 Python 环境，计入「系统数据」。",
                advice: "建议通过「外置盘迁移」功能移至外置 APFS 硬盘并用软链接挂回 ~/.espressif，可立刻释放数 GB 空间！"
            ),
            CleanRule(
                id: "user-dot-cache",
                title: "通用开发者缓存 (~/.cache)",
                category: .toolchainsAndPackages,
                risk: .safe,
                action: .trashContents,
                targetPath: "~/.cache",
                description: "Python/uv/HuggingFace/各类 CLI 工具的通用缓存目录。",
                advice: "清理后工具按需重新下载。",
                defaultSelected: false
            ),
            CleanRule(
                id: "gradle-cache",
                title: "Gradle 构建缓存 (~/.gradle/caches)",
                category: .toolchainsAndPackages,
                risk: .caution,
                action: .trashContents,
                targetPath: "~/.gradle/caches",
                description: "Android / Java 项目构建留下的历史依赖与 Daemon 缓存。",
                advice: "清理后下次 Gradle 构建会重新下载依赖。"
            ),
            CleanRule(
                id: "cargo-cache",
                title: "Rust Cargo 源码缓存 (~/.cargo/registry)",
                category: .toolchainsAndPackages,
                risk: .caution,
                action: .trashContents,
                targetPath: "~/.cargo/registry",
                description: "Rust crate 下载缓存。",
                advice: "清理后下次 cargo build 会重新拉取。"
            )
        ]
    }

    // MARK: - 5. 系统数据与升级残留
    private static func systemDataInsightRules() -> [CleanRule] {
        [
            CleanRule(
                id: "relocated-items",
                title: "macOS 升级迁移残留 (Previously Relocated Items)",
                category: .systemDataInsights,
                risk: .caution,
                action: .adminDelete,
                targetPath: "/Users/Shared",
                matchPrefix: "Previously Relocated Items",
                description: "历次升级 macOS 时系统自动备份到 /Users/Shared 的旧配置文件，常堆积数十个目录占数 GB。",
                advice: "若当前系统运行正常且已确认无旧配置需要找回，可提权清理。"
            ),
            CleanRule(
                id: "system-diagnostics",
                title: "系统诊断日志 (/private/var/db/diagnostics)",
                category: .systemDataInsights,
                risk: .protected,
                action: .inspectOnly,
                targetPath: "/private/var/db/diagnostics",
                description: "macOS 统一日志系统（Unified Logging）持续写入的诊断数据，常占 2~5 GB。",
                advice: "系统会自动滚动回收；如需手动释放，可在终端使用 `sudo log erase --all`（建议谨慎使用）。"
            ),
            CleanRule(
                id: "mobileasset-siri-understanding",
                title: "离线 Siri / 翻译 / 语音模型 (/System/Library/AssetsV2)",
                category: .systemDataInsights,
                risk: .protected,
                action: .inspectOnly,
                targetPath: "/System/Library/AssetsV2",
                description: "包含 Siri 理解模型、离线翻译、语音识别、字体包及开发者资产，是「系统数据」的大头。",
                advice: "受系统 SIP 保护不可直接删除。可在「系统设置 -> 通用 -> 语言与地区 -> 翻译语言」和「Siri」中关闭不需要的离线语言包。"
            ),
            CleanRule(
                id: "library-caches-system",
                title: "系统级缓存 (/Library/Caches)",
                category: .systemDataInsights,
                risk: .caution,
                action: .inspectOnly,
                targetPath: "/Library/Caches",
                description: "全局安装软件的系统级缓存目录。",
                advice: "可在 Finder 中按需检查清理。"
            )
        ]
    }
}
