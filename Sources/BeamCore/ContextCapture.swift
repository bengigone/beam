import AppKit
import ApplicationServices
import Foundation

public struct FrontmostAppSnapshot: Sendable {
    public let name: String
    public let bundleIdentifier: String?
    public let pid: pid_t

    public init(name: String, bundleIdentifier: String?, pid: pid_t) {
        self.name = name
        self.bundleIdentifier = bundleIdentifier
        self.pid = pid
    }
}

public struct GmailParsedTab: Equatable, Sendable {
    public let subject: String
    public let account: String?
    public let threadHash: String?
    public let isThreadView: Bool

    public init(subject: String, account: String?, threadHash: String?, isThreadView: Bool) {
        self.subject = subject
        self.account = account
        self.threadHash = threadHash
        self.isThreadView = isThreadView
    }
}

public struct SlackParsedTitle: Equatable, Sendable {
    public let channelName: String?
    public let workspace: String?
    public let isDirectMessage: Bool

    public init(channelName: String?, workspace: String?, isDirectMessage: Bool) {
        self.channelName = channelName
        self.workspace = workspace
        self.isDirectMessage = isDirectMessage
    }
}

public enum ContextCapture {
    private static let chromiumBrowsers: [String: String] = [
        "com.google.Chrome": "Google Chrome",
        "com.google.Chrome.canary": "Google Chrome Canary",
        "company.thebrowser.Browser": "Arc",
        "com.brave.Browser": "Brave Browser",
        "com.microsoft.edgemac": "Microsoft Edge",
        "com.vivaldi.Vivaldi": "Vivaldi",
    ]

    private static let genericSlackViews: Set<String> = [
        "threads", "activity", "unreads", "all unreads", "drafts & sent", "drafts",
        "later", "huddles", "direct messages", "canvases", "files", "channels",
        "external connections", "slack", "home", "search",
    ]

    @MainActor
    public static func snapshotFrontmostApp() -> FrontmostAppSnapshot? {
        guard let app = NSWorkspace.shared.frontmostApplication else { return nil }
        return FrontmostAppSnapshot(
            name: app.localizedName ?? "App",
            bundleIdentifier: app.bundleIdentifier,
            pid: app.processIdentifier
        )
    }

    @MainActor
    public static func readClipboardString() -> String? {
        NSPasteboard.general.string(forType: .string)
    }

    public static func capture(
        frontmost: FrontmostAppSnapshot?,
        clipboardText: String?,
        clipboardIsRecent: Bool = false
    ) async -> CapturedContext? {
        guard let frontmost else {
            return fallbackClipboardContext(clipboardText)
        }

        let bundleId = frontmost.bundleIdentifier ?? ""

        // 1. Slack Desktop
        if bundleId == "com.tinyspeck.slackmacgap" || frontmost.name == "Slack" {
            return captureSlack(
                frontmost: frontmost,
                clipboardText: clipboardText,
                clipboardIsRecent: clipboardIsRecent
            )
        }

        // 2. Chromium browsers (Chrome, Arc, Brave, Edge, Vivaldi)
        if let appScriptName = chromiumBrowsers[bundleId] {
            if let ctx = await captureChromiumBrowser(
                appScriptName: appScriptName,
                frontmost: frontmost
            ) {
                return ctx
            }
        }

        // 3. Safari
        if bundleId == "com.apple.Safari" {
            if let ctx = await captureSafari(frontmost: frontmost) {
                return ctx
            }
        }

        // 4. Apple Mail
        if bundleId == "com.apple.mail" {
            if let ctx = await captureAppleMail(frontmost: frontmost) {
                return ctx
            }
        }

        // 5. Generic app: prefer highlighted text, then Slack link or recent clipboard, then window title.
        let selected = readSelectedText(pid: frontmost.pid)
        let windowTitle = readFrontWindowTitle(pid: frontmost.pid)

        if let selected, !selected.isEmpty {
            return CapturedContext(
                kind: .selection,
                appName: frontmost.name,
                bundleIdentifier: frontmost.bundleIdentifier,
                title: windowTitle ?? frontmost.name,
                subtitle: truncate(selected, max: 110),
                selectedText: selected
            )
        }

        if let clipboard = clipboardText, let slackLink = parseSlackPermalink(from: clipboard) {
            return CapturedContext(
                kind: .slackMessage,
                appName: "Slack",
                bundleIdentifier: "com.tinyspeck.slackmacgap",
                title: "Copied Slack message link",
                subtitle: slackLink,
                url: slackLink,
                slackPermalink: slackLink
            )
        }

        if clipboardIsRecent, let clipboard = fallbackClipboardContext(clipboardText) {
            return clipboard
        }

        if let windowTitle, !windowTitle.isEmpty {
            return CapturedContext(
                kind: .app,
                appName: frontmost.name,
                bundleIdentifier: frontmost.bundleIdentifier,
                title: windowTitle,
                subtitle: frontmost.name
            )
        }

        return fallbackClipboardContext(clipboardText)
    }

