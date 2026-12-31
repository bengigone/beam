import Foundation

public struct BeamBuildInfo: Equatable, Sendable {
    public let version: String
    public let commitSHA: String?
    public let sourceRepoPath: String?

    public init(version: String, commitSHA: String?, sourceRepoPath: String?) {
        self.version = version
        self.commitSHA = commitSHA
        self.sourceRepoPath = sourceRepoPath
    }

    public static func current(bundle: Bundle = .main) -> BeamBuildInfo {
        let info = bundle.infoDictionary ?? [:]
        let version = (info["CFBundleShortVersionString"] as? String) ?? "0.1.0"
        let rawSHA = (info["BeamCommitSHA"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        let rawRepo = (info["BeamSourceRepoPath"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        return BeamBuildInfo(
            version: version,
            commitSHA: (rawSHA?.isEmpty == false) ? rawSHA : nil,
            sourceRepoPath: (rawRepo?.isEmpty == false) ? rawRepo : nil
        )
    }

    public var shortCommitSHA: String? {
        guard let commitSHA, !commitSHA.isEmpty else { return nil }
        return String(commitSHA.prefix(7))
    }

    public var canSelfUpdateFromSource: Bool {
        guard let path = sourceRepoPath else { return false }
        let buildScript = (path as NSString).appendingPathComponent("scripts/build-app.sh")
        return FileManager.default.isExecutableFile(atPath: buildScript)
    }
}

public struct AvailableUpdate: Equatable, Sendable {
    public let remoteSHA: String
    public let summary: String
    public let releaseTag: String?
    public let releaseURL: URL

    public init(remoteSHA: String, summary: String, releaseTag: String?, releaseURL: URL) {
        self.remoteSHA = remoteSHA
        self.summary = summary
        self.releaseTag = releaseTag
        self.releaseURL = releaseURL
    }

    public var shortSHA: String {
        String(remoteSHA.prefix(7))
    }

    public var displayLabel: String {
        if let releaseTag, !releaseTag.isEmpty {
            return releaseTag
        }
        return shortSHA
    }
}

public enum UpdateError: Error, LocalizedError, Sendable {
    case missingSourceRepo
    case dirtyWorkingTree
    case nonMainBranch(String)
    case gitFailed(String)
    case buildFailed(String)

    public var errorDescription: String? {
        switch self {
        case .missingSourceRepo:
            return "Beam was not installed from a local git clone. Opening GitHub Releases instead."
        case .dirtyWorkingTree:
            return "Your local Beam repo has uncommitted changes. Commit or stash them before auto-updating."
        case .nonMainBranch(let branch):
            return "Your local Beam repo is on branch '\(branch)'. Switch to 'main' before auto-updating."
        case .gitFailed(let detail):
            return "Git update failed: \(detail)"
        case .buildFailed(let detail):
            return "Build failed (keeping current Beam running): \(detail)"
        }
    }
}

public enum UpdateChecker {
    public static let defaultRepoSlug = "bengigone/beam"

    public static func checkForUpdate(
        buildInfo: BeamBuildInfo = .current(),
        repoSlug: String = defaultRepoSlug
    ) async -> AvailableUpdate? {
        guard let commit = await fetchLatestMainCommit(repoSlug: repoSlug) else {
            return nil
        }

        if let localSHA = buildInfo.commitSHA,
           isSameCommit(local: localSHA, remote: commit.sha) {
            return nil
        }

        let release = await fetchLatestRelease(repoSlug: repoSlug)
        let fallbackURL = URL(string: "https://github.com/\(repoSlug)/releases/latest")!

        // When running a binary without a stamped commit SHA (e.g. `swift run`), compare release tag against bundle version.
        if buildInfo.commitSHA == nil,
           let tag = release?.tag,
           normalizeVersion(tag) == normalizeVersion(buildInfo.version) {
            return nil
        }

        return AvailableUpdate(
            remoteSHA: commit.sha,
            summary: commit.summary,
            releaseTag: release?.tag,
            releaseURL: release?.htmlURL ?? fallbackURL
        )
    }

    /// Pulls main, compiles a fresh release `dist/Beam.app` while Beam stays running,
    /// then spawns a detached handoff script to swap `/Applications/Beam.app` and relaunch.
    public static func installUpdateFromSource(
        repoPath: String,
        targetAppPath: String = "/Applications/Beam.app"
    ) async throws {
        let buildScript = (repoPath as NSString).appendingPathComponent("scripts/build-app.sh")
        guard FileManager.default.isExecutableFile(atPath: buildScript) else {
            throw UpdateError.missingSourceRepo
        }

        let statusOut = try await ProcessRunner.run(
            executable: "git",
            arguments: ["-C", repoPath, "status", "--porcelain"],
            timeoutSeconds: 10
        )
        guard statusOut.exitCode == 0 else {
            throw UpdateError.gitFailed(statusOut.stderr)
        }
        if !statusOut.stdout.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            throw UpdateError.dirtyWorkingTree
        }

        let branchOut = try await ProcessRunner.run(
            executable: "git",
            arguments: ["-C", repoPath, "branch", "--show-current"],
            timeoutSeconds: 10
        )
        let branch = branchOut.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
        if !branch.isEmpty && branch != "main" {
            throw UpdateError.nonMainBranch(branch)
        }

        let pullOut = try await ProcessRunner.run(
            executable: "git",
            arguments: ["-C", repoPath, "pull", "--ff-only", "origin", "main"],
            timeoutSeconds: 30
        )
        guard pullOut.exitCode == 0 else {
            throw UpdateError.gitFailed(pullOut.stderr.isEmpty ? pullOut.stdout : pullOut.stderr)
        }

        // Build before replacing the running app so any compile failure leaves Beam intact.
        let buildOut = try await ProcessRunner.run(
            executable: "/usr/bin/env",
            arguments: ["BEAM_RECORD_SOURCE_PATH=1", buildScript],
            workingDirectory: repoPath,
            timeoutSeconds: 180
        )
        guard buildOut.exitCode == 0 else {
            let detail = buildOut.stderr.trimmingCharacters(in: .whitespacesAndNewlines)
            throw UpdateError.buildFailed(detail.isEmpty ? "build-app.sh exited \(buildOut.exitCode)" : detail)
        }

        let builtApp = (repoPath as NSString).appendingPathComponent("dist/Beam.app")
        guard FileManager.default.fileExists(atPath: builtApp) else {
            throw UpdateError.buildFailed("Built bundle missing at \(builtApp)")
        }

        try spawnDetachedRelaunch(builtAppPath: builtApp, targetAppPath: targetAppPath)
    }

    private static func spawnDetachedRelaunch(builtAppPath: String, targetAppPath: String) throws {
        let pid = ProcessInfo.processInfo.processIdentifier
        let script = """
        for _ in 1 2 3 4 5 6 7 8 9 10; do
            kill -0 "$1" 2>/dev/null || break
            sleep 0.2
        done
        rm -rf "$3"
        cp -R "$2" "$3"
        open "$3"
        """
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = ["-c", script, "_", "\(pid)", builtAppPath, targetAppPath]
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
    }

    // MARK: - Parsers (Unit-Tested)

    public static func isSameCommit(local: String, remote: String) -> Bool {
        let a = local.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let b = remote.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !a.isEmpty, !b.isEmpty else { return false }
        return a == b || a.hasPrefix(b) || b.hasPrefix(a)
    }

    public static func normalizeVersion(_ raw: String) -> String {
        raw.trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
            .trimmingCharacters(in: CharacterSet(charactersIn: "v"))
    }

    public static func parseCommitResponse(_ data: Data) -> (sha: String, summary: String)? {
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let sha = obj["sha"] as? String, !sha.isEmpty else {
            return nil
        }
        let commit = obj["commit"] as? [String: Any]
        let fullMessage = (commit?["message"] as? String) ?? ""
        let firstLine = fullMessage
            .split(whereSeparator: \.isNewline)
            .first
            .map(String.init)?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? "New update available"
        return (sha, firstLine)
    }

    public static func parseReleaseResponse(_ data: Data) -> (tag: String, htmlURL: URL?)? {
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let tag = obj["tag_name"] as? String, !tag.isEmpty else {
            return nil
        }
        let url = (obj["html_url"] as? String).flatMap(URL.init(string:))
        return (tag, url)
    }

    private static func fetchLatestMainCommit(repoSlug: String) async -> (sha: String, summary: String)? {
        guard let url = URL(string: "https://api.github.com/repos/\(repoSlug)/commits/main") else { return nil }
        guard let data = await fetchGitHubJSON(url: url) else { return nil }
        return parseCommitResponse(data)
    }

    private static func fetchLatestRelease(repoSlug: String) async -> (tag: String, htmlURL: URL?)? {
        guard let url = URL(string: "https://api.github.com/repos/\(repoSlug)/releases/latest") else { return nil }
        guard let data = await fetchGitHubJSON(url: url) else { return nil }
        return parseReleaseResponse(data)
    }

    private static func fetchGitHubJSON(url: URL) async -> Data? {
        var request = URLRequest(url: url)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("Beam-macOS", forHTTPHeaderField: "User-Agent")
        request.timeoutInterval = 6
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              let http = response as? HTTPURLResponse,
              (200...299).contains(http.statusCode) else {
            return nil
        }
        return data
    }
}
