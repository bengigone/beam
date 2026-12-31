import AppKit
import BeamCore
import Carbon
import SwiftUI

struct SettingsView: View {
    @Bindable var viewModel: BeamViewModel
    @State private var slackTokenInput: String = ""
    @State private var slackStatusMessage: String?
    @State private var isRecordingHotkey = false
    @State private var accessibilityGranted = ContextCapture.isAccessibilityTrusted()

    var body: some View {
        TabView {
            generalTab
                .tabItem { Label("General", systemImage: "gearshape") }

            projectsTab
                .tabItem { Label("Projects", systemImage: "folder") }

            targetsTab
                .tabItem { Label("Targets", systemImage: "bolt.horizontal.circle") }

            slackTab
                .tabItem { Label("Slack", systemImage: "number.square") }
        }
        .padding(18)
        .frame(width: 540, height: 470)
        .onAppear {
            slackTokenInput = viewModel.settingsStore.loadSlackToken() ?? ""
            accessibilityGranted = ContextCapture.isAccessibilityTrusted()
            viewModel.refreshHealth()
        }
    }

    // MARK: - General

    private var generalTab: some View {
        Form {
            Section("Global Hotkey") {
                HStack {
                    Text("Open Beam from anywhere")
                    Spacer()
                    HotkeyRecorderButton(
                        hotkey: viewModel.settings.hotkey,
                        isRecording: $isRecordingHotkey
                    ) { newConfig in
                        viewModel.updateSettings { $0.hotkey = newConfig }
                    }
                }
                Text("Works globally over full-screen apps without Accessibility permissions.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("Behavior") {
                Toggle("Open thread/app after sending by default", isOn: Binding(
                    get: { viewModel.settings.openAfterSendByDefault },
                    set: { val in viewModel.updateSettings { $0.openAfterSendByDefault = val } }
                ))
                Toggle("Show settled T3 Code threads", isOn: Binding(
                    get: { viewModel.settings.includeSettledT3Threads },
                    set: { val in viewModel.updateSettings { $0.includeSettledT3Threads = val } }
                ))
            }

            Section("Updates") {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        let shaSuffix = viewModel.buildInfo.shortCommitSHA.map { " (\($0))" } ?? ""
                        Text("Beam \(viewModel.buildInfo.version)\(shaSuffix)")
                            .fontWeight(.medium)
                        if let status = viewModel.updateStatusMessage {
                            Text(status)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(2)
                        } else {
                            Text("Checks GitHub automatically every 30 minutes.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    Spacer()
                    if viewModel.availableUpdate != nil {
                        Button(viewModel.isInstallingUpdate ? "Updating…" : "Update & Relaunch") {
                            viewModel.installAvailableUpdate()
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                        .disabled(viewModel.isInstallingUpdate)
                    } else {
                        Button(viewModel.isCheckingForUpdates ? "Checking…" : "Check Now") {
                            viewModel.checkForUpdates(userInitiated: true)
                        }
                        .controlSize(.small)
                        .disabled(viewModel.isCheckingForUpdates)
                    }
                }
            }

            Section("macOS Permissions") {
                HStack {
                    Image(systemName: accessibilityGranted ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                        .foregroundStyle(accessibilityGranted ? .green : .orange)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Accessibility")
                            .fontWeight(.medium)
                        Text(accessibilityGranted
                             ? "Granted — Beam can read Slack window titles and highlighted text."
                             : "Needed to read Slack's active channel/DM and selected text.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("Open Settings") {
                        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
                            NSWorkspace.shared.open(url)
                        }
                    }
                    .controlSize(.small)
                }

                HStack {
                    Image(systemName: "info.circle")
                        .foregroundStyle(.secondary)
                    Text("Browser/Mail capture uses macOS Automation permissions prompted on first capture. For exact Gmail sender & thread ID, enable View → Developer → Allow JavaScript from Apple Events in Chrome.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .formStyle(.grouped)
    }

    // MARK: - Projects

    private var projectsTab: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Project folders queried for T3 Code threads and new agents:")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Auto-Discover") {
                    viewModel.rediscoverProjects()
                }
                Button("Add Folder…") {
                    pickFolder()
                }
                .buttonStyle(.borderedProminent)
            }

            List {
                ForEach(Array(viewModel.settings.projects.enumerated()), id: \.element.id) { index, project in
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(project.name).fontWeight(.medium)
                            Text(project.path)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                        Spacer()
                        if index > 0 {
                            Button {
                                viewModel.updateSettings { cfg in
                                    cfg.projects.swapAt(index, index - 1)
                                }
                            } label: {
                                Image(systemName: "chevron.up")
                            }
                            .buttonStyle(.plain)
                        }
                        Button {
                            viewModel.updateSettings { cfg in
                                cfg.projects.removeAll { $0.id == project.id }
                            }
                        } label: {
                            Image(systemName: "trash")
                                .foregroundStyle(.red)
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.vertical, 2)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 8))
        }
    }

    // MARK: - Targets

    private var targetsTab: some View {
        Form {
            Section("Enabled Agent Targets") {
                ForEach(TargetKind.allCases) { kind in
                    let isEnabled = viewModel.settings.enabledTargets.contains(kind)
                    let health = viewModel.targetHealth.first(where: { $0.target == kind })
                    HStack {
                        Toggle(isOn: Binding(
                            get: { isEnabled },
                            set: { enabled in
                                viewModel.updateSettings { cfg in
                                    if enabled {
                                        if !cfg.enabledTargets.contains(kind) {
                                            cfg.enabledTargets.append(kind)
                                        }
                                    } else {
                                        cfg.enabledTargets.removeAll { $0 == kind }
                                    }
                                }
                            }
                        )) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(kind.displayName).fontWeight(.medium)
                                if let health {
                                    HStack(spacing: 4) {
                                        Circle()
                                            .fill(health.isAvailable ? Color.green : Color.orange)
                                            .frame(width: 7, height: 7)
                                        Text(health.detail)
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                }
                            }
                        }
                    }
                }
            }

            Section("T3 Code Default Model (for New Agents)") {
                Picker("Model", selection: Binding<T3ModelSelection?>(
                    get: { viewModel.settings.defaultT3Model },
                    set: { picked in viewModel.updateSettings { $0.defaultT3Model = picked } }
                )) {
                    Text("Auto (match project's latest thread)").tag(Optional<T3ModelSelection>.none)
                    ForEach(viewModel.recentT3Models, id: \.self) { option in
                        Text(option.displayName).tag(Optional(option))
                    }
                }
                Text("Used when starting a brand-new T3 thread.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            HStack {
                Spacer()
                Button("Re-check CLIs & Apps") {
                    viewModel.refreshHealth()
                }
            }
        }
        .formStyle(.grouped)
    }

    // MARK: - Slack

    private var slackTab: some View {
        Form {
            Section("Optional Slack Live Message Picker") {
                Text("Without a token, Beam still auto-detects copied Slack links and reads your active channel name. Add a Slack User Token (xoxp-…) to pick from the last 5 messages in your active Slack channel/DM without copying anything.")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                SecureField("xoxp-… (stored in macOS Keychain)", text: $slackTokenInput)
                    .textFieldStyle(.roundedBorder)

                HStack {
                    Button("Save to Keychain") {
                        do {
                            try viewModel.settingsStore.saveSlackToken(slackTokenInput)
                            slackStatusMessage = slackTokenInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                                ? "Cleared token from Keychain."
                                : "Saved securely in macOS Keychain."
                        } catch {
                            slackStatusMessage = "Failed to save: \(error.localizedDescription)"
                        }
                    }
                    .buttonStyle(.borderedProminent)

                    Button("Clear") {
                        slackTokenInput = ""
                        try? viewModel.settingsStore.saveSlackToken(nil)
                        slackStatusMessage = "Removed token from Keychain."
                    }

                    if let msg = slackStatusMessage {
                        Text(msg)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                Text("Required read-only scopes: channels:read, groups:read, im:read, mpim:read, channels:history, groups:history, im:history, mpim:history, users:read")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }
        }
        .formStyle(.grouped)
    }

    private func pickFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.prompt = "Add Project"
        if panel.runModal() == .OK, let url = panel.url {
            let project = AgentProject(path: url.path)
            viewModel.updateSettings { cfg in
                if !cfg.projects.contains(where: { $0.path == project.path }) {
                    cfg.projects.append(project)
                }
            }
        }
    }
}

private struct HotkeyRecorderButton: View {
    let hotkey: HotkeyConfig
    @Binding var isRecording: Bool
    let onCaptured: (HotkeyConfig) -> Void

    @State private var monitor: Any?

    var body: some View {
        Button {
            if isRecording {
                stopRecording()
            } else {
                startRecording()
            }
        } label: {
            Text(isRecording ? "Press shortcut…" : hotkey.displayString)
                .font(.system(size: 12.5, weight: .semibold, design: .monospaced))
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(isRecording ? Color.accentColor.opacity(0.2) : Color.primary.opacity(0.08))
                )
        }
        .buttonStyle(.plain)
        .onDisappear { stopRecording() }
    }

    private func startRecording() {
        isRecording = true
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            if event.keyCode == 53 { // Escape cancels recording
                stopRecording()
                return nil
            }
            var carbonModifiers: UInt32 = 0
            if event.modifierFlags.contains(.command) { carbonModifiers |= UInt32(cmdKey) }
            if event.modifierFlags.contains(.shift) { carbonModifiers |= UInt32(shiftKey) }
            if event.modifierFlags.contains(.option) { carbonModifiers |= UInt32(optionKey) }
            if event.modifierFlags.contains(.control) { carbonModifiers |= UInt32(controlKey) }

            guard carbonModifiers != 0 else { return nil }
            let captured = HotkeyConfig(keyCode: UInt32(event.keyCode), modifiers: carbonModifiers)
            onCaptured(captured)
            stopRecording()
            return nil
        }
    }

    private func stopRecording() {
        isRecording = false
        if let monitor {
            NSEvent.removeMonitor(monitor)
            self.monitor = nil
        }
    }
}
