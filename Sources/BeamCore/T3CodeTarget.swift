import Foundation

public struct T3ThreadRow: Decodable, Sendable {
    public let threadId: String
    public let projectId: String?
    public let title: String
    public let link: String?
    public let status: String
    public let providerInstanceId: String?
    public let model: String?
    public let settled: Bool?
    public let pinned: Bool?
    public let waitingForInput: Bool?
    public let parentThreadId: String?
    public let updatedAt: String?

    public init(
        threadId: String,
        projectId: String? = nil,
        title: String,
        link: String? = nil,
        status: String = "idle",
        providerInstanceId: String? = nil,
        model: String? = nil,
        settled: Bool? = false,
        pinned: Bool? = false,
        waitingForInput: Bool? = false,
        parentThreadId: String? = nil,
        updatedAt: String? = nil
    ) {
        self.threadId = threadId
        self.projectId = projectId
        self.title = title
        self.link = link
        self.status = status
        self.providerInstanceId = providerInstanceId
        self.model = model
        self.settled = settled
        self.pinned = pinned
        self.waitingForInput = waitingForInput
        self.parentThreadId = parentThreadId
        self.updatedAt = updatedAt
    }

    public var modelSelection: T3ModelSelection? {
        guard let provider = providerInstanceId?.trimmingCharacters(in: .whitespacesAndNewlines),
              let model = model?.trimmingCharacters(in: .whitespacesAndNewlines),
              !provider.isEmpty, !model.isEmpty else {
            return nil
        }
        return T3ModelSelection(provider: provider, model: model)
    }
}

private struct T3StartResponse: Decodable {
    let threadId: String?
    let link: String?
}

public struct T3CodeTarget: TargetAdapter {
    public let kind: TargetKind = .t3Code
    public static let desktopBundleId = "com.t3tools.t3code"

    public init() {}

    public func healthCheck(projects: [AgentProject]) async -> TargetHealth {
        guard let binary = ProcessRunner.resolveExecutable("t3") else {
            return TargetHealth(target: .t3Code, isAvailable: false, detail: "`t3` CLI not found in PATH")
        }
        guard let firstProject = projects.first else {
            return TargetHealth(target: .t3Code, isAvailable: true, detail: "CLI found (\(binary)) — add a project folder")
        }
        do {
            let output = try await ProcessRunner.run(
                executable: binary,
                arguments: ["thread", "list", "--project", firstProject.path, "--json"],
                timeoutSeconds: 6
            )
            if output.exitCode == 0 {
                return TargetHealth(target: .t3Code, isAvailable: true, detail: "Connected to T3 Code server")
            }
            let reason = output.stderr.trimmingCharacters(in: .whitespacesAndNewlines)
            return TargetHealth(
                target: .t3Code,
                isAvailable: false,
                detail: reason.isEmpty ? "Start T3 Code to connect" : reason
            )
        } catch {
            return TargetHealth(target: .t3Code, isAvailable: false, detail: error.localizedDescription)
        }
    }

    public func loadDestinations(settings: BeamSettings) async -> [AgentDestination] {
        guard ProcessRunner.resolveExecutable("t3") != nil else { return [] }
        let projects = settings.projects
        guard !projects.isEmpty else { return [] }

        let includeSettled = settings.includeSettledT3Threads
        let fetchedResults = await withTaskGroup(of: (AgentProject, Bool, [T3ThreadRow]).self) { group in
            for project in projects {
                group.addTask {
                    let (ok, rows) = await Self.listThreads(projectPath: project.path)
                    return (project, ok, rows)
                }
            }
            var combined: [(AgentProject, Bool, [T3ThreadRow])] = []
            for await result in group {
                combined.append(result)
            }
            return combined
        }

        // Preserve user's project order; prefer folders recognized as T3 projects.
        let recognizedPaths = Set(fetchedResults.filter(\.1).map { $0.0.path })
        let projectsForNew = recognizedPaths.isEmpty ? projects : projects.filter { recognizedPaths.contains($0.path) }

        let modelByProject = Self.inferDefaultModelsByProject(fetchedResults: fetchedResults)
        let globalFallbackModel = Self.inferGlobalFallbackModel(fetchedResults: fetchedResults)

        var destinations: [AgentDestination] = projectsForNew.map { project in
            let resolvedModel = settings.defaultT3Model ?? modelByProject[project.path] ?? globalFallbackModel
            let modelSuffix = resolvedModel.map { " · \($0.model)" } ?? ""
            return AgentDestination(
                id: "t3:new:\(project.path)",
                target: .t3Code,
                title: "New T3 Agent · \(project.name)",
                subtitle: "Start a fresh thread in \(abbreviateHome(project.path))\(modelSuffix)",
                badge: "New",
                isNewAction: true,
                mode: .newT3Thread(project: project, modelSelection: resolvedModel)
            )
        }

        let fetchedThreads = fetchedResults.flatMap { project, _, rows in
            rows.map { (project, $0) }
        }

        var seenIds = Set<String>()
        let threadDestinations: [AgentDestination] = fetchedThreads.compactMap { project, row in
            guard seenIds.insert(row.threadId).inserted else { return nil }
            if row.parentThreadId != nil { return nil }
            if !includeSettled && row.settled == true { return nil }

            let updatedDate = Self.parseISO8601(row.updatedAt)
            let statusBadge = Self.statusBadge(for: row)
            let subtitleParts = [
                project.name,
                row.model,
                updatedDate.map { Self.relativeTime($0) },
            ].compactMap { $0 }.filter { !$0.isEmpty }

            return AgentDestination(
                id: "t3:thread:\(row.threadId)",
                target: .t3Code,
                title: row.title.isEmpty ? "Untitled thread" : row.title,
                subtitle: subtitleParts.joined(separator: " · "),
                badge: statusBadge,
                isNewAction: false,
                isPinned: row.pinned ?? false,
                isActive: row.status == "running" || row.waitingForInput == true,
                updatedAt: updatedDate,
                mode: .existingT3Thread(
                    threadId: row.threadId,
                    projectName: project.name,
                    link: row.link
                )
            )
        }.sorted { lhs, rhs in
            if lhs.isPinned != rhs.isPinned { return lhs.isPinned }
            let lDate = lhs.updatedAt ?? .distantPast
            let rDate = rhs.updatedAt ?? .distantPast
            return lDate > rDate
        }

        destinations.append(contentsOf: threadDestinations)
        return destinations
    }

