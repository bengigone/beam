import Foundation

public enum ProjectDiscovery {
    public static func discoverProjects(homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser) -> [AgentProject] {
        var orderedPaths: [String] = []
        var seen = Set<String>()

        func appendIfValid(_ rawPath: String) {
            let expanded = (rawPath as NSString).expandingTildeInPath
            let standardized = URL(fileURLWithPath: expanded).standardizedFileURL.path
            guard !standardized.isEmpty,
                  seen.insert(standardized).inserted,
                  isUsableProjectPath(standardized) else {
                return
            }
            orderedPaths.append(standardized)
        }

        // 1. T3 custom home config (if present) gives the user's primary workspace first.
        let t3HomeConfig = homeDirectory.appendingPathComponent(".t3-home/home-config.json")
        if let data = try? Data(contentsOf: t3HomeConfig),
           let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let folder = obj["projectFolder"] as? String {
            appendIfValid(folder)
        }

        // 2. Recent Claude Code session working directories (newest modified first).
        let claudeProjectsDir = homeDirectory.appendingPathComponent(".claude/projects")
        if let folders = try? FileManager.default.contentsOfDirectory(
            at: claudeProjectsDir,
            includingPropertiesForKeys: [.contentModificationDateKey],
            options: [.skipsHiddenFiles]
        ) {
            let sorted = folders.sorted { lhs, rhs in
                let lDate = (try? lhs.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
                let rDate = (try? rhs.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
                return lDate > rDate
            }
            for folder in sorted.prefix(20) {
                if let cwd = extractCwdFromClaudeProjectFolder(folder) {
                    appendIfValid(cwd)
                }
            }
        }

        // 3. Claude config project registry (~/.claude.json).
        let claudeConfig = homeDirectory.appendingPathComponent(".claude.json")
        if let data = try? Data(contentsOf: claudeConfig),
           let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let projects = obj["projects"] as? [String: Any] {
            for path in projects.keys.sorted() {
                appendIfValid(path)
            }
        }

        return orderedPaths.prefix(12).map { AgentProject(path: $0) }
    }

    private static func isUsableProjectPath(_ path: String) -> Bool {
        let lower = path.lowercased()
        let ignoredFragments = [
            "/private/tmp",
            "/tmp",
            "/scratch-workspaces/",
            "/.t3/caches/",
            "/worktrees/",
            "/library/application support/",
        ]
        if ignoredFragments.contains(where: { lower.contains($0) }) {
            return false
        }
        var isDir: ObjCBool = false
        return FileManager.default.fileExists(atPath: path, isDirectory: &isDir) && isDir.boolValue
    }

    private static func extractCwdFromClaudeProjectFolder(_ folder: URL) -> String? {
        guard let files = try? FileManager.default.contentsOfDirectory(
            at: folder,
            includingPropertiesForKeys: [.contentModificationDateKey],
            options: [.skipsHiddenFiles]
        ) else {
            return nil
        }
        let jsonlFiles = files
            .filter { $0.pathExtension == "jsonl" }
            .sorted { lhs, rhs in
                let lDate = (try? lhs.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
                let rDate = (try? rhs.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
                return lDate > rDate
            }

        for file in jsonlFiles.prefix(3) {
            guard let handle = try? FileHandle(forReadingFrom: file) else { continue }
            defer { try? handle.close() }
            let chunk = handle.readData(ofLength: 16_384)
            guard let text = String(data: chunk, encoding: .utf8) else { continue }
            for line in text.split(separator: "\n").prefix(20) {
                guard let lineData = line.data(using: .utf8),
                      let obj = try? JSONSerialization.jsonObject(with: lineData) as? [String: Any],
                      let cwd = obj["cwd"] as? String,
                      !cwd.isEmpty else {
                    continue
                }
                return cwd
            }
        }
        return nil
    }
}
