import AppKit
import Foundation

public struct ClaudeAgentRow: Decodable, Sendable {
    public let sessionId: String
    public let cwd: String
    public let name: String?
    public let status: String?
    public let kind: String?
    public let startedAt: Double?

    public init(
        sessionId: String,
        cwd: String,
        name: String? = nil,
        status: String? = nil,
        kind: String? = nil,
        startedAt: Double? = nil
    ) {
        self.sessionId = sessionId
        self.cwd = cwd
        self.name = name
        self.status = status
        self.kind = kind
        self.startedAt = startedAt
    }
}

public struct ClaudeLocalSession: Equatable, Sendable {
    public let sessionId: String
    public let cwd: String
    public let title: String
    public let modifiedAt: Date

    public init(sessionId: String, cwd: String, title: String, modifiedAt: Date) {
        self.sessionId = sessionId
        self.cwd = cwd
        self.title = title
        self.modifiedAt = modifiedAt
    }
}

public struct ClaudeCodeTarget: TargetAdapter {
    public let kind: TargetKind = .claudeCode

    public init() {}

    public func healthCheck(projects: [AgentProject]) async -> TargetHealth {
        guard let binary = ProcessRunner.resolveExecutable("claude") else {
            return TargetHealth(target: .claudeCode, isAvailable: false, detail: "`claude` CLI not found in PATH")
        }
        return TargetHealth(target: .claudeCode, isAvailable: true, detail: "Claude Code ready (\(binary))")
    }

    public func loadDestinations(settings: BeamSettings) async -> [AgentDestination] {
        guard ProcessRunner.resolveExecutable("claude") != nil else { return [] }

        var destinations: [AgentDestination] = []

        for project in settings.projects.prefix(6) {
            destinations.append(
                AgentDestination(
                    id: "claude-code:new-bg:\(project.path)",
                    target: .claudeCode,
                    title: "New Claude Code (bg) · \(project.name)",
                    subtitle: "Run in background at \(abbreviateHome(project.path))",
                    badge: "New",
                    isNewAction: true,
                    mode: .newClaudeCodeBackground(project: project)
                )
            )
            destinations.append(
                AgentDestination(
                    id: "claude-code:new-cli:\(project.path)",
                    target: .claudeCode,
                    title: "Open Claude Code Terminal · \(project.name)",
                    subtitle: "Launch interactive CLI in \(abbreviateHome(project.path))",
                    badge: "Terminal",
                    isNewAction: true,
                    mode: .newClaudeCodeTerminal(project: project)
                )
            )
        }

        let liveAgents = await Self.listRunningAgents()
        let recentLocal = Self.scanRecentLocalSessions(limit: 18)

        var seenIds = Set<String>()
        var sessionDestinations: [AgentDestination] = []

        for agent in liveAgents {
            guard seenIds.insert(agent.sessionId).inserted else { continue }
            let projectName = URL(fileURLWithPath: agent.cwd).lastPathComponent
            let title = (agent.name?.isEmpty == false) ? agent.name! : "Claude session · \(projectName)"
            let startedDate = agent.startedAt.map { Date(timeIntervalSince1970: $0 > 1e12 ? $0 / 1000.0 : $0) }
            let isBusy = agent.status == "busy" || agent.status == "running"

            sessionDestinations.append(
                AgentDestination(
                    id: "claude-code:session:\(agent.sessionId)",
                    target: .claudeCode,
                    title: title,
                    subtitle: "\(projectName) · \(agent.kind ?? "session")",
                    badge: isBusy ? "Live" : (agent.status?.capitalized ?? "Active"),
                    isNewAction: false,
                    isActive: isBusy,
                    updatedAt: startedDate ?? Date(),
                    mode: .existingClaudeCodeSession(
                        sessionId: agent.sessionId,
                        cwd: agent.cwd,
                        isRunning: isBusy
                    )
                )
            )
        }

        for local in recentLocal {
            guard seenIds.insert(local.sessionId).inserted else { continue }
            let projectName = URL(fileURLWithPath: local.cwd).lastPathComponent
            sessionDestinations.append(
                AgentDestination(
                    id: "claude-code:session:\(local.sessionId)",
                    target: .claudeCode,
                    title: local.title,
                    subtitle: "\(projectName) · \(Self.relativeTime(local.modifiedAt))",
                    badge: "Resume",
                    isNewAction: false,
                    isActive: false,
                    updatedAt: local.modifiedAt,
                    mode: .existingClaudeCodeSession(
                        sessionId: local.sessionId,
                        cwd: local.cwd,
                        isRunning: false
                    )
                )
            )
        }

        destinations.append(contentsOf: sessionDestinations)
        return destinations
    }

