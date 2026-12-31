import Foundation
import Testing
@testable import BeamCore

@Suite("Update Checker")
struct UpdateCheckerTests {
    @Test("Parses GitHub commit API response and trims to first line")
    func parseCommitPayload() {
        let json = """
        {
          "sha": "a65c9c1f09b8d4c1e9f0123456789abcdef01234",
          "commit": {
            "message": "Don't attach stale Slack link\\n\\nDetailed body line."
          }
        }
        """
        let parsed = UpdateChecker.parseCommitResponse(Data(json.utf8))
        #expect(parsed?.sha == "a65c9c1f09b8d4c1e9f0123456789abcdef01234")
        #expect(parsed?.summary == "Don't attach stale Slack link")
    }

    @Test("Parses GitHub latest release API response")
    func parseReleasePayload() {
        let json = """
        {
          "tag_name": "v0.1.7",
          "html_url": "https://github.com/bengigone/beam/releases/tag/v0.1.7"
        }
        """
        let parsed = UpdateChecker.parseReleaseResponse(Data(json.utf8))
        #expect(parsed?.tag == "v0.1.7")
        #expect(parsed?.htmlURL?.absoluteString == "https://github.com/bengigone/beam/releases/tag/v0.1.7")
    }

    @Test("Matches full and short commit SHAs and normalizes version tags")
    func commitAndVersionComparison() {
        #expect(UpdateChecker.isSameCommit(local: "a65c9c1", remote: "a65c9c1f09b8d4c1e9f0"))
        #expect(UpdateChecker.isSameCommit(local: "A65C9C1F", remote: "a65c9c1f"))
        #expect(!UpdateChecker.isSameCommit(local: "a65c9c1", remote: "b999999"))
        #expect(UpdateChecker.normalizeVersion("v0.1.7") == "0.1.7")
        #expect(UpdateChecker.normalizeVersion("0.1.7") == "0.1.7")
    }
}
