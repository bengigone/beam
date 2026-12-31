import Foundation

public enum PromptFormatter {
    public static func format(context: CapturedContext?, instruction: String) -> String {
        let trimmedNote = instruction.trimmingCharacters(in: .whitespacesAndNewlines)

        guard let context else {
            return trimmedNote
        }

        var lines: [String] = []

        switch context.kind {
        case .slackMessage:
            if let channel = context.slackChannelName {
                lines.append("Slack message (\(channel)):")
            } else {
                lines.append("Slack message:")
            }
            if let permalink = context.slackPermalink ?? context.url {
                lines.append("URL: \(permalink)")
            }
            if let snippet = nonEmpty(context.bodySnippet) {
                lines.append("Message: \(snippet)")
            }
            if let selected = nonEmpty(context.selectedText), selected != context.bodySnippet {
                lines.append("Selected text:\n\(selected)")
            }

        case .slackChannel:
            let channelLabel = context.slackChannelName ?? context.title
            if let workspace = nonEmpty(context.slackWorkspace) {
                lines.append("Slack channel: \(channelLabel) (\(workspace))")
            } else {
                lines.append("Slack channel: \(channelLabel)")
            }
            if let selected = nonEmpty(context.selectedText) {
                lines.append("Selected text:\n\(selected)")
            }

        case .gmail:
            lines.append("Email (Gmail):")
            if let subject = nonEmpty(context.emailSubject) {
                lines.append("Subject: \(subject)")
            } else if !context.title.isEmpty {
                lines.append("Subject: \(context.title)")
            }
            if let sender = nonEmpty(context.emailSender) {
                lines.append("From: \(sender)")
            }
            if let account = nonEmpty(context.emailAccount) {
                lines.append("Account: \(account)")
            }
            if let threadId = nonEmpty(context.emailThreadId) {
                lines.append("Thread ID: \(threadId)")
            }
            if let url = nonEmpty(context.url) {
                lines.append("URL: \(url)")
            }
            if let snippet = nonEmpty(context.bodySnippet) {
                lines.append("Excerpt:\n\(snippet)")
            }

        case .appleMail:
            lines.append("Email (Apple Mail):")
            if let subject = nonEmpty(context.emailSubject) {
                lines.append("Subject: \(subject)")
            }
            if let sender = nonEmpty(context.emailSender) {
                lines.append("From: \(sender)")
            }
            if let threadId = nonEmpty(context.emailThreadId) {
                lines.append("Message-ID: \(threadId)")
            }
            if let snippet = nonEmpty(context.bodySnippet) {
                lines.append("Excerpt:\n\(snippet)")
            }

        case .webPage:
            lines.append("Web page (\(context.appName)):")
            if !context.title.isEmpty {
                lines.append("Title: \(context.title)")
            }
            if let url = nonEmpty(context.url) {
                lines.append("URL: \(url)")
            }
            if let selected = nonEmpty(context.selectedText) {
                lines.append("Selected text:\n\(selected)")
            }

        case .selection:
            lines.append("From \(context.appName):")
            if !context.title.isEmpty && context.title != context.appName {
                lines.append("Window: \(context.title)")
            }
            if let selected = nonEmpty(context.selectedText) {
                lines.append(selected)
            }

        case .clipboard:
            lines.append("From clipboard:")
            if let snippet = nonEmpty(context.bodySnippet ?? context.url ?? context.title) {
                lines.append(snippet)
            }

        case .app:
            lines.append("Active app: \(context.appName)")
            if !context.title.isEmpty && context.title != context.appName {
                lines.append("Window: \(context.title)")
            }
        }

        let contextBlock = lines.joined(separator: "\n")
        if trimmedNote.isEmpty {
            let defaultAsk: String
            switch context.kind {
            case .slackMessage, .slackChannel:
                defaultAsk = "Read this Slack context and let me know what needs action."
            case .gmail, .appleMail:
                defaultAsk = "Check this email thread and let me know what needs action."
            default:
                defaultAsk = "Review this context and let me know what needs action."
            }
            return "\(defaultAsk)\n\n\(contextBlock)"
        }

        return "\(trimmedNote)\n\n\(contextBlock)"
    }

    private static func nonEmpty(_ value: String?) -> String? {
        guard let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else {
            return nil
        }
        return trimmed
    }
}