    public func send(destination: AgentDestination, prompt: String, openAfterSend: Bool) async throws -> DispatchResult {
        switch destination.mode {
        case .newClaudeCodeBackground(let project):
            let output = try await ProcessRunner.run(
                executable: "claude",
                arguments: ["--bg", "--", prompt],
                workingDirectory: project.path,
                timeoutSeconds: 15
            )
            guard output.exitCode == 0 else {
                throw ProcessError.failed(command: "claude --bg", exitCode: output.exitCode, stderr: output.stderr)
            }
            let sessionId = output.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
            let suffix = sessionId.isEmpty ? "" : " (\(sessionId.prefix(8)))"
            return DispatchResult(summary: "Started Claude Code in \(project.name)\(suffix)")

        case .newClaudeCodeTerminal(let project):
            guard let url = Self.buildTerminalDeepLink(prompt: prompt, cwd: project.path) else {
                throw BeamDispatchError.invalidURL
            }
            return DispatchResult(
                summary: "Opened Claude Code terminal in \(project.name)",
                openURL: url,
                autoOpen: true
            )

        case .existingClaudeCodeSession(let sessionId, let cwd, let isRunning):
            let output = try await ProcessRunner.run(
                executable: "claude",
                arguments: ["--bg", "--resume", sessionId, "--", prompt],
                workingDirectory: FileManager.default.fileExists(atPath: cwd) ? cwd : nil,
                timeoutSeconds: 15
            )
            guard output.exitCode == 0 else {
                throw ProcessError.failed(command: "claude --bg --resume", exitCode: output.exitCode, stderr: output.stderr)
            }
            let verb = isRunning ? "Forked live Claude Code session" : "Resumed Claude Code"
            return DispatchResult(summary: "\(verb) · \(destination.title)")

        default:
            throw BeamDispatchError.unsupportedDestination
        }
    }

    // MARK: - Pure Parsers & Helpers

    public static func buildTerminalDeepLink(prompt: String, cwd: String) -> URL? {
        var components = URLComponents()
        components.scheme = "claude-cli"
        components.host = "open"
        let clamped = prompt.count > 10_000 ? String(prompt.prefix(10_000)) : prompt
        components.queryItems = [
            URLQueryItem(name: "q", value: clamped),
            URLQueryItem(name: "cwd", value: cwd),
        ]
        return components.url
    }

    public static func parseSessionTranscript(
        jsonlPrefix: String,
        fileSessionId: String,
        modifiedAt: Date
    ) -> ClaudeLocalSession? {
        var customTitle: String?
        var firstUserPrompt: String?
        var cwd: String?
        var isSidechainOnly = false

        for line in jsonlPrefix.split(separator: "\n") {
            guard let data = line.data(using: .utf8),
                  let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                continue
            }
            let type = obj["type"] as? String ?? ""

            if cwd == nil, let foundCwd = obj["cwd"] as? String, !foundCwd.isEmpty {
                cwd = foundCwd
            }
            if type == "custom-title", let title = obj["customTitle"] as? String, !title.isEmpty {
                customTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
            }
            if type == "user" {
                if obj["isSidechain"] as? Bool == true {
                    isSidechainOnly = true
                } else if firstUserPrompt == nil {
                    firstUserPrompt = extractUserMessageText(from: obj)
                }
            }
        }

        guard let resolvedCwd = cwd, !isIgnoredWorkingDirectory(resolvedCwd) else {
            return nil
        }
        if isSidechainOnly && customTitle == nil && firstUserPrompt == nil {
            return nil
        }

