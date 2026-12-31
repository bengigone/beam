import Foundation

public struct HotkeyConfig: Codable, Equatable, Sendable {
    public var keyCode: UInt32
    public var modifiers: UInt32

    public init(keyCode: UInt32, modifiers: UInt32) {
        self.keyCode = keyCode
        self.modifiers = modifiers
    }

    // Option + Space (Carbon keyCode 49, optionKey 2048)
    public static let defaultHotkey = HotkeyConfig(keyCode: 49, modifiers: 2048)

    public var displayString: String {
        var parts: [String] = []
        if modifiers & 4096 != 0 { parts.append("⌃") } // controlKey
        if modifiers & 2048 != 0 { parts.append("⌥") } // optionKey
        if modifiers & 512 != 0 { parts.append("⇧") }  // shiftKey
        if modifiers & 256 != 0 { parts.append("⌘") }  // cmdKey
        parts.append(Self.keyLabel(for: keyCode))
        return parts.joined()
    }

    public static func keyLabel(for keyCode: UInt32) -> String {
        switch keyCode {
        case 49: return "Space"
        case 36: return "↩"
        case 48: return "⇥"
        case 51: return "⌫"
        case 53: return "Esc"
        case 0: return "A"
        case 11: return "B"
        case 8: return "C"
        case 2: return "D"
        case 14: return "E"
        case 3: return "F"
        case 5: return "G"
        case 4: return "H"
        case 34: return "I"
        case 38: return "J"
        case 40: return "K"
        case 37: return "L"
        case 46: return "M"
        case 45: return "N"
        case 31: return "O"
        case 35: return "P"
        case 12: return "Q"
        case 15: return "R"
        case 1: return "S"
        case 17: return "T"
        case 32: return "U"
        case 9: return "V"
        case 13: return "W"
        case 7: return "X"
        case 16: return "Y"
        case 6: return "Z"
        case 18: return "1"
        case 19: return "2"
        case 20: return "3"
        case 21: return "4"
        case 23: return "5"
        case 22: return "6"
        case 26: return "7"
        case 28: return "8"
        case 25: return "9"
        case 29: return "0"
        case 47: return "."
        case 44: return "/"
        case 41: return ";"
        default: return "Key(\(keyCode))"
        }
    }
}

public struct BeamSettings: Codable, Equatable, Sendable {
    public var hotkey: HotkeyConfig
    public var projects: [AgentProject]
    public var enabledTargets: [TargetKind]
    public var openAfterSendByDefault: Bool
    public var includeSettledT3Threads: Bool
    public var defaultT3Model: T3ModelSelection?

    public init(
        hotkey: HotkeyConfig = .defaultHotkey,
        projects: [AgentProject] = [],
        enabledTargets: [TargetKind] = TargetKind.allCases,
        openAfterSendByDefault: Bool = false,
        includeSettledT3Threads: Bool = false,
        defaultT3Model: T3ModelSelection? = nil
    ) {
        self.hotkey = hotkey
        self.projects = projects
        self.enabledTargets = enabledTargets
        self.openAfterSendByDefault = openAfterSendByDefault
        self.includeSettledT3Threads = includeSettledT3Threads
        self.defaultT3Model = defaultT3Model
    }
}

public final class SettingsStore: @unchecked Sendable {
    public static let slackTokenAccount = "slack_user_token"

    private let defaults: UserDefaults
    private let key = "co.beam.settings.v1"

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    public func load() -> BeamSettings {
        if let data = defaults.data(forKey: key),
           let decoded = try? JSONDecoder().decode(BeamSettings.self, from: data) {
            return decoded
        }
        let discovered = ProjectDiscovery.discoverProjects()
        let initial = BeamSettings(projects: discovered)
        save(initial)
        return initial
    }

    public func save(_ settings: BeamSettings) {
        if let data = try? JSONEncoder().encode(settings) {
            defaults.set(data, forKey: key)
        }
    }

    public func loadSlackToken() -> String? {
        KeychainStore.read(account: Self.slackTokenAccount)
    }

    public func saveSlackToken(_ token: String?) throws {
        let trimmed = token?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if trimmed.isEmpty {
            KeychainStore.delete(account: Self.slackTokenAccount)
        } else {
            try KeychainStore.save(trimmed, account: Self.slackTokenAccount)
        }
    }
}
