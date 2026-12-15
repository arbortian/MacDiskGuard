import Foundation

actor CleanerExecutor {
    private let auditFileURL: URL

    init() {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        let dir = appSupport.appendingPathComponent("MacDiskGuard", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        self.auditFileURL = dir.appendingPathComponent("audit_logs.json")
    }

    func loadAuditLogs() -> [AuditLogEntry] {
        guard let data = try? Data(contentsOf: auditFileURL),
              let logs = try? JSONDecoder().decode([AuditLogEntry].self, from: data) else {
            return []
        }
        return logs.sorted { $0.timestamp > $1.timestamp }
    }

    private func appendAuditLog(_ entry: AuditLogEntry) {
        var existing = loadAuditLogs()
        existing.insert(entry, at: 0)
        if existing.count > 200 {
            existing = Array(existing.prefix(200))
        }
        if let data = try? JSONEncoder().encode(existing) {
            try? data.write(to: auditFileURL, options: .atomic)
        }
    }

    func clearAuditLogs() {
        try? FileManager.default.removeItem(at: auditFileURL)
    }

    func recordCustomLog(title: String, paths: [String], freedBytes: Int64, succeeded: Bool, message: String) {
        let entry = AuditLogEntry(
            id: UUID(),
            timestamp: Date(),
            title: title,
            paths: paths,
            freedBytes: freedBytes,
            isDryRun: false,
            succeeded: succeeded,
            message: message
        )
        appendAuditLog(entry)
    }

    func clean(item: CleanItem, dryRun: Bool) async -> AuditLogEntry {
        let now = Date()

        if dryRun {
            let entry = AuditLogEntry(
                id: UUID(),
                timestamp: now,
                title: item.title,
                paths: item.paths,
                freedBytes: item.sizeBytes,
                isDryRun: true,
                succeeded: true,
                message: LSync(
                    "[演练模式] 预计可释放 \(ByteFormatter.string(item.sizeBytes))，未修改任何磁盘文件。",
                    "[Dry Run] Estimated \(ByteFormatter.string(item.sizeBytes)) recoverable. No files were modified."
                )
            )
            appendAuditLog(entry)
            return entry
        }

        switch item.action {
        case .inspectOnly:
            let entry = AuditLogEntry(
                id: UUID(),
                timestamp: now,
                title: item.title,
                paths: item.paths,
                freedBytes: 0,
                isDryRun: false,
                succeeded: false,
                message: LSync("该项属于受保护/仅展示类型，已跳过删除。", "Protected / inspect-only item; skipped deletion.")
            )
            appendAuditLog(entry)
            return entry

        case .trashPath:
            return executeTrashPaths(item: item, contentsOnly: false)

        case .trashContents:
            return executeTrashPaths(item: item, contentsOnly: true)

        case .adminDelete:
            return executeAdminDelete(item: item)

        case .command(let executable, let arguments, let displayCommand):
            return executeShellCommand(
                item: item,
                executable: executable,
                arguments: arguments,
                displayCommand: displayCommand
            )
        }
    }

    private func executeTrashPaths(item: CleanItem, contentsOnly: Bool) -> AuditLogEntry {
        let fm = FileManager.default
        let beforeBytes = item.sizeBytes
        var errors: [String] = []
        var trashedCount = 0

        for path in item.paths {
            let url = URL(fileURLWithPath: path)
            if contentsOnly {
                guard let children = try? fm.contentsOfDirectory(
                    at: url,
                    includingPropertiesForKeys: nil,
                    options: []
                ) else {
                    errors.append("无法读取目录：\(path)")
                    continue
                }
                for child in children {
                    do {
                        var resultingURL: NSURL?
                        try fm.trashItem(at: child, resultingItemURL: &resultingURL)
                        trashedCount += 1
                    } catch {
                        errors.append("\(child.lastPathComponent): \(error.localizedDescription)")
                    }
                }
            } else {
                do {
                    var resultingURL: NSURL?
                    try fm.trashItem(at: url, resultingItemURL: &resultingURL)
                    trashedCount += 1
                } catch {
                    errors.append("\(url.lastPathComponent): \(error.localizedDescription)")
                }
            }
        }

        var afterBytes: Int64 = 0
        for path in item.paths {
            afterBytes += ScannerEngine.measurePath(path).sizeBytes
        }
        let freed = max(beforeBytes - afterBytes, 0)

        let succeeded = errors.isEmpty || trashedCount > 0
        let msg: String
        if errors.isEmpty {
            msg = LSync(
                "已安全移入废纸篓（\(trashedCount) 项），释放 \(ByteFormatter.string(freed))。",
                "Moved \(trashedCount) item(s) to Trash, freed \(ByteFormatter.string(freed))."
            )
        } else if trashedCount > 0 {
            msg = LSync(
                "已移入废纸篓 \(trashedCount) 项（释放 \(ByteFormatter.string(freed))），部分系统锁定文件已跳过：\(errors.prefix(2).joined(separator: "; "))",
                "Moved \(trashedCount) item(s) to Trash (freed \(ByteFormatter.string(freed))). Skipped locked files: \(errors.prefix(2).joined(separator: "; "))"
            )
        } else {
            msg = LSync(
                "清理失败：\(errors.prefix(2).joined(separator: "; "))",
                "Cleanup failed: \(errors.prefix(2).joined(separator: "; "))"
            )
        }

        let entry = AuditLogEntry(
            id: UUID(),
            timestamp: Date(),
            title: item.title,
            paths: item.paths,
            freedBytes: freed,
            isDryRun: false,
            succeeded: succeeded,
            message: msg
        )
        appendAuditLog(entry)
        return entry
    }

    private func executeAdminDelete(item: CleanItem) -> AuditLogEntry {
        let beforeBytes = item.sizeBytes
        // 安全护栏：仅允许 /Users/Shared/Previously Relocated Items 开头路径走提权删除
        let safePaths = item.paths.filter { path in
            path.hasPrefix("/Users/Shared/Previously Relocated Items")
        }
        guard !safePaths.isEmpty else {
            let entry = AuditLogEntry(
                id: UUID(),
                timestamp: Date(),
                title: item.title,
                paths: item.paths,
                freedBytes: 0,
                isDryRun: false,
                succeeded: false,
                message: LSync("安全策略拦截：当前路径不在允许的提权白名单内。", "Blocked by safety policy: path is not in the admin whitelist.")
            )
            appendAuditLog(entry)
            return entry
        }

        let escapedPaths = safePaths.map { shellEscape($0) }.joined(separator: " ")
        let shellCmd = "/bin/rm -rf \(escapedPaths)"
        let appleScript = "do shell script \"\(appleScriptEscape(shellCmd))\" with administrator privileges"

        let result = runProcess(executable: "/usr/bin/osascript", arguments: ["-e", appleScript])
        var afterBytes: Int64 = 0
        for path in safePaths {
            afterBytes += ScannerEngine.measurePath(path).sizeBytes
        }
        let freed = max(beforeBytes - afterBytes, 0)

        let entry = AuditLogEntry(
            id: UUID(),
            timestamp: Date(),
            title: item.title,
            paths: safePaths,
            freedBytes: freed,
            isDryRun: false,
            succeeded: result.exitCode == 0,
            message: result.exitCode == 0
                ? LSync("管理员授权清理完成，释放 \(ByteFormatter.string(freed))。", "Admin cleanup completed, freed \(ByteFormatter.string(freed)).")
                : LSync("管理员授权已取消或失败：\(result.stderr.trimmingCharacters(in: .whitespacesAndNewlines))", "Admin authorization cancelled or failed: \(result.stderr.trimmingCharacters(in: .whitespacesAndNewlines))")
        )
        appendAuditLog(entry)
        return entry
    }

    private func executeShellCommand(
        item: CleanItem,
        executable: String,
        arguments: [String],
        displayCommand: String
    ) -> AuditLogEntry {
        let beforeBytes = item.sizeBytes
        let result = runProcess(executable: executable, arguments: arguments)

        var afterBytes: Int64 = 0
        for path in item.paths {
            afterBytes += ScannerEngine.measurePath(path).sizeBytes
        }
        let freed = max(beforeBytes - afterBytes, 0)

        let succeeded = result.exitCode == 0
        let msg = succeeded
            ? LSync("已执行 `\(displayCommand)`，释放 \(ByteFormatter.string(freed))。", "Ran `\(displayCommand)`, freed \(ByteFormatter.string(freed)).")
            : LSync("执行 `\(displayCommand)` 失败：\(result.stderr.trimmingCharacters(in: .whitespacesAndNewlines))", "Failed `\(displayCommand)`: \(result.stderr.trimmingCharacters(in: .whitespacesAndNewlines))")

        let entry = AuditLogEntry(
            id: UUID(),
            timestamp: Date(),
            title: item.title,
            paths: item.paths,
            freedBytes: freed,
            isDryRun: false,
            succeeded: succeeded,
            message: msg
        )
        appendAuditLog(entry)
        return entry
    }

    private func runProcess(executable: String, arguments: [String]) -> (exitCode: Int32, stdout: String, stderr: String) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments

        let outPipe = Pipe()
        let errPipe = Pipe()
        process.standardOutput = outPipe
        process.standardError = errPipe

        do {
            try process.run()
            process.waitUntilExit()
        } catch {
            return (-1, "", error.localizedDescription)
        }

        let outData = outPipe.fileHandleForReading.readDataToEndOfFile()
        let errData = errPipe.fileHandleForReading.readDataToEndOfFile()
        return (
            process.terminationStatus,
            String(data: outData, encoding: .utf8) ?? "",
            String(data: errData, encoding: .utf8) ?? ""
        )
    }

    private func shellEscape(_ value: String) -> String {
        "'" + value.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    private func appleScriptEscape(_ value: String) -> String {
        value
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
    }
}