        let title = customTitle ?? firstUserPrompt ?? URL(fileURLWithPath: resolvedCwd).lastPathComponent
        let cleanTitle = title
            .replacingOccurrences(of: "\n", with: " ")
            .split(whereSeparator: { $0.isWhitespace })
            .joined(separator: " ")
        let truncatedTitle = cleanTitle.count <= 80 ? cleanTitle : String(cleanTitle.prefix(79)) + "…"

        return ClaudeLocalSession(
            sessionId: fileSessionId,
            cwd: resolvedCwd,
            title: truncatedTitle,
            modifiedAt: modifiedAt
        )
    }

    public static func scanRecentLocalSessions(
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser,
        limit: Int = 18
    ) -> [ClaudeLocalSession] {
        let projectsRoot = homeDirectory.appendingPathComponent(".claude/projects")
        guard let projectDirs = try? FileManager.default.contentsOfDirectory(
            at: projectsRoot,
            includingPropertiesForKeys: [.contentModificationDateKey],
            options: [.skipsHiddenFiles]
        ) else {
            return []
        }

        var candidateFiles: [(url: URL, modified: Date)] = []
        for dir in projectDirs {
            guard let files = try? FileManager.default.contentsOfDirectory(
                at: dir,
                includingPropertiesForKeys: [.contentModificationDateKey],
                options: [.skipsHiddenFiles]
            ) else { continue }
            for file in files where file.pathExtension == "jsonl" {
                let mod = (try? file.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
                candidateFiles.append((file, mod))
            }
        }

        candidateFiles.sort { $0.modified > $1.modified }

        var sessions: [ClaudeLocalSession] = []
        for candidate in candidateFiles.prefix(limit * 2) {
            guard let handle = try? FileHandle(forReadingFrom: candidate.url) else { continue }
            let data = handle.readData(ofLength: 32_768)
            try? handle.close()
            guard let text = String(data: data, encoding: .utf8) else { continue }
            let sessionId = candidate.url.deletingPathExtension().lastPathComponent
            if let parsed = parseSessionTranscript(
                jsonlPrefix: text,
                fileSessionId: sessionId,
                modifiedAt: candidate.modified
            ) {
                sessions.append(parsed)
                if sessions.count >= limit { break }
            }
        }
        return sessions
    }

    private static func listRunningAgents() async -> [ClaudeAgentRow] {
        guard let output = try? await ProcessRunner.run(
            executable: "claude",
            arguments: ["agents", "--json", "--all"],
            timeoutSeconds: 5
        ), output.exitCode == 0,
              let data = output.stdout.data(using: .utf8) else {
            return []
        }
        return (try? JSONDecoder().decode([ClaudeAgentRow].self, from: data)) ?? []
    }

    private static func extractUserMessageText(from obj: [String: Any]) -> String? {
        guard let message = obj["message"] as? [String: Any] else { return nil }
        if let text = message["content"] as? String {
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? nil : trimmed
        }
        if let blocks = message["content"] as? [[String: Any]] {
            for block in blocks {
                if block["type"] as? String == "text",
                   let text = block["text"] as? String {
                    let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !trimmed.isEmpty { return trimmed }
                }
            }
        }
        return nil
    }

    private static func isIgnoredWorkingDirectory(_ cwd: String) -> Bool {
        let lower = cwd.lowercased()
        return lower.contains("/.t3/caches/") || lower.hasPrefix("/private/tmp") || lower.hasPrefix("/tmp")
    }

    private static func relativeTime(_ date: Date) -> String {
        let delta = max(0, Int(Date().timeIntervalSince(date)))
        if delta < 60 { return "just now" }
        if delta < 3600 { return "\(delta / 60)m ago" }
        if delta < 86400 { return "\(delta / 3600)h ago" }
        return "\(delta / 86400)d ago"
    }

    private func abbreviateHome(_ path: String) -> String {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        if path.hasPrefix(home) {
            return "~" + path.dropFirst(home.count)
        }
        return path
    }
}
