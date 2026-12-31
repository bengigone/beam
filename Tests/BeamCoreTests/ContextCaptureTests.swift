import Foundation
import Testing
@testable import BeamCore

@Suite("Context Capture Parsers")
struct ContextCaptureTests {
    @Test("Extracts Slack permalink with optional thread query params")
    func slackPermalinkExtraction() {
        let simple = "Check https://acme.slack.com/archives/C01EXAMPLE1/p1735648200123456 please"
        #expect(ContextCapture.parseSlackPermalink(from: simple) == "https://acme.slack.com/archives/C01EXAMPLE1/p1735648200123456")

        let threadLink = "https://acme-corp.slack.com/archives/D01ABC234/p1735648200123456?thread_ts=1735648100.000100&cid=D01ABC234"
        #expect(ContextCapture.parseSlackPermalink(from: threadLink) == threadLink)

        #expect(ContextCapture.parseSlackPermalink(from: "https://example.com/not-slack") == nil)
    }

    @Test("Parses modern and legacy Slack macOS window title formats")
    func slackWindowTitleFormats() {
        let pipeChannel = ContextCapture.parseSlackWindowTitle("Slack | #product-eng | Acme")
        #expect(pipeChannel.channelName == "#product-eng")
        #expect(pipeChannel.workspace == "Acme")
        #expect(pipeChannel.isDirectMessage == false)

        let dashChannel = ContextCapture.parseSlackWindowTitle("(3) product-eng (Channel) - Acme - Slack")
        #expect(dashChannel.channelName == "#product-eng")
        #expect(dashChannel.workspace == "Acme")

        let dashDM = ContextCapture.parseSlackWindowTitle("* Alex Rivera (DM) - Acme - Slack")
        #expect(dashDM.channelName == "Alex Rivera")
        #expect(dashDM.workspace == "Acme")
        #expect(dashDM.isDirectMessage == true)

        let genericView = ContextCapture.parseSlackWindowTitle("Threads - Acme - Slack")
        #expect(genericView.channelName == nil)
        #expect(genericView.workspace == "Acme")
    }

    @Test("Parses Gmail tab titles and thread hashes")
    func gmailTabParsing() {
        let url = "https://mail.google.com/mail/u/0/#inbox/FMfcgzQXKWpLzHbcdfghjkl"
        let title = "Q4 roadmap follow-up - alex@acme.dev - Acme Mail"
        let parsed = ContextCapture.parseGmailTab(url: url, title: title)

        #expect(ContextCapture.isGmailURL(url) == true)
        #expect(parsed.subject == "Q4 roadmap follow-up")
        #expect(parsed.account == "alex@acme.dev")
        #expect(parsed.threadHash == "FMfcgzQXKWpLzHbcdfghjkl")
        #expect(parsed.isThreadView == true)

        let inboxOnly = ContextCapture.parseGmailTab(
            url: "https://mail.google.com/mail/u/0/#inbox",
            title: "Inbox (12) - alex@gmail.com - Gmail"
        )
        #expect(inboxOnly.subject == "Inbox (12)")
        #expect(inboxOnly.account == "alex@gmail.com")
        #expect(inboxOnly.isThreadView == false)
    }

    @Test("Prioritizes Slack highlight, permalink, and recent clipboard text")
    func slackHighlightAndClipboardPriority() {
        let highlighted = ContextCapture.resolveSlackContext(
            windowTitle: "Slack | #product-eng | Acme",
            selectedText: "Can we ship the billing fix today?",
            clipboardText: "stale text",
            clipboardIsRecent: false
        )
        #expect(highlighted.kind == .slackMessage)
        #expect(highlighted.title == "Slack highlight · #product-eng")
        #expect(highlighted.bodySnippet == "Can we ship the billing fix today?")

        let copiedRecent = ContextCapture.resolveSlackContext(
            windowTitle: "Slack | #product-eng | Acme",
            selectedText: nil,
            clipboardText: "Copied message from Slack",
            clipboardIsRecent: true
        )
        #expect(copiedRecent.kind == .slackMessage)
        #expect(copiedRecent.title == "Slack clipboard · #product-eng")
        #expect(copiedRecent.bodySnippet == "Copied message from Slack")

        let staleClipboard = ContextCapture.resolveSlackContext(
            windowTitle: "Slack | #product-eng | Acme",
            selectedText: nil,
            clipboardText: "old unrelated clipboard",
            clipboardIsRecent: false
        )
        #expect(staleClipboard.kind == .slackChannel)
        #expect(staleClipboard.title == "#product-eng")
    }

    @Test("Only pairs a Slack highlight with a recently copied permalink")
    func slackHighlightIgnoresStalePermalink() {
        let permalink = "https://acme.slack.com/archives/C0123456789/p1700000000000100"

        let stale = ContextCapture.resolveSlackContext(
            windowTitle: "Slack | #product-eng | Acme",
            selectedText: "Can we ship the billing fix today?",
            clipboardText: permalink,
            clipboardIsRecent: false
        )
        #expect(stale.bodySnippet == "Can we ship the billing fix today?")
        #expect(stale.slackPermalink == nil)
        #expect(stale.url == nil)

        let recent = ContextCapture.resolveSlackContext(
            windowTitle: "Slack | #product-eng | Acme",
            selectedText: "Can we ship the billing fix today?",
            clipboardText: permalink,
            clipboardIsRecent: true
        )
        #expect(recent.slackPermalink == permalink)
        #expect(recent.url == permalink)
    }
}
