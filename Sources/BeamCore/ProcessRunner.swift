import Foundation

public struct ProcessOutput: Sendable {
    public let exitCode: Int32
    public let stdout: String
    public let stderr: String

    public init(exitCode: Int32, stdout: String, stderr: String) {
        self.exitCode = exitCode
        self.stdout = stdout
        self.stderr = stderr
    }
}

public enum ProcessError: Error, LocalizedError, Sendable {
    case binaryNotFound(String)
    case timedOut(String)
    case failed(command: String, exitCode: Int32, stderr: String)

    public var errorDescription: String? {
        switch self {
        case .binaryNotFound(let name):
            return "Could not find '\(name)' in PATH."
        case .timedOut(let command):
            return "Timed out running \(command)."
        case .failed(let command, let code, let stderr):
            let detail = stderr.trimmingCharacters(in: .whitespacesAndNewlines)
            return detail.isEmpty
                ? "\(command) exited with status \(code)."
                : "\(command) failed: \(detail)"
        }
    }
}

private final class LockedBox<T>: @unchecked Sendable {
    private let lock = NSLock()
    private var storage: T

    init(_ value: T) {
        self.storage = value
    }

    func withLock<R>(_ body: (inout T) -> R) -> R {
        lock.lock()
        defer { lock.unlock() }
        return body(&storage)
    }
}

public enum ProcessRunner {
    public static let standardSearchPaths: [String] = {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        return [
            "\(home)/.local/bin",
            "/opt/homebrew/bin",
            "/usr/local/bin",
            "\(home)/.volta/bin",
            "\(home)/.bun/bin",
            "/usr/bin",
            "/bin",
            "/usr/sbin",
            "/sbin",
        ]
    }()

    public static func resolveExecutable(_ name: String) -> String? {
        if name.hasPrefix("/") {
            return FileManager.default.isExecutableFile(atPath: name) ? name : nil
        }
        var searchDirs = standardSearchPaths
        if let envPath = ProcessInfo.processInfo.environment["PATH"] {
            for dir in envPath.split(separator: ":").map(String.init) where !searchDirs.contains(dir) {
                searchDirs.append(dir)
            }
        }
        for dir in searchDirs {
            let candidate = (dir as NSString).appendingPathComponent(name)
            if FileManager.default.isExecutableFile(atPath: candidate) {
                return candidate
            }
        }
        return nil
    }

    public static func run(
        executable: String,
        arguments: [String],
        stdin: String? = nil,
        workingDirectory: String? = nil,
        timeoutSeconds: TimeInterval = 12
    ) async throws -> ProcessOutput {
        guard let resolved = resolveExecutable(executable) else {
            throw ProcessError.binaryNotFound(executable)
        }

        return try await withCheckedThrowingContinuation { continuation in
            let queue = DispatchQueue(label: "co.beam.process.\(UUID().uuidString)")
            queue.async {
                let process = Process()
                process.executableURL = URL(fileURLWithPath: resolved)
                process.arguments = arguments
                if let workingDirectory {
                    process.currentDirectoryURL = URL(fileURLWithPath: workingDirectory)
                }

                var env = ProcessInfo.processInfo.environment
                let existingPath = env["PATH"] ?? ""
                let combined = standardSearchPaths + existingPath.split(separator: ":").map(String.init)
                var seen = Set<String>()
                let deduped = combined.filter { !$0.isEmpty && seen.insert($0).inserted }
                env["PATH"] = deduped.joined(separator: ":")
                process.environment = env

                let stdoutPipe = Pipe()
                let stderrPipe = Pipe()
                process.standardOutput = stdoutPipe
                process.standardError = stderrPipe

                let stdinPipe = Pipe()
                if stdin != nil {
                    process.standardInput = stdinPipe
                }

                let stateBox = LockedBox((finished: false, timedOut: false))
                let timer = DispatchSource.makeTimerSource(queue: queue)
                timer.schedule(deadline: .now() + timeoutSeconds)
                timer.setEventHandler {
                    let shouldTerminate = stateBox.withLock { state -> Bool in
                        guard !state.finished else { return false }
                        state.timedOut = true
                        return true
                    }
                    if shouldTerminate && process.isRunning {
                        process.terminate()
                    }
                }

                do {
                    try process.run()
                    timer.resume()

                    if let stdin, let data = stdin.data(using: .utf8) {
                        stdinPipe.fileHandleForWriting.write(data)
                        try? stdinPipe.fileHandleForWriting.close()
                    }

                    // Drain both pipes concurrently so large responses never deadlock waitUntilExit.
                    let stdoutBox = LockedBox(Data())
                    let stderrBox = LockedBox(Data())
                    let group = DispatchGroup()

                    group.enter()
                    DispatchQueue.global(qos: .userInitiated).async {
                        let data = stdoutPipe.fileHandleForReading.readDataToEndOfFile()
                        stdoutBox.withLock { $0 = data }
                        group.leave()
                    }
                    group.enter()
                    DispatchQueue.global(qos: .userInitiated).async {
                        let data = stderrPipe.fileHandleForReading.readDataToEndOfFile()
                        stderrBox.withLock { $0 = data }
                        group.leave()
                    }

                    process.waitUntilExit()
                    group.wait()

                    let didTimeout = stateBox.withLock { state -> Bool in
                        state.finished = true
                        return state.timedOut
                    }
                    timer.cancel()

                    if didTimeout {
                        continuation.resume(throwing: ProcessError.timedOut(executable))
                        return
                    }

                    let stdoutData = stdoutBox.withLock { $0 }
                    let stderrData = stderrBox.withLock { $0 }
                    let output = ProcessOutput(
                        exitCode: process.terminationStatus,
                        stdout: String(data: stdoutData, encoding: .utf8) ?? "",
                        stderr: String(data: stderrData, encoding: .utf8) ?? ""
                    )
                    continuation.resume(returning: output)
                } catch {
                    timer.cancel()
                    continuation.resume(throwing: error)
                }
            }
        }
    }
}
