import Foundation

public protocol TargetAdapter: Sendable {
    var kind: TargetKind { get }
    func healthCheck(projects: [AgentProject]) async -> TargetHealth
    func loadDestinations(settings: BeamSettings) async -> [AgentDestination]
    func send(destination: AgentDestination, prompt: String, openAfterSend: Bool) async throws -> DispatchResult
}

public enum BeamDispatchError: Error, LocalizedError, Sendable {
    case unsupportedDestination
    case invalidURL
    case cliUnavailable(String)
    case openFailed(String)

    public var errorDescription: String? {
        switch self {
        case .unsupportedDestination:
            return "Destination is not supported by this target."
        case .invalidURL:
            return "Could not construct a valid deep link URL."
        case .cliUnavailable(let message):
            return message
        case .openFailed(let app):
            return "Could not open \(app)."
        }
    }
}
