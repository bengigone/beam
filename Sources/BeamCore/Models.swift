import Foundation

public enum SourceKind: String, Codable, Sendable, CaseIterable {
    case slackMessage = "slack_message"
    case slackChannel = "slack_channel"
    case gmail = "gmail"
    case appleMail = "apple_mail"
    case webPage = "web_page"
    case selection = "selection"
    case clipboard = "clipboard"
    case app = "app"

    public var displayName: String {
        switch self {
        case .slackMessage: return "Slack Message"
        case .slackChannel: return "Slack"
        case .gmail: return "Gmail"
        case .appleMail: return "Apple Mail"
        case .webPage: return "Web"
        case .selection: return "Selection"
        case .clipboard: return "Clipboard"
        case .app: return "App"
        }
    }

    public var symbolName: String {
        switch self {
        case .slackMessage, .slackChannel: return "number.square.fill"
        case .gmail, .appleMail: return "envelope.fill"
        case .webPage: return "globe"
        case .selection: return "text.quote"
        case .clipboard: return "doc.on.clipboard"
        case .app: return "macwindow"
        }
    }
}

public struct SlackRecentMessage: Identifiable, Hashable, Sendable {
    public let id: String
    public let ts: String
    public let channelId: String
    public let channelName: String
    public let author: String
    public let text: String
    public let permalink: String?
    public let date: Date?

    public init(
        ts: String,
        channelId: String,
        channelName: String,
        author: String,
        text: String,
        permalink: String? = nil,
        date: Date? = nil
    ) {
        self.id = "\(channelId):\(ts)"
        self.ts = ts
        self.channelId = channelId
        self.channelName = channelName
        self.author = author
        self.text = text
        self.permalink = permalink
        self.date = date
    }

    public var singleLinePreview: String {
        let collapsed = text
            .replacingOccurrences(of: "\n", with: " ")
            .replacingOccurrences(of: "\r", with: " ")
            .split(whereSeparator: { $0.isWhitespace })
            .joined(separator: " ")
        if collapsed.count <= 110 { return collapsed }
        return String(collapsed.prefix(109)) + "…"
    }
}

public struct CapturedContext: Equatable, Sendable {
    public var kind: SourceKind
    public var appName: String
    public var bundleIdentifier: String?
    public var title: String
    public var subtitle: String?
    public var url: String?
    public var emailSubject: String?
    public var emailSender: String?
    public var emailAccount: String?
    public var emailThreadId: String?
    public var slackChannelName: String?
    public var slackWorkspace: String?
    public var slackPermalink: String?
    public var selectedText: String?
    public var bodySnippet: String?
    public var capturedAt: Date

    public init(
        kind: SourceKind,
        appName: String,
        bundleIdentifier: String? = nil,
        title: String,
        subtitle: String? = nil,
        url: String? = nil,
        emailSubject: String? = nil,
        emailSender: String? = nil,
        emailAccount: String? = nil,
        emailThreadId: String? = nil,
        slackChannelName: String? = nil,
        slackWorkspace: String? = nil,
        slackPermalink: String? = nil,
        selectedText: String? = nil,
        bodySnippet: String? = nil,
        capturedAt: Date = Date()
    ) {
        self.kind = kind
        self.appName = appName
        self.bundleIdentifier = bundleIdentifier
        self.title = title
        self.subtitle = subtitle
        self.url = url
        self.emailSubject = emailSubject
        self.emailSender = emailSender
        self.emailAccount = emailAccount
        self.emailThreadId = emailThreadId
        self.slackChannelName = slackChannelName
        self.slackWorkspace = slackWorkspace
        self.slackPermalink = slackPermalink
        self.selectedText = selectedText
        self.bodySnippet = bodySnippet
        self.capturedAt = capturedAt
    }

