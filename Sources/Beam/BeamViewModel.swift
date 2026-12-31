import AppKit
import BeamCore
import Foundation
import Observation

public enum HUDFocusField: Equatable {
    case search
    case instruction
}

public enum TargetFilter: Equatable, Hashable, CaseIterable, Identifiable {
    case all
    case t3Code
    case claudeCode
    case claudeDesktop

    public var id: String {
        switch self {
        case .all: return "all"
        case .t3Code: return "t3"
        case .claudeCode: return "claude_code"
        case .claudeDesktop: return "claude_desktop"
        }
    }

    public var label: String {
        switch self {
        case .all: return "All"
        case .t3Code: return "T3 Code"
        case .claudeCode: return "Claude Code"
        case .claudeDesktop: return "Claude Desktop"
        }
    }

    public var targetKind: TargetKind? {
        switch self {
        case .all: return nil
        case .t3Code: return .t3Code
        case .claudeCode: return .claudeCode
        case .claudeDesktop: return .claudeDesktop
        }
    }
}

@MainActor
@Observable
final class BeamViewModel {
    var settings: BeamSettings
    var context: CapturedContext?
    var slackMessages: [SlackRecentMessage] = []
    var selectedSlackMessageId: String?
    var isLoadingSlackMessages = false

    var destinations: [AgentDestination] = []
    var isRefreshingDestinations = false

    var searchQuery: String = "" {
        didSet { reconcileSelection() }
    }
    var instructionText: String = ""
    var activeFilter: TargetFilter = .all {
        didSet { reconcileSelection() }
    }
    var selectedDestinationId: String?
    var focusedField: HUDFocusField = .search
    var focusNonce: Int = 0

    var isSending = false
    var inlineError: String?
    var targetHealth: [TargetHealth] = []
    var recentT3Models: [T3ModelSelection] = []

    let buildInfo: BeamBuildInfo = .current()
    var availableUpdate: AvailableUpdate?
    var isCheckingForUpdates = false
    var isInstallingUpdate = false
    var updateStatusMessage: String?

    let settingsStore: SettingsStore
    private let slackClient = SlackClient()
    private let adapters: [TargetKind: any TargetAdapter]

    var onRequestDismiss: (() -> Void)?
    var onRequestOpenSettings: (() -> Void)?
    var onDispatchComplete: ((DispatchResult) -> Void)?
    var onDispatchError: ((String) -> Void)?
    var onHotkeyChanged: ((HotkeyConfig) -> Void)?
    var onUpdateStateChanged: ((AvailableUpdate?) -> Void)?
    var onNotifyUser: ((String, Bool, URL?) -> Void)?
    var onRequestTerminateForUpdate: (() -> Void)?

    private var lastFrontmostApp: FrontmostAppSnapshot?
    private var refreshTask: Task<Void, Never>?
    private var slackTask: Task<Void, Never>?
    private var lastNotifiedUpdateSHA: String?

    init(settingsStore: SettingsStore = SettingsStore()) {
        self.settingsStore = settingsStore
        self.settings = settingsStore.load()
        self.adapters = [
            .t3Code: T3CodeTarget(),
            .claudeCode: ClaudeCodeTarget(),
            .claudeDesktop: ClaudeDesktopTarget(),
        ]
    }

    var filteredDestinations: [AgentDestination] {
        let enabledSet = Set(settings.enabledTargets)
        let byTarget = destinations.filter { dest in
            guard enabledSet.contains(dest.target) else { return false }
            if let required = activeFilter.targetKind {
                return dest.target == required
            }
            return true
        }
        return FuzzyMatcher.filter(byTarget, query: searchQuery) { $0.searchableText }
    }

    var newActionDestinations: [AgentDestination] {
        filteredDestinations.filter(\.isNewAction)
    }

    var existingDestinations: [AgentDestination] {
        filteredDestinations.filter { !$0.isNewAction }
    }

