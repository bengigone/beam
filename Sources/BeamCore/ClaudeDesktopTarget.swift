import Foundation

public struct ClaudeDesktopTarget: TargetAdapter {
    public let kind: TargetKind = .claudeDesktop
    public static let bundleId = "com.anthropic.claudefordesktop"
    public static let maxDeepLinkPromptChars = 12_000

    public init() {}

    public func healthCheck(projects: [AgentProject]) async -> TargetHealth {
        let appPaths = [
            "/Applications/Claude.app",
            (NSHomeDirectory() as NSString).appendingPathComponent("Applications/Claude.app"),
        ]
        let installed = appPaths.contains { FileManager.default.fileExists(atPath: $0) }
        return TargetHealth(
            target: .claudeDesktop,
            isAvailable: installed,
            detail: installed ? "Claude.app installed (new Chat & Code sessions)" : "Claude.app not found in /Applications"
        )
    }

    public func loadDestinations(settings: BeamSettings) async -> [AgentDestination] {
        var destinations: [AgentDestination] = [
            AgentDestination(
                id: "claude-desktop:new-chat",
                target: .claudeDesktop,
                title: "New Claude Desktop Chat",
                subtitle: "Open Claude.app with prompt prefilled",
                badge: "New Chat",
                isNewAction: true,
                mode: .newClaudeDesktopChat
            )
        ]

        for project in settings.projects.prefix(4) {
            destinations.append(
                AgentDestination(
                    id: "claude-desktop:new-code:\(project.path)",
                    target: .claudeDesktop,
                    title: "New Claude Desktop Code · \(project.name)",
                    subtitle: "Open Code tab in \(abbreviateHome(project.path))",
                    badge: "Code",
                    isNewAction: true,
                    mode: .newClaudeDesktopCode(project: project)
                )
            )
        }

        return destinations
    }

    public func send(destination: AgentDestination, prompt: String, openAfterSend: Bool) async throws -> DispatchResult {
        switch destination.mode {
        case .newClaudeDesktopChat:
            guard let url = Self.buildChatDeepLink(prompt: prompt) else {
                throw BeamDispatchError.invalidURL
            }
            return DispatchResult(summary: "Opened new Claude Desktop chat", openURL: url, autoOpen: true)

        case .newClaudeDesktopCode(let project):
            guard let url = Self.buildCodeDeepLink(prompt: prompt, folder: project.path) else {
                throw BeamDispatchError.invalidURL
            }
            return DispatchResult(summary: "Opened Claude Desktop Code · \(project.name)", openURL: url, autoOpen: true)

        default:
            throw BeamDispatchError.unsupportedDestination
        }
    }

    public static func buildChatDeepLink(prompt: String) -> URL? {
        var components = URLComponents()
        components.scheme = "claude"
        components.host = "claude.ai"
        components.path = "/new"
        components.queryItems = [
            URLQueryItem(name: "q", value: clamp(prompt)),
        ]
        return components.url
    }

    public static func buildCodeDeepLink(prompt: String, folder: String) -> URL? {
        var components = URLComponents()
        components.scheme = "claude"
        components.host = "code"
        components.path = "/new"
        components.queryItems = [
            URLQueryItem(name: "q", value: clamp(prompt)),
            URLQueryItem(name: "folder", value: folder),
        ]
        return components.url
    }

    private static func clamp(_ prompt: String) -> String {
        if prompt.count <= maxDeepLinkPromptChars { return prompt }
        return String(prompt.prefix(maxDeepLinkPromptChars - 1)) + "…"
    }

    private func abbreviateHome(_ path: String) -> String {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        if path.hasPrefix(home) {
            return "~" + path.dropFirst(home.count)
        }
        return path
    }
}