    // MARK: - Slack

    private static func captureSlack(
        frontmost: FrontmostAppSnapshot,
        clipboardText: String?,
        clipboardIsRecent: Bool
    ) -> CapturedContext {
        let windowTitle = readFrontWindowTitle(pid: frontmost.pid) ?? ""
        let selected = readSelectedText(pid: frontmost.pid)
        return resolveSlackContext(
            windowTitle: windowTitle,
            selectedText: selected,
            clipboardText: clipboardText,
            clipboardIsRecent: clipboardIsRecent,
            bundleIdentifier: frontmost.bundleIdentifier
        )
    }

    public static func resolveSlackContext(
        windowTitle: String,
        selectedText: String?,
        clipboardText: String?,
        clipboardIsRecent: Bool,
        bundleIdentifier: String? = "com.tinyspeck.slackmacgap"
    ) -> CapturedContext {
        let parsed = parseSlackWindowTitle(windowTitle)
        let cleanSelected = selectedText?.trimmingCharacters(in: .whitespacesAndNewlines)
        let hasSelected = (cleanSelected?.isEmpty == false)
        let cleanClipboard = clipboardText?.trimmingCharacters(in: .whitespacesAndNewlines)
        let clipboardPermalink = cleanClipboard.flatMap(parseSlackPermalink(from:))

        if hasSelected, let selected = cleanSelected {
            // An older link on the clipboard likely belongs to a different message.
            let highlightPermalink = clipboardIsRecent ? clipboardPermalink : nil
            let title = parsed.channelName.map { "Slack highlight · \($0)" } ?? "Slack highlight"
            return CapturedContext(
                kind: .slackMessage,
                appName: "Slack",
                bundleIdentifier: bundleIdentifier,
                title: title,
                subtitle: truncate(selected, max: 110),
                url: highlightPermalink,
                slackChannelName: parsed.channelName,
                slackWorkspace: parsed.workspace,
                slackPermalink: highlightPermalink,
                selectedText: selected,
                bodySnippet: selected
            )
        }

        if let permalink = clipboardPermalink {
            let title = parsed.channelName.map { "Slack link · \($0)" } ?? "Slack message link"
            return CapturedContext(
                kind: .slackMessage,
                appName: "Slack",
                bundleIdentifier: bundleIdentifier,
                title: title,
                subtitle: permalink,
                url: permalink,
                slackChannelName: parsed.channelName,
                slackWorkspace: parsed.workspace,
                slackPermalink: permalink
            )
        }

        if clipboardIsRecent, let clip = cleanClipboard, !clip.isEmpty {
            let title = parsed.channelName.map { "Slack clipboard · \($0)" } ?? "Slack clipboard"
            return CapturedContext(
                kind: .slackMessage,
                appName: "Slack",
                bundleIdentifier: bundleIdentifier,
                title: title,
                subtitle: truncate(clip, max: 110),
                slackChannelName: parsed.channelName,
                slackWorkspace: parsed.workspace,
                bodySnippet: clip
            )
        }

        if let channel = parsed.channelName {
            return CapturedContext(
                kind: .slackChannel,
                appName: "Slack",
                bundleIdentifier: bundleIdentifier,
                title: channel,
                subtitle: parsed.workspace ?? "Highlight text or copy a message/link to attach it",
                slackChannelName: channel,
                slackWorkspace: parsed.workspace
            )
        }

        return CapturedContext(
            kind: .slackChannel,
            appName: "Slack",
            bundleIdentifier: bundleIdentifier,
            title: windowTitle.isEmpty ? "Slack" : windowTitle,
            subtitle: "Highlight text or copy a message/link to attach it",
            slackWorkspace: parsed.workspace
        )
    }