    var orderedVisibleDestinations: [AgentDestination] {
        if !searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return filteredDestinations
        }
        return newActionDestinations + existingDestinations
    }

    var selectedDestination: AgentDestination? {
        let list = orderedVisibleDestinations
        if let id = selectedDestinationId, let found = list.first(where: { $0.id == id }) {
            return found
        }
        return list.first
    }

    var hasSlackToken: Bool {
        guard let token = settingsStore.loadSlackToken() else { return false }
        return !token.isEmpty
    }

    func prepareForShow(frontmost: FrontmostAppSnapshot?, clipboard: String?, clipboardIsRecent: Bool = false) {
        lastFrontmostApp = frontmost
        searchQuery = ""
        instructionText = ""
        inlineError = nil
        focusedField = .search
        focusNonce += 1
        slackMessages = []
        selectedSlackMessageId = nil

        if destinations.isEmpty {
            destinations = buildQuickActionsOnly()
        }
        reconcileSelection()

        Task { @MainActor [weak self] in
            guard let self else { return }
            let captured = await ContextCapture.capture(
                frontmost: frontmost,
                clipboardText: clipboard,
                clipboardIsRecent: clipboardIsRecent
            )
            self.context = captured

            if let captured,
               (captured.kind == .slackChannel || captured.kind == .slackMessage),
               let channelName = captured.slackChannelName,
               let token = self.settingsStore.loadSlackToken(),
               !token.isEmpty {
                let alreadyHasSpecificMessage = captured.kind == .slackMessage
                self.loadSlackRecentMessages(channelName: channelName, token: token, hasClipboardLink: alreadyHasSpecificMessage)
            }
        }

        refreshDestinations()
    }

    func warmCacheInBackground() {
        refreshDestinations()
    }

    func refreshContext() {
        let clipboard = ContextCapture.readClipboardString()
        Task { @MainActor [weak self] in
            guard let self else { return }
            self.context = await ContextCapture.capture(frontmost: self.lastFrontmostApp, clipboardText: clipboard)
        }
    }

    func attachClipboardContext() {
        guard let clip = ContextCapture.readClipboardString()?.trimmingCharacters(in: .whitespacesAndNewlines),
              !clip.isEmpty else {
            return
        }
        if let permalink = ContextCapture.parseSlackPermalink(from: clip) {
            context = CapturedContext(
                kind: .slackMessage,
                appName: "Slack",
                title: "Copied Slack message link",
                subtitle: permalink,
                url: permalink,
                slackPermalink: permalink
            )
        } else if clip.hasPrefix("http://") || clip.hasPrefix("https://") {
            context = CapturedContext(
                kind: .webPage,
                appName: "Clipboard",
                title: clip,
                subtitle: "Clipboard URL",
                url: clip
            )
        } else {
            context = CapturedContext(
                kind: .clipboard,
                appName: "Clipboard",
                title: String(clip.prefix(70)),
                subtitle: "Clipboard text",
                bodySnippet: clip
            )
        }
    }

    func clearContext() {
        context = nil
        slackMessages = []
        selectedSlackMessageId = nil
    }

    func selectSlackMessage(_ message: SlackRecentMessage) {
        selectedSlackMessageId = message.id
        if let current = context {
            context = current.applying(slackMessage: message)
        } else {
            context = CapturedContext(
                kind: .slackMessage,
                appName: "Slack",
                title: "\(message.author) in \(message.channelName)",
                subtitle: message.singleLinePreview,
                url: message.permalink,
                slackChannelName: message.channelName,
                slackPermalink: message.permalink,
                bodySnippet: message.text
            )
        }
    }

    func refreshDestinations() {
        refreshTask?.cancel()
        isRefreshingDestinations = true
        let currentSettings = settings
        let activeAdapters = currentSettings.enabledTargets.compactMap { adapters[$0] }

        refreshTask = Task { @MainActor [weak self] in
            guard let self else { return }
            let collected = await withTaskGroup(of: (TargetKind, [AgentDestination]).self) { group in
                for adapter in activeAdapters {
                    group.addTask {
                        let items = await adapter.loadDestinations(settings: currentSettings)
                        return (adapter.kind, items)
                    }
                }
                var byKind: [TargetKind: [AgentDestination]] = [:]
                for await (kind, items) in group {
                    byKind[kind] = items
                }
                return byKind
            }

            if Task.isCancelled { return }

            var merged: [AgentDestination] = []
            for kind in currentSettings.enabledTargets {
                if let list = collected[kind] {
                    merged.append(contentsOf: list)
                }
            }
            self.destinations = merged
            self.isRefreshingDestinations = false
            self.reconcileSelection()
        }
    }

    func refreshHealth() {
        let projects = settings.projects
        let allAdapters = TargetKind.allCases.compactMap { adapters[$0] }
        Task { @MainActor [weak self] in
            guard let self else { return }
            var results: [TargetHealth] = []
            for adapter in allAdapters {
                let status = await adapter.healthCheck(projects: projects)
                results.append(status)
            }
            self.targetHealth = results
            self.recentT3Models = await T3CodeTarget.discoverRecentModels(projects: projects)
        }
    }

    func moveSelection(delta: Int) {
        let list = orderedVisibleDestinations
        guard !list.isEmpty else { return }
        guard let currentId = selectedDestinationId,
              let index = list.firstIndex(where: { $0.id == currentId }) else {
            selectedDestinationId = list.first?.id
            return
        }
        let nextIndex = max(0, min(list.count - 1, index + delta))
        selectedDestinationId = list[nextIndex].id
    }

    func toggleFocusField() {
        focusedField = (focusedField == .search) ? .instruction : .search
        focusNonce += 1
    }

    func sendSelected(openAfterSend: Bool? = nil) {
        guard !isSending else { return }
        guard let destination = selectedDestination else {
            inlineError = "Pick a destination first."
            return
        }

        let prompt = PromptFormatter.format(context: context, instruction: instructionText)
        guard !prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            inlineError = "Add a note or capture context before sending."
            focusedField = .instruction
            return
        }

        guard let adapter = adapters[destination.target] else {
            inlineError = "Target adapter unavailable."
            return
        }

        let shouldOpen = openAfterSend ?? settings.openAfterSendByDefault
        isSending = true
        inlineError = nil

        Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                let result = try await adapter.send(
                    destination: destination,
                    prompt: prompt,
                    openAfterSend: shouldOpen
                )
                self.isSending = false
                self.onRequestDismiss?()
                self.onDispatchComplete?(result)
                self.refreshDestinations()
            } catch {
                self.isSending = false
                self.inlineError = error.localizedDescription
                self.onDispatchError?(error.localizedDescription)
            }
        }
    }

    // MARK: - Settings Mutations

    func updateSettings(_ mutate: (inout BeamSettings) -> Void) {
        let previousHotkey = settings.hotkey
        mutate(&settings)
        settingsStore.save(settings)
        if settings.hotkey != previousHotkey {
            onHotkeyChanged?(settings.hotkey)
        }
        refreshDestinations()
    }

    func rediscoverProjects() {
        let discovered = ProjectDiscovery.discoverProjects()
        updateSettings { cfg in
            var existing = Set(cfg.projects.map(\.path))
            for project in discovered where existing.insert(project.path).inserted {
                cfg.projects.append(project)
            }
        }
    }

    // MARK: - Updates

    func checkForUpdates(userInitiated: Bool) {
        guard !isCheckingForUpdates, !isInstallingUpdate else { return }
        isCheckingForUpdates = true
        if userInitiated {
            updateStatusMessage = "Checking GitHub for updates…"
        }

        let currentBuild = buildInfo
        Task { @MainActor [weak self] in
            guard let self else { return }
            let update = await UpdateChecker.checkForUpdate(buildInfo: currentBuild)
            self.isCheckingForUpdates = false
            self.availableUpdate = update
            self.onUpdateStateChanged?(update)

            if let update {
                self.updateStatusMessage = "Update \(update.displayLabel) available: \(update.summary)"
                if userInitiated || self.lastNotifiedUpdateSHA != update.remoteSHA {
                    self.lastNotifiedUpdateSHA = update.remoteSHA
                    let suffix = currentBuild.canSelfUpdateFromSource
                        ? "Click UFO icon → Update & Relaunch"
                        : "Open Releases to download"
                    self.onNotifyUser?(
                        "Beam \(update.displayLabel) available — \(suffix)",
                        false,
                        currentBuild.canSelfUpdateFromSource ? nil : update.releaseURL
                    )
                }
            } else if userInitiated {
                self.updateStatusMessage = "Beam is up to date (\(currentBuild.version))."
                self.onNotifyUser?("Beam is up to date (\(currentBuild.version))", false, nil)
            }
        }
    }

    func installAvailableUpdate() {
        guard !isInstallingUpdate else { return }
        let releaseURL = availableUpdate?.releaseURL
            ?? URL(string: "https://github.com/\(UpdateChecker.defaultRepoSlug)/releases/latest")!

        guard let repoPath = buildInfo.sourceRepoPath, buildInfo.canSelfUpdateFromSource else {
            NSWorkspace.shared.open(releaseURL)
            return
        }

        isInstallingUpdate = true
        updateStatusMessage = "Pulling latest main and rebuilding Beam…"
        onNotifyUser?("Updating Beam in the background…", false, nil)

        Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                try await UpdateChecker.installUpdateFromSource(repoPath: repoPath)
                self.updateStatusMessage = "Restarting into updated Beam…"
                self.onRequestTerminateForUpdate?()
            } catch {
                self.isInstallingUpdate = false
                self.updateStatusMessage = error.localizedDescription
                self.onNotifyUser?(error.localizedDescription, true, nil)
            }
        }
    }

    // MARK: - Private

    private func loadSlackRecentMessages(channelName: String, token: String, hasClipboardLink: Bool) {
        slackTask?.cancel()
        isLoadingSlackMessages = true
        slackTask = Task { @MainActor [weak self] in
            guard let self else { return }
            let fetched = (try? await self.slackClient.fetchRecentMessages(channelQuery: channelName, token: token, limit: 5)) ?? []
            if Task.isCancelled { return }
            self.isLoadingSlackMessages = false
            self.slackMessages = fetched
            // Auto-select the newest message when the user didn't already copy a specific permalink.
            if !hasClipboardLink, let first = fetched.first {
                self.selectSlackMessage(first)
            }
        }
    }

    private func buildQuickActionsOnly() -> [AgentDestination] {
        var quick: [AgentDestination] = []
        if settings.enabledTargets.contains(.t3Code) {
            for project in settings.projects.prefix(3) {
                quick.append(
                    AgentDestination(
                        id: "t3:new:\(project.path)",
                        target: .t3Code,
                        title: "New T3 Agent · \(project.name)",
                        subtitle: "Start a fresh thread in \(project.name)",
                        badge: "New",
                        isNewAction: true,
                        mode: .newT3Thread(project: project, modelSelection: settings.defaultT3Model)
                    )
                )
            }
        }
        if settings.enabledTargets.contains(.claudeDesktop) {
            quick.append(
                AgentDestination(
                    id: "claude-desktop:new-chat",
                    target: .claudeDesktop,
                    title: "New Claude Desktop Chat",
                    subtitle: "Open Claude.app with prompt prefilled",
                    badge: "New Chat",
                    isNewAction: true,
                    mode: .newClaudeDesktopChat
                )
            )
        }
        return quick
    }

    private func reconcileSelection() {
        let list = orderedVisibleDestinations
        if let id = selectedDestinationId, list.contains(where: { $0.id == id }) {
            return
        }
        selectedDestinationId = list.first?.id
    }
}
