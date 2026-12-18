import CoreServices
import Foundation

/// 纯本地离线应用简介解析器：
/// 1. 优先匹配内置中英双语常见软件知识库（含风险分级与共享目录告警）
/// 2. 自动读取 .app/Contents/Info.plist、MAS 收据、最近使用时间（Spotlight 元数据）
/// 3. 对已卸载孤儿目录自动嗅探一层子目录与修改日期，辅助用户判断是否可删
enum AppProfileResolver {
    private struct KnownEntry: Sendable {
        let keys: [String]          // 精确匹配（小写 bundleID 或文件夹名）
        let prefixes: [String]      // 前缀匹配（小写）
        let nameZh: String
        let nameEn: String
        let categoryZh: String
        let categoryEn: String
        let summaryZh: String
        let summaryEn: String
        let risk: AppRiskTier
        let warningZh: String?
        let warningEn: String?
        let isSharedVendorDir: Bool

        init(
            keys: [String] = [],
            prefixes: [String] = [],
            nameZh: String,
            nameEn: String,
            categoryZh: String,
            categoryEn: String,
            summaryZh: String,
            summaryEn: String,
            risk: AppRiskTier = .low,
            warningZh: String? = nil,
            warningEn: String? = nil,
            isSharedVendorDir: Bool = false
        ) {
            self.keys = keys
            self.prefixes = prefixes
            self.nameZh = nameZh
            self.nameEn = nameEn
            self.categoryZh = categoryZh
            self.categoryEn = categoryEn
            self.summaryZh = summaryZh
            self.summaryEn = summaryEn
            self.risk = risk
            self.warningZh = warningZh
            self.warningEn = warningEn
            self.isSharedVendorDir = isSharedVendorDir
        }
    }

