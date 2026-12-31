import Foundation
import Testing
@testable import BeamCore

@Suite("Fuzzy Matcher & Targets")
struct TargetsAndMatcherTests {
    @Test("Ranks prefix and multi-token matches accurately")
    func fuzzyRanking() {
        let items = [
            "Billing Redesign · T3 Code",
            "Onboarding Funnel · T3 Code",
            "New Claude Desktop Chat",
            "Webhook retry audit · Claude Code",
        ]
        let billingMatches = FuzzyMatcher.filter(items, query: "t3 billing") { $0 }
        #expect(billingMatches.first == "Billing Redesign · T3 Code")

        let retryMatches = FuzzyMatcher.filter(items, query: "retry") { $0 }
        #expect(retryMatches == ["Webhook retry audit · Claude Code"])
    }

    @Test("Decodes T3 thread list JSON payload")
    func decodeT3Threads() {
        let json = """
        [
          {
            "threadId": "abc-123",
            "projectId": "proj-1",
            "title": "Send to Agent Hotkey",
            "link": "https://app.t3.codes/threads/env/abc-123",
            "status": "running",
            "providerInstanceId": "antigravity",
            "model": "gemini-4-neon",
            "settled": false,
            "pinned": true,
            "waitingForInput": false,
            "parentThreadId": null,
            "updatedAt": "2026-12-31T12:52:20.145Z"
          }
        ]
        """
        let rows = T3CodeTarget.decodeThreads(from: json)
        #expect(rows.count == 1)
        #expect(rows[0].threadId == "abc-123")
        #expect(rows[0].pinned == true)
        #expect(rows[0].status == "running")
        #expect(rows[0].modelSelection == T3ModelSelection(provider: "antigravity", model: "gemini-4-neon"))

        let args = T3CodeTarget.buildStartArguments(projectPath: "/tmp/proj", modelSelection: rows[0].modelSelection)
        #expect(args == ["thread", "start", "--generate-title", "--json", "--provider", "antigravity", "--model", "gemini-4-neon", "/tmp/proj", "-"])
    }

    @Test("Parses Claude Code JSONL transcripts and ignores tmp directories")
    func parseClaudeSession() {
        let now = Date()
        let jsonl = """
        {"type":"custom-title","customTitle":"Fix checkout retry","sessionId":"sess-1"}
        {"type":"user","cwd":"/Users/dev/app","isSidechain":false,"message":{"role":"user","content":"Investigate retry bug"}}
        """
        let parsed = ClaudeCodeTarget.parseSessionTranscript(
            jsonlPrefix: jsonl,
            fileSessionId: "sess-1",
            modifiedAt: now
        )
        #expect(parsed?.title == "Fix checkout retry")
        #expect(parsed?.cwd == "/Users/dev/app")

        let tmpJsonl = """
        {"type":"user","cwd":"/private/tmp/scratch","isSidechain":false,"message":{"role":"user","content":"scratch"}}
        """
        let ignored = ClaudeCodeTarget.parseSessionTranscript(
            jsonlPrefix: tmpJsonl,
            fileSessionId: "sess-2",
            modifiedAt: now
        )
        #expect(ignored == nil)
    }

    @Test("Encodes and clamps Claude Desktop deep links")
    func claudeDesktopDeepLinks() {
        let chatURL = ClaudeDesktopTarget.buildChatDeepLink(prompt: "Hello & welcome")
        #expect(chatURL?.scheme == "claude")
        #expect(chatURL?.host == "claude.ai")
        #expect(chatURL?.path == "/new")
        #expect(chatURL?.absoluteString.contains("Hello") == true)

        let codeURL = ClaudeDesktopTarget.buildCodeDeepLink(prompt: "Fix bug", folder: "/Users/dev/my repo")
        #expect(codeURL?.host == "code")
        #expect(codeURL?.absoluteString.contains("folder=") == true)

        let huge = String(repeating: "a", count: 15_000)
        let clampedURL = ClaudeDesktopTarget.buildChatDeepLink(prompt: huge)
        let queryValue = URLComponents(url: clampedURL!, resolvingAgainstBaseURL: false)?
            .queryItems?.first(where: { $0.name == "q" })?.value
        #expect((queryValue?.count ?? 0) <= ClaudeDesktopTarget.maxDeepLinkPromptChars)
    }
}
