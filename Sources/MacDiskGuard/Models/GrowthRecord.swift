import Foundation

struct DirectorySnapshotEntry: Codable, Hashable, Sendable {
    let path: String
    let label: String
    let sizeBytes: Int64
}

struct DiskSnapshot: Identifiable, Codable, Hashable, Sendable {
    let id: UUID
    let timestamp: Date
    let diskUsedBytes: Int64
    let diskAvailableBytes: Int64
    let entries: [DirectorySnapshotEntry]
}

struct GrowthDiffItem: Identifiable, Hashable, Sendable {
    var id: String { path }
    let path: String
    let label: String
    let previousBytes: Int64
    let currentBytes: Int64

    var deltaBytes: Int64 {
        currentBytes - previousBytes
    }
}