    public func applying(slackMessage: SlackRecentMessage) -> CapturedContext {
        var copy = self
        copy.kind = .slackMessage
        copy.title = "\(slackMessage.author) in \(slackMessage.channelName)"
        copy.subtitle = slackMessage.singleLinePreview
        copy.slackChannelName = slackMessage.channelName
        copy.slackPermalink = slackMessage.permalink
        copy.url = slackMessage.permalink
        copy.bodySnippet = slackMessage.text
        return copy
    }
}

public enum TargetKind: String, Codable, Sendable, CaseIterable, Identifiable {
    case t3Code = "t3_code"
    case claudeCode = "claude_code"
    case claudeDesktop = "claude_desktop"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .t3Code: return "T3 Code"
        case .claudeCode: return "Claude Code"
        case .claudeDesktop: return "Claude Desktop"
        }
    }

    public var shortName: String {
        switch self {
        case .t3Code: return "T3"
        case .claudeCode: return "Claude CLI"
        case .claudeDesktop: return "Claude"
        }
    }

    public var symbolName: String {
        switch self {
        case .t3Code: return "bolt.horizontal.circle.fill"
        case .claudeCode: return "terminal.fill"
        case .claudeDesktop: return "sparkles"
        }
    }
}

public struct AgentProject: Identifiable, Codable, Hashable, Sendable {
    public var id: String { path }
    public var name: String
    public var path: String

    public init(name: String? = nil, path: String) {
        let expanded = (path as NSString).expandingTildeInPath
        self.path = expanded
        if let name, !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            self.name = name
        } else {
            self.name = URL(fileURLWithPath: expanded).lastPathComponent
        }
    }
}

public struct T3ModelSelection: Codable, Hashable, Sendable {
    public let provider: String
    public let model: String

    public init(provider: String, model: String) {
        self.provider = provider
        self.model = model
    }

    public var displayName: String {
        "\(model) (\(provider))"
    }
}

public enum DestinationMode: Hashable, Sendable {
    case newT3Thread(project: AgentProject, modelSelection: T3ModelSelection?)
    case existingT3Thread(threadId: String, projectName: String, link: String?)
    case newClaudeCodeBackground(project: AgentProject)
    case newClaudeCodeTerminal(project: AgentProject)
    case existingClaudeCodeSession(sessionId: String, cwd: String, isRunning: Bool)
    case newClaudeDesktopChat
    case newClaudeDesktopCode(project: AgentProject)
}

public struct AgentDestination: Identifiable, Hashable, Sendable {
    public let id: String
    public let target: TargetKind
    public let title: String
    public let subtitle: String
    public let badge: String?
    public let isNewAction: Bool
    public let isPinned: Bool
    public let isActive: Bool
    public let updatedAt: Date?
    public let mode: DestinationMode

    public init(
        id: String,
        target: TargetKind,
        title: String,
        subtitle: String,
        badge: String? = nil,
        isNewAction: Bool,
        isPinned: Bool = false,
        isActive: Bool = false,
        updatedAt: Date? = nil,
        mode: DestinationMode
    ) {
        self.id = id
        self.target = target
        self.title = title
        self.subtitle = subtitle
        self.badge = badge
        self.isNewAction = isNewAction
        self.isPinned = isPinned
        self.isActive = isActive
        self.updatedAt = updatedAt
        self.mode = mode
    }

    public var searchableText: String {
        [title, subtitle, badge ?? "", target.displayName, target.shortName]
            .joined(separator: " ")
    }
}

public struct DispatchResult: Sendable {
    public let summary: String
    public let openURL: URL?
    public let openAppBundleId: String?
    public let autoOpen: Bool

    public init(summary: String, openURL: URL? = nil, openAppBundleId: String? = nil, autoOpen: Bool = false) {
        self.summary = summary
        self.openURL = openURL
        self.openAppBundleId = openAppBundleId
        self.autoOpen = autoOpen
    }
}

public struct TargetHealth: Sendable {
    public let target: TargetKind
    public let isAvailable: Bool
    public let detail: String

    public init(target: TargetKind, isAvailable: Bool, detail: String) {
        self.target = target
        self.isAvailable = isAvailable
        self.detail = detail
    }
}