    // MARK: - 内置常见应用与目录知识库（100% 离线）
    private static let entries: [KnownEntry] = [
        // 社交通讯与办公协作
        KnownEntry(
            keys: ["com.tencent.xinwechat", "wechat", "xinwechat"],
            nameZh: "微信 (WeChat)",
            nameEn: "WeChat",
            categoryZh: "社交通讯",
            categoryEn: "Messaging",
            summaryZh: "腾讯微信桌面客户端。沙盒容器内包含全部本地聊天记录、接收文件、视频图片以及小程序缓存。",
            summaryEn: "Tencent WeChat desktop client. Its container stores chat history, received files, videos/images, and Mini Program caches.",
            risk: .high,
            warningZh: "聊天记录与接收文件默认仅存本地！清理或卸载前务必确认已备份重要记录，建议先使用「一键清理缓存」或外置盘归档。",
            warningEn: "Chat history and received files are stored locally. Back up important conversations before removing container data."
        ),
        KnownEntry(
            keys: ["com.tencent.qq", "qq"],
            nameZh: "QQ",
            nameEn: "Tencent QQ",
            categoryZh: "社交通讯",
            categoryEn: "Messaging",
            summaryZh: "腾讯 QQ 桌面端。容器与数据目录中保存聊天记录、图片视频缓存与接收文件。",
            summaryEn: "Tencent QQ desktop client storing local chat records, media caches, and received files.",
            risk: .medium,
            warningZh: "包含本地聊天记录与接收文件，删除容器数据会导致未云端同步的记录丢失。",
            warningEn: "Contains local chat history and received files; deleting data removes unsynced messages."
        ),
        KnownEntry(
            keys: ["com.tencent.meeting", "com.tencent.wemeet", "wemeet", "tencentmeeting"],
            nameZh: "腾讯会议",
            nameEn: "Tencent Meeting",
            categoryZh: "视频会议",
            categoryEn: "Video Conferencing",
            summaryZh: "腾讯在线视频会议客户端。容器目录通常存放会议缓存、音视频日志、虚拟背景素材及登录状态。",
            summaryEn: "Tencent online video conferencing app. Stores meeting caches, call logs, virtual backgrounds, and session data.",
            risk: .low
        ),
        KnownEntry(
            keys: ["com.alibaba.dingtalkmac", "dingtalk"],
            nameZh: "钉钉 (DingTalk)",
            nameEn: "DingTalk",
            categoryZh: "办公协作",
            categoryEn: "Work & Collaboration",
            summaryZh: "阿里企业即时通讯与协同办公客户端。本地存放消息缓存、文档附件与会议日志。",
            summaryEn: "Alibaba workplace messaging & collaboration client. Caches messages, attachments, and meeting logs locally.",
            risk: .medium
        ),
        KnownEntry(
            keys: ["com.electron.lark", "com.bytedance.lark", "com.feishu.feishu", "lark", "feishu"],
            prefixes: ["com.electron.lark", "com.bytedance.lark"],
            nameZh: "飞书 (Lark)",
            nameEn: "Lark / Feishu",
            categoryZh: "办公协作",
            categoryEn: "Work & Collaboration",
            summaryZh: "字节跳动飞书协同办公软件。本地保存文档离线缓存、消息图片缓存与 Electron 网页数据。",
            summaryEn: "ByteDance collaboration suite. Caches cloud docs, chat media, and Electron web storage locally.",
            risk: .medium
        ),
        KnownEntry(
            keys: ["ru.keepcoder.telegram", "org.telegram.desktop", "telegram"],
            nameZh: "Telegram",
            nameEn: "Telegram",
            categoryZh: "社交通讯",
            categoryEn: "Messaging",
            summaryZh: "Telegram 即时通讯客户端。数据大多云端同步，本地主要占用为下载过的图片、视频与文件缓存。",
            summaryEn: "Cloud-based messaging app. Local storage is mainly cached media and downloaded files.",
            risk: .low
        ),
        KnownEntry(
            keys: ["net.whatsapp.whatsapp", "whatsapp"],
            nameZh: "WhatsApp",
            nameEn: "WhatsApp",
            categoryZh: "社交通讯",
            categoryEn: "Messaging",
            summaryZh: "Meta WhatsApp 桌面端，本地缓存聊天媒体、语音与同步数据库。",
            summaryEn: "WhatsApp desktop client storing synced chat databases and media caches.",
            risk: .medium
        ),
        KnownEntry(
            keys: ["com.tinyspeck.slackmacgap", "slack"],
            nameZh: "Slack",
            nameEn: "Slack",
            categoryZh: "办公协作",
            categoryEn: "Work & Collaboration",
            summaryZh: "团队协作通讯工具（Electron 应用）。消息存于云端，本地主要为浏览器缓存与下载预览。",
            summaryEn: "Team messaging app (Electron). Messages live in the cloud; local data is mostly cache and web storage.",
            risk: .low
        ),
        KnownEntry(
            keys: ["com.hnc.discord", "discord"],
            nameZh: "Discord",
            nameEn: "Discord",
            categoryZh: "社交通讯",
            categoryEn: "Communication",
            summaryZh: "语音与社区聊天客户端。本地主要存放频道图片/视频缓存与 Electron 资源，消息均在云端。",
            summaryEn: "Voice & community chat client. Local storage is mainly media caches; messages are cloud-hosted.",
            risk: .low
        ),
        KnownEntry(
            keys: ["us.zoom.xos", "zoom.us"],
            nameZh: "Zoom",
            nameEn: "Zoom Workplace",
            categoryZh: "视频会议",
            categoryEn: "Video Conferencing",
            summaryZh: "Zoom 视频会议软件。本地存放会议日志、虚拟背景及本地录制文件（若有）。",
            summaryEn: "Zoom video conferencing client. Stores logs, virtual backgrounds, and any local recordings.",
            risk: .low
        ),

        // 影音娱乐与内容
        KnownEntry(
            keys: ["tv.danmaku.bilibilihd", "tv.danmaku.bili", "tv.danmaku.bilianime", "bilibili"],
            prefixes: ["tv.danmaku.bili"],
            nameZh: "哔哩哔哩 (Bilibili)",
            nameEn: "Bilibili",
            categoryZh: "影音娱乐",
            categoryEn: "Video & Entertainment",
            summaryZh: "哔哩哔哩（B站）iPad/Mac 客户端。沙盒容器内通常存放离线缓存视频、弹幕与封面缓存、账号登录态。",
            summaryEn: "Bilibili (B-Site) Mac/iPad video client. Its container typically stores offline video downloads, cover/danmaku caches, and login sessions.",
            risk: .low
        ),
        KnownEntry(
            keys: ["com.tencent.tenvideo", "tenvideo"],
            nameZh: "腾讯视频",
            nameEn: "Tencent Video",
            categoryZh: "影音娱乐",
            categoryEn: "Video & Entertainment",
            summaryZh: "腾讯视频客户端。本地主要为剧集离线缓存与播放器临时文件。",
            summaryEn: "Tencent Video streaming client. Local usage is mainly video caches and offline episodes.",
            risk: .low
        ),
        KnownEntry(
            keys: ["com.iqiyi.player", "com.qiyi.video", "iqiyi"],
            prefixes: ["com.iqiyi", "com.qiyi"],
            nameZh: "爱奇艺 (iQIYI)",
            nameEn: "iQIYI",
            categoryZh: "影音娱乐",
            categoryEn: "Video & Entertainment",
            summaryZh: "爱奇艺视频客户端。本地主要存放离线视频与播放缓冲缓存。",
            summaryEn: "iQIYI streaming client storing playback caches and downloaded videos.",
            risk: .low
        ),
        KnownEntry(
            keys: ["com.tencent.qqmusicmac", "qqmusic"],
            nameZh: "QQ音乐",
            nameEn: "QQ Music",
            categoryZh: "音乐音频",
            categoryEn: "Music",
            summaryZh: "QQ音乐桌面端。本地占用大头通常为无损/高品质歌曲缓存与歌词封面。",
            summaryEn: "QQ Music client. Local storage is largely cached audio tracks and album artwork.",
            risk: .low
        ),
        KnownEntry(
            keys: ["com.netease.163music", "neteasemusic"],
            nameZh: "网易云音乐",
            nameEn: "NetEase Cloud Music",
            categoryZh: "音乐音频",
            categoryEn: "Music",
            summaryZh: "网易云音乐客户端。本地保存听歌缓存、离线下载音乐与封面数据。",
            summaryEn: "NetEase Cloud Music client storing audio cache and downloaded songs.",
            risk: .low
        ),
        KnownEntry(
            keys: ["com.spotify.client", "spotify"],
            nameZh: "Spotify",
            nameEn: "Spotify",
            categoryZh: "音乐音频",
            categoryEn: "Music",
            summaryZh: "Spotify 流媒体音乐客户端。本地主要为流媒体音频缓存与离线歌单。",
            summaryEn: "Spotify streaming client. Local space is mostly audio cache and offline playlists.",
            risk: .low
        ),
        KnownEntry(
            keys: ["com.colliderli.iina", "iina"],
            nameZh: "IINA 播放器",
            nameEn: "IINA Media Player",
            categoryZh: "影音娱乐",
            categoryEn: "Media Player",
            summaryZh: "开源原生 macOS 视频播放器（基于 mpv）。数据目录很小，主要为播放历史与缩略图缓存。",
            summaryEn: "Open-source native macOS video player based on mpv. Stores playback history and thumbnail caches.",
            risk: .low
        ),
        KnownEntry(
            keys: ["org.videolan.vlc", "vlc"],
            nameZh: "VLC 播放器",
            nameEn: "VLC Media Player",
            categoryZh: "影音娱乐",
            categoryEn: "Media Player",
            summaryZh: "跨平台开源多媒体播放器，本地仅保存偏好配置与播放列表缓存。",
            summaryEn: "Cross-platform open-source media player storing preferences and artwork cache.",
            risk: .low
        ),
        KnownEntry(
            keys: ["com.lemon.lvpro", "com.bytedance.jianying", "jianyingpro", "capcut"],
            nameZh: "剪映专业版 (CapCut)",
            nameEn: "CapCut / Jianying Pro",
            categoryZh: "视频剪辑",
            categoryEn: "Video Editing",
            summaryZh: "视频剪辑软件。本地包含剪辑草稿工程、代理素材、特效贴纸包及渲染缓存，极易占用数十 GB。",
            summaryEn: "Video editing suite. Stores project drafts, proxy clips, effect packs, and render caches.",
            risk: .medium,
            warningZh: "删除应用数据可能清除未导出的剪辑草稿和本地素材，请先确认草稿位置。",
            warningEn: "Removing app data may erase unexported video project drafts."
        ),
        KnownEntry(
            keys: ["com.obsproject.obs-studio", "obs-studio"],
            nameZh: "OBS Studio",
            nameEn: "OBS Studio",
            categoryZh: "录屏直播",
            categoryEn: "Streaming & Recording",
            summaryZh: "开源录屏与直播推流软件。应用数据目录保存场景配置、插件与日志。",
            summaryEn: "Open-source screen recording & streaming software storing scenes, profiles, and plugins.",
            risk: .medium
        ),

        // AI 与开发工具
        KnownEntry(
            keys: ["com.todesktop.230313mzl4w4u92", "cursor"],
            nameZh: "Cursor",
            nameEn: "Cursor AI IDE",
            categoryZh: "AI 开发工具",
            categoryEn: "AI Code Editor",
            summaryZh: "基于 VS Code 的 AI 代码编辑器。应用数据内含插件、本地工作区历史、AI 对话状态数据库与 Electron 缓存。",
            summaryEn: "AI-powered code editor based on VS Code. Stores extensions, workspace state databases, chat history, and Electron caches.",
            risk: .medium,
            warningZh: "包含已安装插件、自定义设置和本地 AI 对话记录；只想瘦身建议优先点「一键清理缓存」。",
            warningEn: "Contains extensions, user settings, and local AI chat state. Use \"Clean Cache\" first if you only want to reclaim space."
        ),
        KnownEntry(
            keys: ["com.microsoft.vscode", "code", "vscode"],
            nameZh: "Visual Studio Code",
            nameEn: "Visual Studio Code",
            categoryZh: "开发工具",
            categoryEn: "Code Editor",
            summaryZh: "微软开源代码编辑器。本地存放扩展插件、工作区索引缓存与 Electron 缓存。",
            summaryEn: "Microsoft open-source code editor storing extensions, workspace storage, and Electron caches.",
            risk: .medium
        ),
        KnownEntry(
            keys: ["com.trae.app", "com.icube.trae.cn", "trae", "trae cn"],
            nameZh: "Trae",
            nameEn: "Trae AI IDE",
            categoryZh: "AI 开发工具",
            categoryEn: "AI Code Editor",
            summaryZh: "字节跳动 AI 代码编辑器。应用数据内含插件、对话索引数据库与缓存。",
            summaryEn: "ByteDance AI IDE storing extensions, conversation databases, and caches.",
            risk: .medium
        ),
        KnownEntry(
            keys: ["com.exafunction.windsurf", "windsurf"],
            nameZh: "Windsurf",
            nameEn: "Windsurf AI IDE",
            categoryZh: "AI 开发工具",
            categoryEn: "AI Code Editor",
            summaryZh: "Codeium 出品的 AI 代码编辑器，包含插件、本地状态数据库与缓存。",
            summaryEn: "AI code editor by Codeium storing extensions, local state, and caches.",
            risk: .medium
        ),
        KnownEntry(
            keys: ["com.bytedance.doubao", "doubao"],
            nameZh: "豆包 (Doubao)",
            nameEn: "Doubao AI",
            categoryZh: "AI 助手",
            categoryEn: "AI Assistant",
            summaryZh: "字节跳动豆包 AI 桌面客户端。对话记录在云端，本地主要为浏览器内核与资源缓存。",
            summaryEn: "ByteDance Doubao AI desktop client. Conversations sync to the cloud; local usage is mostly web cache.",
            risk: .low
        ),
        KnownEntry(
            keys: ["com.tencent.imamac", "imamac"],
            nameZh: "ima.copilot",
            nameEn: "ima.copilot",
            categoryZh: "AI 知识库",
            categoryEn: "AI Knowledge Base",
            summaryZh: "腾讯出品的 AI 知识库工作台客户端。本地存放网页内核缓存与文档预览数据。",
            summaryEn: "Tencent AI knowledge workspace client storing web caches and document previews.",
            risk: .low
        ),
        KnownEntry(
            keys: ["com.openai.chat", "chatgpt"],
            nameZh: "ChatGPT",
            nameEn: "ChatGPT",
            categoryZh: "AI 助手",
            categoryEn: "AI Assistant",
            summaryZh: "OpenAI 官方 macOS 客户端。聊天记录存在云端账号中，本地主要为缓存与登录态。",
            summaryEn: "Official OpenAI macOS app. Chats live in your cloud account; local files are caches and session state.",
            risk: .low
        ),
        KnownEntry(
            keys: ["com.anthropic.claudefordesktop", "claude"],
            nameZh: "Claude",
            nameEn: "Claude Desktop",
            categoryZh: "AI 助手",
            categoryEn: "AI Assistant",
            summaryZh: "Anthropic 官方 Claude 桌面端。本地存放 MCP 配置文件（claude_desktop_config.json）与 Electron 缓存。",
            summaryEn: "Anthropic Claude desktop app. Stores local MCP config (claude_desktop_config.json) and Electron caches.",
            risk: .medium
        ),
        KnownEntry(
            keys: ["com.postmanlabs.mac", "postman"],
            nameZh: "Postman",
            nameEn: "Postman",
            categoryZh: "接口调试",
            categoryEn: "API Testing",
            summaryZh: "API 接口调试与测试工具。如果登录了账号集合会云端同步；离线模式下本地保存集合与环境变量。",
            summaryEn: "API testing client. Collections sync to your account when signed in, or stay local in scratchpad mode.",
            risk: .low
        ),
        KnownEntry(
            keys: ["com.docker.docker", "docker"],
            nameZh: "Docker Desktop",
            nameEn: "Docker Desktop",
            categoryZh: "容器与开发",
            categoryEn: "Containers & DevOps",
            summaryZh: "容器运行时桌面端。沙盒容器内含有巨大的 Linux 虚拟磁盘（Docker.raw），存放全部镜像、容器与数据卷。",
            summaryEn: "Container runtime for macOS. Its container holds Docker.raw with all local images, containers, and volumes.",
            risk: .high,
            warningZh: "删除容器目录会彻底清空所有本地 Docker 镜像与数据库卷，请先确认无需保留。",
            warningEn: "Deleting Docker data erases all local images, containers, and volumes."
        ),
        KnownEntry(
            keys: ["com.orbstack.orbstack", "orbstack"],
            nameZh: "OrbStack",
            nameEn: "OrbStack",
            categoryZh: "容器与虚拟机",
            categoryEn: "Containers & Linux VMs",
            summaryZh: "轻量级 macOS Docker 与 Linux 虚拟机运行时。数据目录保存容器镜像、卷与 Linux 虚拟机磁盘。",
            summaryEn: "Fast Docker & Linux VM runtime for macOS storing container volumes and Linux VM disks.",
            risk: .high,
            warningZh: "包含本地 Linux 虚拟机与 Docker 数据卷，卸载前请先备份重要容器数据。",
            warningEn: "Contains Linux VMs and Docker data volumes. Back up important data first."
        ),
        KnownEntry(
            keys: ["com.googlecode.iterm2", "iterm2"],
            nameZh: "iTerm2",
            nameEn: "iTerm2",
            categoryZh: "终端工具",
            categoryEn: "Terminal",
            summaryZh: "macOS 增强终端模拟器，本地主要保存配色方案、Profile 配置与快捷键设置。",
            summaryEn: "Advanced macOS terminal emulator storing profiles, themes, and key bindings.",
            risk: .medium
        ),
        KnownEntry(
            keys: ["dev.warp.warp-stable", "warp"],
            nameZh: "Warp 终端",
            nameEn: "Warp Terminal",
            categoryZh: "终端工具",
            categoryEn: "Terminal",
            summaryZh: "现代化 Rust 编写的 AI 终端工具，本地保存终端配置与日志缓存。",
            summaryEn: "Modern AI-assisted terminal storing preferences, themes, and logs.",
            risk: .low
        ),
        KnownEntry(
            prefixes: ["com.jetbrains."],
            nameZh: "JetBrains IDE",
            nameEn: "JetBrains IDE",
            categoryZh: "开发工具",
            categoryEn: "Developer IDE",
            summaryZh: "JetBrains 系列集成开发环境（如 IntelliJ IDEA / PyCharm / WebStorm / GoLand）。包含索引缓存、插件与代码风格配置。",
            summaryEn: "JetBrains IDE (IntelliJ / PyCharm / WebStorm / GoLand, etc.) storing project indexes, plugins, and settings.",
            risk: .medium
        ),
        KnownEntry(
            keys: ["jetbrains"],
            nameZh: "JetBrains 共享目录",
            nameEn: "JetBrains Shared Data",
            categoryZh: "厂商共享目录",
            categoryEn: "Shared Vendor Folder",
            summaryZh: "所有 JetBrains IDE 共用的插件、配置、索引缓存及 Toolbox 运行时目录。",
            summaryEn: "Shared configuration, plugin, and index folder used by all JetBrains IDEs and Toolbox.",
            risk: .high,
            warningZh: "如果电脑上还装有任何 JetBrains IDE，切勿直接删除整个目录。",
            warningEn: "Shared by all JetBrains IDEs. Do not delete if you still use any JetBrains tool.",
            isSharedVendorDir: true
        ),
        KnownEntry(
            keys: ["com.google.android.studio", "androidstudio"],
            nameZh: "Android Studio",
            nameEn: "Android Studio",
            categoryZh: "移动开发",
            categoryEn: "Mobile Development",
            summaryZh: "Google 官方 Android 开发 IDE，本地存放构建缓存、插件与 SDK 配置。",
            summaryEn: "Official Android IDE storing build caches, plugins, and SDK configuration.",
            risk: .medium
        ),
        KnownEntry(
            keys: ["com.tinyapp.tableplus", "tableplus"],
            nameZh: "TablePlus",
            nameEn: "TablePlus",
            categoryZh: "数据库工具",
            categoryEn: "Database Client",
            summaryZh: "原生多数据库客户端，本地保存数据库连接配置与 SQL 查询历史。",
            summaryEn: "Native database GUI client storing saved connections and query history.",
            risk: .medium
        ),
        KnownEntry(
            prefixes: ["com.prect.navicat", "com.navicat"],
            nameZh: "Navicat",
            nameEn: "Navicat",
            categoryZh: "数据库工具",
            categoryEn: "Database Client",
            summaryZh: "数据库管理客户端，本地保存连接信息、模型与备份脚本。",
            summaryEn: "Database management tool storing connection profiles, models, and backups.",
            risk: .medium
        ),

        // 浏览器与厂商共享目录（关键防误删！）
        KnownEntry(
            keys: ["com.google.chrome", "chrome"],
            nameZh: "Google Chrome",
            nameEn: "Google Chrome",
            categoryZh: "浏览器",
            categoryEn: "Web Browser",
            summaryZh: "Google Chrome 浏览器。数据目录保存书签、扩展程序、登录 Cookie、本地密码及网页缓存。",
            summaryEn: "Google Chrome browser storing bookmarks, extensions, cookies, saved profiles, and web caches.",
            risk: .medium,
            warningZh: "包含浏览器配置文件与扩展；如已登录 Google 账号则书签可云端恢复，否则请先导出书签。",
            warningEn: "Contains browser profiles and extensions. Ensure bookmarks are synced or exported before removing data."
        ),
        KnownEntry(
            keys: ["google"],
            nameZh: "Google 共享数据目录",
            nameEn: "Google Shared Data",
            categoryZh: "厂商共享目录",
            categoryEn: "Shared Vendor Folder",
            summaryZh: "Google 旗下多个软件（Chrome、Google Drive、Google Earth、自动更新组件等）共用的数据或缓存根目录。",
            summaryEn: "Shared root folder used by multiple Google apps (Chrome, Google Drive, Earth, GoogleSoftwareUpdate).",
            risk: .high,
            warningZh: "此目录可能被 Chrome 等已安装的 Google 应用共用！删除前务必点「在 Finder 中打开」确认里面没有正在使用的 Chrome 数据。",
            warningEn: "May be shared by Chrome or Google Drive! Reveal in Finder to inspect subfolders before deleting.",
            isSharedVendorDir: true
        ),
        KnownEntry(
            keys: ["microsoft"],
            nameZh: "Microsoft 共享数据目录",
            nameEn: "Microsoft Shared Data",
            categoryZh: "厂商共享目录",
            categoryEn: "Shared Vendor Folder",
            summaryZh: "微软旗下多个软件（Edge、Office、Teams、AutoUpdate 等）共用的配置与缓存目录。",
            summaryEn: "Shared directory used by Microsoft apps (Edge, Office, Teams, AutoUpdate).",
            risk: .high,
            warningZh: "多个微软应用共用此目录，删除前请先在 Finder 中核对子目录内容。",
            warningEn: "Shared by multiple Microsoft apps. Inspect subfolders in Finder before removing.",
            isSharedVendorDir: true
        ),
        KnownEntry(
            keys: ["adobe"],
            nameZh: "Adobe 共享数据目录",
            nameEn: "Adobe Shared Data",
            categoryZh: "厂商共享目录",
            categoryEn: "Shared Vendor Folder",
            summaryZh: "Adobe Creative Cloud、Photoshop、Premiere 等软件共用的授权、字体与媒体缓存目录。",
            summaryEn: "Shared folder for Adobe Creative Cloud apps, licensing, fonts, and media caches.",
            risk: .high,
            warningZh: "Adobe 全家桶共用此目录，删除可能导致其他 Adobe 软件授权异常或丢失预设。",
            warningEn: "Shared across Adobe Creative Cloud apps; removing it may break licensing or presets.",
            isSharedVendorDir: true
        ),
        KnownEntry(
            keys: ["com.microsoft.edgemac", "microsoft edge"],
            nameZh: "Microsoft Edge",
            nameEn: "Microsoft Edge",
            categoryZh: "浏览器",
            categoryEn: "Web Browser",
            summaryZh: "微软基于 Chromium 的浏览器。本地保存配置文件、扩展插件与网页缓存。",
            summaryEn: "Chromium-based browser by Microsoft storing user profiles, extensions, and caches.",
            risk: .medium
        ),
        KnownEntry(
            keys: ["org.mozilla.firefox", "firefox"],
            nameZh: "Firefox 浏览器",
            nameEn: "Mozilla Firefox",
            categoryZh: "浏览器",
            categoryEn: "Web Browser",
            summaryZh: "Mozilla 开源浏览器，本地存放配置档、书签、插件与网页缓存。",
            summaryEn: "Open-source browser storing profiles, bookmarks, add-ons, and caches.",
            risk: .medium
        ),
        KnownEntry(
            keys: ["company.thebrowser.browser", "arc"],
            nameZh: "Arc 浏览器",
            nameEn: "Arc Browser",
            categoryZh: "浏览器",
            categoryEn: "Web Browser",
            summaryZh: "The Browser Company 推出的现代化浏览器，本地存放 Spaces、扩展和网页缓存。",
            summaryEn: "Modern Chromium-based browser storing Spaces, extensions, and web caches.",
            risk: .medium
        ),
        KnownEntry(
            keys: ["com.brave.browser", "brave"],
            nameZh: "Brave 浏览器",
            nameEn: "Brave Browser",
            categoryZh: "浏览器",
            categoryEn: "Web Browser",
            summaryZh: "注重隐私保护的 Chromium 浏览器，本地存放配置、书签和网页缓存。",
            summaryEn: "Privacy-focused browser storing profiles, bookmarks, and caches.",
            risk: .medium
        ),

        // 虚拟机与外设驱动
        KnownEntry(
            keys: ["com.parallels.desktop.console", "com.parallels.desktop", "parallels"],
            prefixes: ["com.parallels."],
            nameZh: "Parallels Desktop",
            nameEn: "Parallels Desktop",
            categoryZh: "虚拟机",
            categoryEn: "Virtualization",
            summaryZh: "macOS 上运行 Windows / Linux 的主流虚拟机软件。包含软件本体、虚拟机配置与日志（镜像 .pvm 通常位于 ~/Parallels）。",
            summaryEn: "Virtualization app for running Windows/Linux on Mac. Stores runtime, settings, and logs (VM images usually reside in ~/Parallels).",
            risk: .high,
            warningZh: "虚拟化软件含系统扩展与驱动组件，卸载前请先彻底关闭所有运行中的虚拟机。",
            warningEn: "Shut down all running VMs before uninstalling or removing Parallels data."
        ),
        KnownEntry(
            keys: ["com.vmware.fusion", "vmware"],
            nameZh: "VMware Fusion",
            nameEn: "VMware Fusion",
            categoryZh: "虚拟机",
            categoryEn: "Virtualization",
            summaryZh: "VMware 出品的 macOS 虚拟机软件，包含虚拟网络配置与运行时数据。",
            summaryEn: "VMware virtualization suite storing VM configurations and virtual networking data.",
            risk: .high
        ),
        KnownEntry(
            keys: ["com.utmapp.utm", "utm"],
            nameZh: "UTM 虚拟机",
            nameEn: "UTM Virtual Machines",
            categoryZh: "虚拟机",
            categoryEn: "Virtualization",
            summaryZh: "基于 QEMU 的开源 macOS 虚拟机，沙盒容器内通常直接存放体积巨大的虚拟机镜像文件！",
            summaryEn: "Open-source QEMU virtual machine app. Its container often holds your actual multi-GB VM disk images!",
            risk: .high,
            warningZh: "沙盒容器内通常直接存放你的虚拟机系统镜像，删除容器会永久丢失虚拟机文件。",
            warningEn: "Your VM disk images are typically stored inside its container. Back them up first!"
        ),
        KnownEntry(
            keys: ["com.logi.ghub", "lghub", "logitech g hub"],
            prefixes: ["com.logi.ghub", "com.logitech.ghub"],
            nameZh: "罗技 G HUB (Logitech G HUB)",
            nameEn: "Logitech G HUB",
            categoryZh: "外设驱动",
            categoryEn: "Peripheral Driver",
            summaryZh: "罗技游戏鼠标、键盘、耳机、方向盘的官方驱动与配置管理程序。本地保存 DPI、灯效与宏配置。",
            summaryEn: "Official driver & configuration suite for Logitech G mice, keyboards, headsets, and wheels (stores DPI, RGB, and macros).",
            risk: .high,
            warningZh: "属于硬件外设驱动软件；若仍在用罗技 G 系列键鼠，卸载会导致自定义宏和按键映射失效。",
            warningEn: "Hardware peripheral driver. Uninstalling disables custom macros, DPI profiles, and lighting for Logitech G gear."
        ),
        KnownEntry(
            keys: ["com.logi.optionsplus", "logioptionsplus"],
            prefixes: ["com.logi.options"],
            nameZh: "罗技 Options+",
            nameEn: "Logi Options+",
            categoryZh: "外设驱动",
            categoryEn: "Peripheral Driver",
            summaryZh: "罗技办公键鼠（MX Master / MX Keys 等）官方配置与驱动软件，保存手势与自定义按键配置。",
            summaryEn: "Official driver for Logitech MX mice & keyboards storing gestures and custom button mappings.",
            risk: .high,
            warningZh: "仍在用罗技 MX 系列外设时不建议卸载，否则自定义滚轮与按键功能会失效。",
            warningEn: "Uninstalling disables custom shortcuts and gestures for Logitech MX peripherals."
        ),

        // 网络代理与效率工具
        KnownEntry(
            keys: ["sslink", "com.sslink", "com.sslink.mac"],
            prefixes: ["com.sslink", "io.sslink"],
            nameZh: "Sslink",
            nameEn: "Sslink",
            categoryZh: "网络工具",
            categoryEn: "Network & Proxy",
            summaryZh: "网络代理/加速客户端软件。本地存放订阅节点配置、规则缓存与连接日志。",
            summaryEn: "Network proxy / acceleration client storing subscription profiles, rule caches, and logs.",
            risk: .medium,
            warningZh: "卸载前请先断开代理并关闭系统代理设置，避免卸载后网页暂时无法访问。",
            warningEn: "Disable system proxy inside the app before uninstalling to avoid temporary connectivity issues."
        ),
        KnownEntry(
            keys: ["com.nssurge.surge-mac", "surge"],
            nameZh: "Surge",
            nameEn: "Surge for Mac",
            categoryZh: "网络工具",
            categoryEn: "Network & Proxy",
            summaryZh: "macOS 高级网络调试与代理工具，包含规则配置与抓包历史。",
            summaryEn: "Advanced macOS network debugging and proxy tool storing profiles and rule sets.",
            risk: .medium
        ),
        KnownEntry(
            keys: ["com.raycast.macos", "raycast"],
            nameZh: "Raycast",
            nameEn: "Raycast",
            categoryZh: "效率启动器",
            categoryEn: "Productivity Launcher",
            summaryZh: "macOS 效率启动器，本地保存已安装的扩展脚本、剪贴板历史与自定义快捷指令。",
            summaryEn: "macOS productivity launcher storing extensions, clipboard history, and snippets.",
            risk: .medium
        ),
        KnownEntry(
            keys: ["notion.id", "notion"],
            nameZh: "Notion",
            nameEn: "Notion",
            categoryZh: "笔记知识库",
            categoryEn: "Notes & Workspace",
            summaryZh: "云端笔记与协作知识库。文档均存云端，本地主要为页面离线缓存与 Electron 资源。",
            summaryEn: "Cloud workspace & notes app. Content lives in the cloud; local data is mostly cache.",
            risk: .low
        ),
        KnownEntry(
            keys: ["md.obsidian", "obsidian"],
            nameZh: "Obsidian",
            nameEn: "Obsidian",
            categoryZh: "笔记知识库",
            categoryEn: "Knowledge Base",
            summaryZh: "本地 Markdown 知识库软件。你的笔记库保存在自选文件夹，这里主要为应用配置与索引缓存。",
            summaryEn: "Local-first Markdown knowledge app. Your vaults stay in your chosen folder; app data holds preferences & caches.",
            risk: .medium
        ),
        KnownEntry(
            keys: ["com.kingsoft.wpsoffice.mac", "wpsoffice"],
            nameZh: "WPS Office",
            nameEn: "WPS Office",
            categoryZh: "办公文档",
            categoryEn: "Office Suite",
            summaryZh: "金山办公套件（文字/表格/演示/PDF）。本地存放文档自动备份、模板缓存与云文档缓存。",
            summaryEn: "Kingsoft Office suite storing document auto-backups, template caches, and cloud doc caches.",
            risk: .medium
        ),
        KnownEntry(
            keys: ["com.baidu.netdisk-mac", "com.baidu.netdisk", "baidunetdisk"],
            nameZh: "百度网盘",
            nameEn: "Baidu Netdisk",
            categoryZh: "云盘传输",
            categoryEn: "Cloud Storage",
            summaryZh: "百度网盘桌面客户端。本地保存传输任务列表、缩略图缓存与运行日志。",
            summaryEn: "Baidu Netdisk desktop client storing transfer history, thumbnail caches, and logs.",
            risk: .low
        ),
        KnownEntry(
            keys: ["com.alicloud.smartdrive", "adrive"],
            nameZh: "阿里云盘",
            nameEn: "Aliyun Drive",
            categoryZh: "云盘传输",
            categoryEn: "Cloud Storage",
            summaryZh: "阿里云盘客户端，本地存放预览缓存与传输记录。",
            summaryEn: "Aliyun Drive desktop client storing preview caches and transfer logs.",
            risk: .low
        ),
        KnownEntry(
            keys: ["com.xunlei.thunder", "thunder"],
            nameZh: "迅雷 (Thunder)",
            nameEn: "Thunder Downloader",
            categoryZh: "下载工具",
            categoryEn: "Download Manager",
            summaryZh: "下载加速客户端，本地存放任务记录与临时缓冲数据。",
            summaryEn: "Download manager storing task records and temporary cache.",
            risk: .low
        ),
        KnownEntry(
            keys: ["com.figma.desktop", "figma"],
            nameZh: "Figma",
            nameEn: "Figma",
            categoryZh: "设计工具",
            categoryEn: "Design",
            summaryZh: "云端界面设计协作工具。设计稿存在云端，本地主要为画布缓存与本地字体服务。",
            summaryEn: "Cloud UI design tool. Designs live in the cloud; local data is canvas cache and font helper.",
            risk: .low
        ),
        KnownEntry(
            keys: ["com.bohemiancoding.sketch3", "sketch"],
            nameZh: "Sketch",
            nameEn: "Sketch",
            categoryZh: "设计工具",
            categoryEn: "Design",
            summaryZh: "macOS 原生 UI 设计软件，本地存放插件、组件库缓存与偏好配置。",
            summaryEn: "Native macOS UI design app storing plugins, library caches, and settings.",
            risk: .medium
        ),
        KnownEntry(
            prefixes: ["com.adobe."],
            nameZh: "Adobe 创意软件",
            nameEn: "Adobe Creative App",
            categoryZh: "创意设计",
            categoryEn: "Creative & Design",
            summaryZh: "Adobe 系列专业设计/影音软件，本地可能包含笔刷预设、插件与暂存盘缓存。",
            summaryEn: "Adobe creative application storing presets, plugins, and scratch/media caches.",
            risk: .medium
        ),
        KnownEntry(
            prefixes: ["com.microsoft.word", "com.microsoft.excel", "com.microsoft.powerpoint", "com.microsoft.outlook", "com.microsoft.onenote"],
            nameZh: "Microsoft Office",
            nameEn: "Microsoft Office",
            categoryZh: "办公文档",
            categoryEn: "Office Suite",
            summaryZh: "微软 Office 办公组件，沙盒容器内包含模板、自动恢复文档及本地邮件/笔记缓存。",
            summaryEn: "Microsoft Office app storing templates, AutoRecovery files, and cached mail/notes.",
            risk: .medium
        ),
        KnownEntry(
            keys: ["com.1password.1password", "com.agilebits.onepassword7"],
            prefixes: ["com.1password", "com.agilebits.onepassword"],
            nameZh: "1Password",
            nameEn: "1Password",
            categoryZh: "密码管理",
            categoryEn: "Password Manager",
            summaryZh: "密码管理器。本地保存加密后的保险库缓存与浏览器扩展连接配置。",
            summaryEn: "Password manager storing encrypted local vault caches and browser extension data.",
            risk: .high,
            warningZh: "涉及账号密码与密钥管理，卸载前请确保已保存好主密码与 Secret Key。",
            warningEn: "Ensure you have your master password and Secret Key backed up before uninstalling."
        ),
        KnownEntry(
            keys: ["com.sogou.inputmethod.sogou", "com.tencent.wetype"],
            prefixes: ["com.sogou.inputmethod", "com.tencent.wetype"],
            nameZh: "第三方输入法",
            nameEn: "Third-Party Input Method",
            categoryZh: "系统输入法",
            categoryEn: "Input Method",
            summaryZh: "中文输入法组件，包含个人词库、皮肤与输入习惯数据。",
            summaryEn: "Input method engine storing personal dictionaries and typing history.",
            risk: .high,
            warningZh: "属于输入法组件，建议先在系统设置→键盘中切换回系统输入法再清理或卸载。",
            warningEn: "Switch back to the system input method in System Settings before uninstalling."
        ),
        KnownEntry(
            keys: ["com.apple.dt.xcode"],
            nameZh: "Xcode",
            nameEn: "Xcode",
            categoryZh: "苹果官方开发工具",
            categoryEn: "Apple Developer IDE",
            summaryZh: "Apple 官方开发套件。占用大头通常位于 DerivedData、Archives 与模拟器运行时，建议到「专项清理」或「外置盘迁移」单独瘦身。",
            summaryEn: "Official Apple IDE. Use Smart Clean or External Offload to trim DerivedData, Archives, and Simulator runtimes.",
            risk: .high
        )
    ]

