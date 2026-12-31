import Foundation
import Testing
@testable import BeamCore

@Suite("Prompt Formatter")
struct PromptFormatterTests {
    @Test("Formats Slack message with user instruction and permalink")
    func slackMessagePrompt() {
        let ctx = CapturedContext(
            kind: .slackMessage,
            appName: "Slack",
            title: "Alex in #product-eng",
            url: "https://acme.slack.com/archives/C01EXAMPLE1/p1735648200123456",
            slackChannelName: "#product-eng",
            slackPermalink: "https://acme.slack.com/archives/C01EXAMPLE1/p1735648200123456",
            bodySnippet: "Can we ship the billing fix by Friday?"
        )
        let prompt = PromptFormatter.format(context: ctx, instruction: "Draft a concise reply")
        #expect(prompt.contains("Draft a concise reply"))
        #expect(prompt.contains("Slack message (#product-eng):"))
        #expect(prompt.contains("URL: https://acme.slack.com/archives/C01EXAMPLE1/p1735648200123456"))
        #expect(prompt.contains("Can we ship the billing fix by Friday?"))
    }

    @Test("Uses default instruction when note is empty on Gmail")
    func gmailDefaultPrompt() {
        let ctx = CapturedContext(
            kind: .gmail,
            appName: "Google Chrome",
            title: "API webhook migration timing",
            url: "https://mail.google.com/mail/u/0/#inbox/FMfcgzQXKWpLzHbc",
            emailSubject: "API webhook migration timing",
            emailSender: "Sam <sam@partner.example>",
            emailAccount: "alex@acme.dev",
            emailThreadId: "194a1234abcd"
        )
        let prompt = PromptFormatter.format(context: ctx, instruction: "   ")
        #expect(prompt.hasPrefix("Check this email thread"))
        #expect(prompt.contains("Subject: API webhook migration timing"))
        #expect(prompt.contains("From: Sam <sam@partner.example>"))
        #expect(prompt.contains("Thread ID: 194a1234abcd"))
    }

    @Test("Returns plain instruction when no context is attached")
    func plainPromptWithoutContext() {
        #expect(PromptFormatter.format(context: nil, instruction: "  Check linear  ") == "Check linear")
    }
}