    // MARK: - Browsers & Gmail

    private static func captureChromiumBrowser(
        appScriptName: String,
        frontmost: FrontmostAppSnapshot
    ) async -> CapturedContext? {
        let script = """
        tell application "\(appScriptName)"
            if (count of windows) is 0 then return ""
            set tabURL to URL of active tab of front window
            set tabTitle to title of active tab of front window
            return tabURL & linefeed & tabTitle
        end tell
        """
        guard let raw = await runAppleScript(script), !raw.isEmpty else {
            return nil
        }

        let lines = raw.components(separatedBy: .newlines)
        let url = lines.first?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let title = lines.dropFirst().joined(separator: " ").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !url.isEmpty else { return nil }

        let selected = readSelectedText(pid: frontmost.pid)

        if isGmailURL(url) {
            let parsed = parseGmailTab(url: url, title: title)
            let domDetails = await captureGmailDOMDetails(appScriptName: appScriptName)
            let subject = domDetails?.subject ?? parsed.subject
            let sender = domDetails?.sender
            let threadId = domDetails?.legacyThreadId ?? parsed.threadHash
            let snippet = domDetails?.snippet ?? selected

            let subtitleParts = [sender, parsed.account].compactMap { $0 }.filter { !$0.isEmpty }
            return CapturedContext(
                kind: .gmail,
                appName: frontmost.name,
                bundleIdentifier: frontmost.bundleIdentifier,
                title: subject.isEmpty ? "Gmail" : subject,
                subtitle: subtitleParts.isEmpty ? url : subtitleParts.joined(separator: " · "),
                url: url,
                emailSubject: subject,
                emailSender: sender,
                emailAccount: parsed.account,
                emailThreadId: threadId,
                selectedText: selected,
                bodySnippet: snippet
            )
        }

        return CapturedContext(
            kind: .webPage,
            appName: frontmost.name,
            bundleIdentifier: frontmost.bundleIdentifier,
            title: title.isEmpty ? url : title,
            subtitle: url,
            url: url,
            selectedText: selected
        )
    }

    private struct GmailDOMDetails {
        let subject: String?
        let sender: String?
        let legacyThreadId: String?
        let snippet: String?
    }

    private static func captureGmailDOMDetails(appScriptName: String) async -> GmailDOMDetails? {
        // Optional best-effort read; succeeds when "Allow JavaScript from Apple Events" is enabled.
        let js = """
        (function(){
          var subjEl = document.querySelector('h2.hP');
          var threadEl = document.querySelector('[data-legacy-thread-id]');
          var senderEl = document.querySelector('span.gD');
          var bodies = document.querySelectorAll('div.a3s.aiL');
          var lastBody = bodies.length ? bodies[bodies.length - 1].innerText : '';
          var out = {
            subject: subjEl ? subjEl.innerText.trim() : '',
            threadId: threadEl ? threadEl.getAttribute('data-legacy-thread-id') : '',
            sender: senderEl ? ((senderEl.getAttribute('name') || senderEl.innerText || '') + (senderEl.getAttribute('email') ? ' <' + senderEl.getAttribute('email') + '>' : '')).trim() : '',
            snippet: (lastBody || '').trim().slice(0, 500)
          };
          return JSON.stringify(out);
        })();
        """
        let escapedJS = js
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
            .replacingOccurrences(of: "\n", with: " ")

        let script = """
        tell application "\(appScriptName)"
            execute active tab of front window javascript "\(escapedJS)"
        end tell
        """
        guard let raw = await runAppleScript(script),
              let data = raw.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: String] else {
            return nil
        }