    // MARK: - 系统分类 UTI 映射
    private static let categoryUTIMap: [String: (zh: String, en: String)] = [
        "public.app-category.developer-tools": ("开发工具", "Developer Tools"),
        "public.app-category.productivity": ("效率工具", "Productivity"),
        "public.app-category.utilities": ("实用工具", "Utilities"),
        "public.app-category.social-networking": ("社交通讯", "Social Networking"),
        "public.app-category.entertainment": ("影音娱乐", "Entertainment"),
        "public.app-category.video": ("视频应用", "Video"),
        "public.app-category.music": ("音乐音频", "Music"),
        "public.app-category.graphics-design": ("图形设计", "Graphics & Design"),
        "public.app-category.photography": ("摄影修图", "Photography"),
        "public.app-category.business": ("商务办公", "Business"),
        "public.app-category.education": ("教育学习", "Education"),
        "public.app-category.finance": ("财务金融", "Finance"),
        "public.app-category.games": ("游戏娱乐", "Games"),
        "public.app-category.reference": ("参考辞典", "Reference"),
        "public.app-category.news": ("新闻阅读", "News")
    ]

    // MARK: - 已安装 App 简介解析
    nonisolated static func resolveInstalled(
        name: String,
        bundleID: String,
        appPath: String,
        infoDict: NSDictionary?
    ) -> AppProfileInfo {
        let lowerID = bundleID.lowercased()
        let lowerName = name.lowercased()
        let matched = findMatch(lowerID: lowerID, lowerName: lowerName)

        let version = (infoDict?["CFBundleShortVersionString"] as? String)
            ?? (infoDict?["CFBundleVersion"] as? String)
        let copyright = cleanCopyright(infoDict?["NSHumanReadableCopyright"] as? String)
        let utiCategory = (infoDict?["LSApplicationCategoryType"] as? String).flatMap { categoryUTIMap[$0] }

        let masReceiptPath = (appPath as NSString).appendingPathComponent("Contents/_MASReceipt/receipt")
        let isMAS = FileManager.default.fileExists(atPath: masReceiptPath)
        let isAppleSystem = lowerID.hasPrefix("com.apple.") || appPath.hasPrefix("/System/")

        let sourceZh: String
        let sourceEn: String
        if isAppleSystem {
            sourceZh = "Apple 系统内置"
            sourceEn = "Apple System"
        } else if isMAS {
            sourceZh = "Mac App Store"
            sourceEn = "Mac App Store"
        } else {
            sourceZh = "第三方应用"
            sourceEn = "Third-Party"
        }

        let lastUsed = queryLastUsedDate(forPath: appPath)

        if let m = matched {
            return AppProfileInfo(
                friendlyNameZh: name.isEmpty ? m.nameZh : nil,
                friendlyNameEn: name.isEmpty ? m.nameEn : nil,
                categoryZh: m.categoryZh,
                categoryEn: m.categoryEn,
                summaryZh: m.summaryZh,
                summaryEn: m.summaryEn,
                riskTier: isAppleSystem ? .high : m.risk,
                warningZh: m.warningZh,
                warningEn: m.warningEn,
                isRecognized: true,
                isSharedVendorDir: m.isSharedVendorDir,
                version: version,
                developer: copyright,
                sourceLabelZh: sourceZh,
                sourceLabelEn: sourceEn,
                lastUsedDate: lastUsed,
                lastModifiedDate: nil,
                subDirectoryHints: []
            )
        }

        // 未命中内置词库：结合 Info.plist 与反向域名生成客观简介
        let catZh = utiCategory?.zh ?? (isAppleSystem ? "系统应用" : "桌面应用")
        let catEn = utiCategory?.en ?? (isAppleSystem ? "System App" : "Desktop App")
        let vendorHint = inferVendorFromBundleID(bundleID)

        let summaryZh: String
        let summaryEn: String
        if isAppleSystem {
            summaryZh = "macOS 系统自带的 Apple 应用，受系统完整性保护（SIP），仅供空间透视查看，不可卸载。"
            summaryEn = "Built-in Apple macOS application protected by System Integrity Protection (SIP). Displayed for inspection only."
        } else if let vendorHint {
            summaryZh = "已安装的\(catZh)（来源：\(sourceZh)，包标识前缀 \(vendorHint)）。未收录于内置词库，可结合下方关联目录与「上次使用时间」判断是否需要保留或卸载。"
            summaryEn = "Installed \(catEn.lowercased()) (\(sourceEn), vendor prefix \(vendorHint)). Not in the built-in catalog—review its locations and last-used time before uninstalling."
        } else {
            summaryZh = "已安装的\(catZh)（来源：\(sourceZh)）。未收录于内置词库，可结合下方关联目录与「上次使用时间」判断是否需要保留或卸载。"
            summaryEn = "Installed \(catEn.lowercased()) (\(sourceEn)). Not in the built-in catalog—review its locations and last-used time before uninstalling."
        }

        return AppProfileInfo(
            friendlyNameZh: nil,
            friendlyNameEn: nil,
            categoryZh: catZh,
            categoryEn: catEn,
            summaryZh: summaryZh,
            summaryEn: summaryEn,
            riskTier: isAppleSystem ? .high : .medium,
            warningZh: nil,
            warningEn: nil,
            isRecognized: false,
            isSharedVendorDir: false,
            version: version,
            developer: copyright,
            sourceLabelZh: sourceZh,
            sourceLabelEn: sourceEn,
            lastUsedDate: lastUsed,
            lastModifiedDate: nil,
            subDirectoryHints: []
        )
    }

