import Foundation

enum OffloadStatus: Hashable, Sendable {
    case local(sizeBytes: Int64)
    case migrated(targetPath: String, isTargetAvailable: Bool, targetSizeBytes: Int64)
    case missing
}

struct OffloadCandidateConfig: Identifiable, Codable, Hashable, Sendable {
    let id: String
    let title: String
    let localPath: String
    let offloadFolderName: String
    let description: String
    let relatedAppKeywords: [String]
    let isCustom: Bool
}

struct OffloadItem: Identifiable, Hashable, Sendable {
    let id: String
    let title: String
    let localPath: String
    let offloadFolderName: String
    let description: String
    let relatedAppKeywords: [String]
    let isCustom: Bool
    let status: OffloadStatus
    let backupPath: String?
    let backupSizeBytes: Int64
    let runningAppNames: [String]

    var isMigrated: Bool {
        if case .migrated = status { return true }
        return false
    }

    var localSizeBytes: Int64 {
        if case .local(let bytes) = status { return bytes }
        return 0
    }

    var migratedSizeBytes: Int64 {
        if case .migrated(_, _, let bytes) = status { return bytes }
        return 0
    }

    var displaySizeBytes: Int64 {
        switch status {
        case .local(let bytes): return bytes
        case .migrated(_, _, let bytes): return bytes
        case .missing: return 0
        }
    }
}

struct OffloadResult: Sendable {
    let succeeded: Bool
    let title: String
    let message: String
    let freedBytes: Int64
}
