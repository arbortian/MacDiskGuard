import AppKit
import Foundation

enum DiskUsageService {
    static func fetchOverview() -> DiskOverview {
        let rootURL = URL(fileURLWithPath: "/")
        let keys: Set<URLResourceKey> = [
            .volumeNameKey,
            .volumeTotalCapacityKey,
            .volumeAvailableCapacityKey,
            .volumeAvailableCapacityForImportantUsageKey
        ]

        let values = try? rootURL.resourceValues(forKeys: keys)
        let name = values?.volumeName ?? "Macintosh HD"
        let total = Int64(values?.volumeTotalCapacity ?? 0)
        let importantAvail = values?.volumeAvailableCapacityForImportantUsage ?? Int64(values?.volumeAvailableCapacity ?? 0)
        let rawAvail = Int64(values?.volumeAvailableCapacity ?? 0)
        let effectiveAvail = importantAvail > 0 ? importantAvail : rawAvail
        let used = max(total - effectiveAvail, 0)

        let externals = fetchExternalVolumes()

        return DiskOverview(
            volumeName: name,
            totalBytes: total,
            availableBytes: rawAvail > 0 ? rawAvail : effectiveAvail,
            importantAvailableBytes: effectiveAvail,
            usedBytes: used,
            externalVolumes: externals
        )
    }

    static func fetchExternalVolumes() -> [ExternalVolumeInfo] {
        let keys: [URLResourceKey] = [
            .volumeNameKey,
            .volumeTotalCapacityKey,
            .volumeAvailableCapacityForImportantUsageKey,
            .volumeAvailableCapacityKey,
            .volumeIsInternalKey,
            .volumeIsRemovableKey,
            .volumeIsLocalKey,
            .volumeLocalizedFormatDescriptionKey,
            .volumeSupportsSymbolicLinksKey
        ]

        guard let urls = FileManager.default.mountedVolumeURLs(
            includingResourceValuesForKeys: keys,
            options: [.skipHiddenVolumes]
        ) else {
            return []
        }

        var result: [ExternalVolumeInfo] = []
        for url in urls {
            let path = url.path
            guard path.hasPrefix("/Volumes/") else { continue }
            guard let values = try? url.resourceValues(forKeys: Set(keys)) else { continue }
            let total = Int64(values.volumeTotalCapacity ?? 0)
            guard total > 1_000_000_000 else { continue }
            let avail = values.volumeAvailableCapacityForImportantUsage
                ?? Int64(values.volumeAvailableCapacity ?? 0)
            let name = values.volumeName ?? url.lastPathComponent
            let fsFormat = values.volumeLocalizedFormatDescription ?? "Unknown"
            let lowerFS = fsFormat.lowercased()
            let isNonPosixFS = lowerFS.contains("exfat") || lowerFS.contains("fat") || lowerFS.contains("ntfs")
            let supportsSymlinks = (values.volumeSupportsSymbolicLinks ?? false) && !isNonPosixFS
            result.append(
                ExternalVolumeInfo(
                    name: name,
                    path: path,
                    totalBytes: total,
                    availableBytes: avail,
                    fileSystemFormat: fsFormat,
                    supportsPosixSymlinks: supportsSymlinks
                )
            )
        }
        return result.sorted { $0.availableBytes > $1.availableBytes }
    }

    static func hasFullDiskAccess() -> Bool {
        let fm = FileManager.default
        let home = fm.homeDirectoryForCurrentUser.path

        // 1. 最权威检测：直接以只读方式 POSIX open 系统级 TCC.db（未授权时必定返回 EPERM / -1）
        let tccPath = "/Library/Application Support/com.apple.TCC/TCC.db"
        let fd = open(tccPath, O_RDONLY)
        if fd >= 0 {
            close(fd)
            return true
        }

        // 2. 备用检测：直接读取受 TCC 保护的用户目录（不经过 isReadableFile，避免 access() 假阴性）
        let protectedFiles = [
            "\(home)/Library/Safari/Bookmarks.plist",
            "\(home)/Library/Safari/History.db",
            "\(home)/Library/Messages/chat.db"
        ]
        for filePath in protectedFiles {
            let f = open(filePath, O_RDONLY)
            if f >= 0 {
                close(f)
                return true
            }
        }

        let protectedDirs = [
            "\(home)/Library/Mail",
            "\(home)/Library/Safari",
            "\(home)/Library/Messages"
        ]
        for dirPath in protectedDirs {
            if let _ = try? fm.contentsOfDirectory(atPath: dirPath) {
                return true
            }
        }

        return false
    }

    static func openFullDiskAccessSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles") {
            NSWorkspace.shared.open(url)
        }
    }
}