    // MARK: - 已卸载孤儿残留简介解析
    nonisolated static func resolveOrphan(
        key: String,
        displayName: String,
        paths: [String]
    ) -> AppProfileInfo {
        let lowerKey = key.lowercased()
        let lowerName = displayName.lowercased()
        let matched = findMatch(lowerID: lowerKey, lowerName: lowerName)

        let subHints = inspectSubDirectoryHints(paths: paths)
        let lastMod = newestModificationDate(paths: paths)

        if let m = matched {
            let extraWarningZh: String?
            let extraWarningEn: String?
            if m.isSharedVendorDir && !subHints.isEmpty {
                let joined = subHints.joined(separator: "、")
                extraWarningZh = (m.warningZh ?? "") + " 检测到内部子目录：\(joined)。"
                extraWarningEn = (m.warningEn ?? "") + " Detected subfolders: \(subHints.joined(separator: ", "))."
            } else {
                extraWarningZh = m.warningZh
                extraWarningEn = m.warningEn
            }

            return AppProfileInfo(
                friendlyNameZh: m.nameZh,
                friendlyNameEn: m.nameEn,
                categoryZh: m.categoryZh,
                categoryEn: m.categoryEn,
                summaryZh: m.summaryZh,
                summaryEn: m.summaryEn,
                riskTier: m.risk,
                warningZh: extraWarningZh,
                warningEn: extraWarningEn,
                isRecognized: true,
                isSharedVendorDir: m.isSharedVendorDir,
                version: nil,
                developer: nil,
                sourceLabelZh: m.isSharedVendorDir ? "共享/未匹配目录" : "已卸载应用残留",
                sourceLabelEn: m.isSharedVendorDir ? "Shared / Unmatched Folder" : "Uninstalled Leftover",
                lastUsedDate: nil,
                lastModifiedDate: lastMod,
                subDirectoryHints: subHints
            )
        }

        // 未命中词库：尝试从反向域名或目录名给出客观线索
        let vendorHint = inferVendorFromBundleID(key)
        let summaryZh: String
        let summaryEn: String
        if let vendorHint {
            summaryZh = "在 /Applications 中未找到对应 App 本体，推测来自厂商/标识「\(vendorHint)」的残留数据（或非标准路径安装的软件数据）。"
            summaryEn = "No matching app found in /Applications. Appears to be leftover data associated with \"\(vendorHint)\" (or an app stored outside /Applications)."
        } else {
            summaryZh = "在 /Applications 中未找到同名 App 本体，可能是已卸载软件的残留目录，或某个绿色软件/命令行工具的本地数据。"
            summaryEn = "No matching app found in /Applications. Likely leftover data from an uninstalled app, or data for a CLI/portable tool."
        }

        return AppProfileInfo(
            friendlyNameZh: nil,
            friendlyNameEn: nil,
            categoryZh: "未识别残留",
            categoryEn: "Unrecognized Data",
            summaryZh: summaryZh,
            summaryEn: summaryEn,
            riskTier: .medium,
            warningZh: "未在内置词库中精确识别。建议先点下方「在 Finder 中打开」确认内部文件，或点右上角「联网查询」核实后再移入废纸篓。",
            warningEn: "Not in the built-in catalog. Click \"Reveal in Finder\" or \"Look up online\" to verify before moving to Trash.",
            isRecognized: false,
            isSharedVendorDir: false,
            version: nil,
            developer: nil,
            sourceLabelZh: "未匹配目录",
            sourceLabelEn: "Unmatched Folder",
            lastUsedDate: nil,
            lastModifiedDate: lastMod,
            subDirectoryHints: subHints
        )
    }