    public func send(destination: AgentDestination, prompt: String, openAfterSend: Bool) async throws -> DispatchResult {
        switch destination.mode {
        case .newT3Thread(let project, let modelSelection):
            // If no model was cached yet (e.g. cold launch), infer from the project's most recent thread.
            let resolvedModel: T3ModelSelection?
            if let modelSelection {
                resolvedModel = modelSelection
            } else {
                let (_, rows) = await Self.listThreads(projectPath: project.path)
                resolvedModel = rows.compactMap(\.modelSelection).first
            }

            let args = Self.buildStartArguments(projectPath: project.path, modelSelection: resolvedModel)
            let output = try await ProcessRunner.run(
                executable: "t3",
                arguments: args,
                stdin: prompt,
                timeoutSeconds: 15
            )
            guard output.exitCode == 0 else {
                throw ProcessError.failed(command: "t3 thread start", exitCode: output.exitCode, stderr: output.stderr)
            }
            let parsed = Self.decodeStartResponse(output.stdout)
            let url = parsed?.link.flatMap(URL.init(string:))
            return DispatchResult(
                summary: "Started new T3 agent in \(project.name)",
                openURL: url,
                openAppBundleId: Self.desktopBundleId,
                autoOpen: openAfterSend
            )

        case .existingT3Thread(let threadId, _, let link):
            let output = try await ProcessRunner.run(
                executable: "t3",
                arguments: ["thread", "send", "--json", threadId, "-"],
                stdin: prompt,
                timeoutSeconds: 15
            )
            guard output.exitCode == 0 else {
                throw ProcessError.failed(command: "t3 thread send", exitCode: output.exitCode, stderr: output.stderr)
            }
            let url = link.flatMap(URL.init(string:))
            return DispatchResult(
                summary: "Sent to T3 · \(destination.title)",
                openURL: url,
                openAppBundleId: Self.desktopBundleId,
                autoOpen: openAfterSend
            )

        default:
            throw BeamDispatchError.unsupportedDestination
        }
    }

    // MARK: - Helpers

    public static func buildStartArguments(projectPath: String, modelSelection: T3ModelSelection?) -> [String] {
        var args = ["thread", "start", "--generate-title", "--json"]
        if let modelSelection {
            args.append(contentsOf: ["--provider", modelSelection.provider, "--model", modelSelection.model])
        }
        args.append(contentsOf: [projectPath, "-"])
        return args
    }

    public static func discoverRecentModels(projects: [AgentProject]) async -> [T3ModelSelection] {
        var seen = Set<T3ModelSelection>()
        var ordered: [T3ModelSelection] = []
        for project in projects {
            let (_, rows) = await listThreads(projectPath: project.path)
            for row in rows {
                if let sel = row.modelSelection, seen.insert(sel).inserted {
                    ordered.append(sel)
                }
            }
        }
        return ordered
    }

    private static func inferDefaultModelsByProject(
        fetchedResults: [(AgentProject, Bool, [T3ThreadRow])]
    ) -> [String: T3ModelSelection] {
        var map: [String: T3ModelSelection] = [:]
        for (project, _, rows) in fetchedResults {
            if let first = rows.first(where: { $0.parentThreadId == nil && $0.modelSelection != nil })?.modelSelection {
                map[project.path] = first
            }
        }
        return map
    }

    private static func inferGlobalFallbackModel(
        fetchedResults: [(AgentProject, Bool, [T3ThreadRow])]
    ) -> T3ModelSelection? {
        for (_, _, rows) in fetchedResults {
            if let first = rows.first(where: { $0.parentThreadId == nil && $0.modelSelection != nil })?.modelSelection {
                return first
            }
        }
        return nil
    }

    public static func decodeThreads(from jsonString: String) -> [T3ThreadRow] {
        guard let data = jsonString.data(using: .utf8) else { return [] }
        return (try? JSONDecoder().decode([T3ThreadRow].self, from: data)) ?? []
    }

    private static func decodeStartResponse(_ jsonString: String) -> T3StartResponse? {
        guard let data = jsonString.data(using: .utf8) else { return nil }
        return try? JSONDecoder().decode(T3StartResponse.self, from: data)
    }

    private static func listThreads(projectPath: String) async -> (Bool, [T3ThreadRow]) {
        guard let output = try? await ProcessRunner.run(
            executable: "t3",
            arguments: ["thread", "list", "--project", projectPath, "--json"],
            timeoutSeconds: 6
        ), output.exitCode == 0 else {
            return (false, [])
        }
        return (true, decodeThreads(from: output.stdout))
    }

    private static func statusBadge(for row: T3ThreadRow) -> String? {
        if row.waitingForInput == true { return "Needs input" }
        if row.status == "running" { return "Running" }
        if row.pinned == true { return "Pinned" }
        return nil
    }

    private static func parseISO8601(_ value: String?) -> Date? {
        guard let value else { return nil }
        let fractional = ISO8601DateFormatter()
        fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = fractional.date(from: value) { return date }
        let basic = ISO8601DateFormatter()
        basic.formatOptions = [.withInternetDateTime]
        return basic.date(from: value)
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