        let subject = obj["subject"]?.trimmingCharacters(in: .whitespacesAndNewlines)
        let sender = obj["sender"]?.trimmingCharacters(in: .whitespacesAndNewlines)
        let threadId = obj["threadId"]?.trimmingCharacters(in: .whitespacesAndNewlines)
        let snippet = obj["snippet"]?.trimmingCharacters(in: .whitespacesAndNewlines)

        return GmailDOMDetails(
            subject: (subject?.isEmpty == false) ? subject : nil,
            sender: (sender?.isEmpty == false) ? sender : nil,
            legacyThreadId: (threadId?.isEmpty == false) ? threadId : nil,
            snippet: (snippet?.isEmpty == false) ? snippet : nil
        )
    }

    private static func captureSafari(frontmost: FrontmostAppSnapshot) async -> CapturedContext? {
        let script = """
        tell application "Safari"
            if (count of windows) is 0 then return ""
            set tabURL to URL of current tab of front window
            set tabTitle to name of current tab of front window
            return tabURL & linefeed & tabTitle
        end tell
        """
        guard let raw = await runAppleScript(script), !raw.isEmpty else {
            return nil
        }
        let lines = raw.components(separatedBy: .newlines)
        let url = lines.first?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let title = lines.dropFirst().joined(separator: " ").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !url.isEmpty else { return nil }

        let selected = readSelectedText(pid: frontmost.pid)

        if isGmailURL(url) {
            let parsed = parseGmailTab(url: url, title: title)
            return CapturedContext(
                kind: .gmail,
                appName: "Safari",
                bundleIdentifier: frontmost.bundleIdentifier,
                title: parsed.subject.isEmpty ? "Gmail" : parsed.subject,
                subtitle: parsed.account ?? url,
                url: url,
                emailSubject: parsed.subject,
                emailAccount: parsed.account,
                emailThreadId: parsed.threadHash,
                selectedText: selected
            )
        }

        return CapturedContext(
            kind: .webPage,
            appName: "Safari",
            bundleIdentifier: frontmost.bundleIdentifier,
            title: title.isEmpty ? url : title,
            subtitle: url,
            url: url,
            selectedText: selected
        )
    }

    // MARK: - Apple Mail

    private static func captureAppleMail(frontmost: FrontmostAppSnapshot) async -> CapturedContext? {
        let script = """
        tell application "Mail"
            set selectedMsgs to selection
            if (count of selectedMsgs) is 0 then return ""
            set msg to item 1 of selectedMsgs
            set msgSubj to subject of msg
            set msgSender to sender of msg
            set msgId to message id of msg
            set msgBody to ""
            try
                set fullBody to content of msg
                if (length of fullBody) > 500 then
                    set msgBody to text 1 thru 500 of fullBody
                else
                    set msgBody to fullBody
                end if
            end try
            return msgSubj & "||BEAM||" & msgSender & "||BEAM||" & msgId & "||BEAM||" & msgBody
        end tell
        """
        guard let raw = await runAppleScript(script), !raw.isEmpty else {
            return nil
        }

        let parts = raw.components(separatedBy: "||BEAM||")
        guard parts.count >= 3 else { return nil }

        let subject = parts[0].trimmingCharacters(in: .whitespacesAndNewlines)
        let sender = parts[1].trimmingCharacters(in: .whitespacesAndNewlines)
        let messageId = parts[2].trimmingCharacters(in: .whitespacesAndNewlines)
        let body = parts.count > 3 ? parts[3].trimmingCharacters(in: .whitespacesAndNewlines) : nil

        return CapturedContext(
            kind: .appleMail,
            appName: "Mail",
            bundleIdentifier: frontmost.bundleIdentifier,
            title: subject.isEmpty ? "Apple Mail message" : subject,
            subtitle: sender,
            emailSubject: subject,
            emailSender: sender,
            emailThreadId: messageId.isEmpty ? nil : messageId,
            bodySnippet: (body?.isEmpty == false) ? body : nil
        )
    }

    // MARK: - Pure Parsers (Unit-Tested)

    public static func isGmailURL(_ url: String) -> Bool {
        guard let parsed = URL(string: url), let host = parsed.host?.lowercased() else {
            return false
        }
        return host == "mail.google.com"
    }

    public static func parseGmailTab(url: String, title: String) -> GmailParsedTab {
        var subject = title.trimmingCharacters(in: .whitespacesAndNewlines)
        var account: String?

        // Typical titles: "Subject - alex@acme.dev - Acme Mail" or "Subject - user@gmail.com - Gmail".
        let segments = subject.components(separatedBy: " - ")
        if segments.count >= 3 {
            let last = segments.last?.lowercased() ?? ""
            if last.contains("mail") || last.contains("gmail") {
                let candidateAccount = segments[segments.count - 2].trimmingCharacters(in: .whitespaces)
                if candidateAccount.contains("@") {
                    account = candidateAccount
                    subject = segments.dropLast(2).joined(separator: " - ").trimmingCharacters(in: .whitespaces)
                }
            }
        } else if segments.count == 2 {
            let last = segments[1].lowercased()
            if last.contains("gmail") || last.contains("mail") {
                subject = segments[0].trimmingCharacters(in: .whitespaces)
            }
        }

        // Extract hash thread token from URLs like .../mail/u/0/#inbox/FMfcgz... or #all/...
        var threadHash: String?
        if let hashIndex = url.firstIndex(of: "#") {
            let fragment = String(url[url.index(after: hashIndex)...])
            let cleanFragment = fragment.components(separatedBy: "?").first ?? fragment
            let parts = cleanFragment.split(separator: "/").map(String.init)
            if parts.count >= 2, let last = parts.last, last.count >= 10 {
                threadHash = last
            }
        }

        let isThread = threadHash != nil
        return GmailParsedTab(
            subject: subject,
            account: account,
            threadHash: threadHash,
            isThreadView: isThread
        )
    }

    public static func parseSlackPermalink(from text: String) -> String? {
        let pattern = #"https://[a-zA-Z0-9._-]+\.slack\.com/archives/[CDG][A-Z0-9]+/p[0-9]+(?:\?[^\s<>)"']+)?"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return nil }
        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        guard let match = regex.firstMatch(in: text, range: range),
              let swiftRange = Range(match.range, in: text) else {
            return nil
        }
        return String(text[swiftRange])
    }

    public static func parseSlackWindowTitle(_ rawTitle: String) -> SlackParsedTitle {
        let cleaned = stripUnreadPrefix(rawTitle.trimmingCharacters(in: .whitespacesAndNewlines))
        guard !cleaned.isEmpty else {
            return SlackParsedTitle(channelName: nil, workspace: nil, isDirectMessage: false)
        }

        // Format A: "Slack | #channel | Workspace" or "Slack | Person | Workspace"
        if cleaned.contains(" | ") {
            let parts = cleaned.components(separatedBy: " | ").map { $0.trimmingCharacters(in: .whitespaces) }
            if parts.count >= 3 && parts[0].lowercased() == "slack" {
                let target = parts[1]
                let workspace = parts[2]
                return classifySlackTarget(target: target, workspace: workspace)
            }
            if parts.count == 2 && parts[0].lowercased() == "slack" {
                return SlackParsedTitle(channelName: nil, workspace: parts[1], isDirectMessage: false)
            }
        }

        // Format B: "channel (Channel) - Workspace - Slack" or "Name (DM) - Workspace - Slack"
        let dashParts = cleaned.components(separatedBy: " - ").map { $0.trimmingCharacters(in: .whitespaces) }
        if dashParts.count >= 3 && dashParts.last?.lowercased() == "slack" {
            let workspace = dashParts[dashParts.count - 2]
            let target = dashParts.dropLast(2).joined(separator: " - ")
            return classifySlackTarget(target: target, workspace: workspace)
        }

        if dashParts.count == 2 && dashParts.last?.lowercased() == "slack" {
            return classifySlackTarget(target: dashParts[0], workspace: nil)
        }

        return SlackParsedTitle(channelName: nil, workspace: nil, isDirectMessage: false)
    }

    private static func classifySlackTarget(target rawTarget: String, workspace: String?) -> SlackParsedTitle {
        var target = stripUnreadPrefix(rawTarget)
        var isChannel = false
        var isDM = false

        if target.hasSuffix(" (Channel)") {
            target = String(target.dropLast(" (Channel)".count))
            isChannel = true
        } else if target.hasSuffix(" (DM)") {
            target = String(target.dropLast(" (DM)".count))
            isDM = true
        } else if target.hasPrefix("#") {
            isChannel = true
        }

        let lower = target.lowercased()
        if target.isEmpty || genericSlackViews.contains(lower) {
            return SlackParsedTitle(channelName: nil, workspace: workspace, isDirectMessage: false)
        }

        if isChannel && !target.hasPrefix("#") {
            target = "#\(target)"
        }
        return SlackParsedTitle(channelName: target, workspace: workspace, isDirectMessage: isDM)
    }

    private static func stripUnreadPrefix(_ text: String) -> String {
        var result = text
        let patterns = [
            #"^\(\d+\+?\)\s+"#,
            #"^[*•●]\s+"#,
        ]
        for pattern in patterns {
            if let regex = try? NSRegularExpression(pattern: pattern) {
                let range = NSRange(result.startIndex..<result.endIndex, in: result)
                result = regex.stringByReplacingMatches(in: result, range: range, withTemplate: "")
            }
        }
        return result.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // MARK: - Accessibility & AppleScript Helpers

    public static func isAccessibilityTrusted() -> Bool {
        AXIsProcessTrusted()
    }

    public static func readFrontWindowTitle(pid: pid_t) -> String? {
        let appElement = AXUIElementCreateApplication(pid)
        var focusedWindow: CFTypeRef?
        let status = AXUIElementCopyAttributeValue(appElement, kAXFocusedWindowAttribute as CFString, &focusedWindow)
        guard status == .success, let windowElement = focusedWindow else { return nil }
        var titleValue: CFTypeRef?
        let titleStatus = AXUIElementCopyAttributeValue(windowElement as! AXUIElement, kAXTitleAttribute as CFString, &titleValue)
        guard titleStatus == .success, let title = titleValue as? String else { return nil }
        return title
    }

    public static func readSelectedText(pid: pid_t) -> String? {
        let appElement = AXUIElementCreateApplication(pid)
        // Electron and Chromium apps only expose full AX text attributes after AXEnhancedUserInterface is enabled.
        AXUIElementSetAttributeValue(appElement, "AXEnhancedUserInterface" as CFString, kCFBooleanTrue)

        var focusedElement: CFTypeRef?
        let status = AXUIElementCopyAttributeValue(appElement, kAXFocusedUIElementAttribute as CFString, &focusedElement)
        guard status == .success, let element = focusedElement else { return nil }
        var selectedValue: CFTypeRef?
        let selStatus = AXUIElementCopyAttributeValue(element as! AXUIElement, kAXSelectedTextAttribute as CFString, &selectedValue)
        guard selStatus == .success, let text = selectedValue as? String else { return nil }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    private static func runAppleScript(_ source: String) async -> String? {
        guard let output = try? await ProcessRunner.run(
            executable: "/usr/bin/osascript",
            arguments: ["-e", source],
            timeoutSeconds: 3
        ), output.exitCode == 0 else {
            return nil
        }
        return output.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func fallbackClipboardContext(_ clipboardText: String?) -> CapturedContext? {
        guard let clipboard = clipboardText?.trimmingCharacters(in: .whitespacesAndNewlines),
              !clipboard.isEmpty else {
            return nil
        }
        if let slackLink = parseSlackPermalink(from: clipboard) {
            return CapturedContext(
                kind: .slackMessage,
                appName: "Slack",
                title: "Copied Slack message link",
                subtitle: slackLink,
                url: slackLink,
                slackPermalink: slackLink
            )
        }
        return CapturedContext(
            kind: .clipboard,
            appName: "Clipboard",
            title: truncate(clipboard, max: 70),
            subtitle: "Clipboard",
            bodySnippet: clipboard
        )
    }

    private static func truncate(_ text: String, max: Int) -> String {
        let flat = text
            .replacingOccurrences(of: "\n", with: " ")
            .split(whereSeparator: { $0.isWhitespace })
            .joined(separator: " ")
        if flat.count <= max { return flat }
        return String(flat.prefix(max - 1)) + "…"
    }
}