    // MARK: - 内部匹配与元数据辅助
    private nonisolated static func findMatch(lowerID: String, lowerName: String) -> KnownEntry? {
        for entry in entries {
            if entry.keys.contains(lowerID) || entry.keys.contains(lowerName) {
                return entry
            }
        }
        for entry in entries {
            for prefix in entry.prefixes {
                if lowerID.hasPrefix(prefix) || lowerName.hasPrefix(prefix) {
                    return entry
                }
            }
        }
        return nil
    }

    private nonisolated static func inferVendorFromBundleID(_ raw: String) -> String? {
        let parts = raw.split(separator: ".").map(String.init)
        guard parts.count >= 2 else { return nil }
        let tlds: Set<String> = ["com", "org", "net", "io", "tv", "cn", "app", "dev", "me", "co", "ru", "md", "us"]
        if tlds.contains(parts[0].lowercased()) {
            return parts.dropFirst().prefix(2).joined(separator: " / ")
        }
        return parts.prefix(2).joined(separator: " / ")
    }

    private nonisolated static func cleanCopyright(_ raw: String?) -> String? {
        guard let raw else { return nil }
        let trimmed = raw
            .replacingOccurrences(of: "\n", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        return trimmed.count > 90 ? String(trimmed.prefix(90)) + "…" : trimmed
    }

    private nonisolated static func queryLastUsedDate(forPath path: String) -> Date? {
        let url = URL(fileURLWithPath: path)
        if let mdItem = MDItemCreateWithURL(kCFAllocatorDefault, url as CFURL),
           let value = MDItemCopyAttribute(mdItem, kMDItemLastUsedDate) as? Date {
            return value
        }
        let values = try? url.resourceValues(forKeys: [.contentAccessDateKey])
        return values?.contentAccessDate
    }

    private nonisolated static func newestModificationDate(paths: [String]) -> Date? {
        var newest: Date?
        for path in paths {
            let url = URL(fileURLWithPath: path)
            if let date = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate {
                if newest == nil || date > newest! {
                    newest = date
                }
            }
        }
        return newest
    }

    private nonisolated static func inspectSubDirectoryHints(paths: [String]) -> [String] {
        let fm = FileManager.default
        var hints: [String] = []
        var seen = Set<String>()
        for path in paths {
            // 沙盒容器直接看 Data/Library/Application Support 或跳过标准 Data 壳
            let inspectPath: String
            if path.contains("/Library/Containers/") {
                let inner = (path as NSString).appendingPathComponent("Data/Documents")
                inspectPath = fm.fileExists(atPath: inner) ? inner : path
            } else {
                inspectPath = path
            }
            guard let children = try? fm.contentsOfDirectory(atPath: inspectPath) else { continue }
            for name in children.sorted() {
                if name.hasPrefix(".") { continue }
                if name == "Data" || name == "Container.plist" { continue }
                if seen.insert(name.lowercased()).inserted {
                    hints.append(name)
                    if hints.count >= 6 { return hints }
                }
            }
        }
        return hints
    }
}
