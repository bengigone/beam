import BeamCore
import SwiftUI

struct BeamHUDView: View {
    @Bindable var viewModel: BeamViewModel
    @FocusState private var swiftUIFocus: HUDFocusField?
    @State private var hoveredDestinationId: String?

    var body: some View {
        ZStack {
            VisualEffectBackground(material: .hudWindow, blendingMode: .behindWindow)

            VStack(spacing: 0) {
                contextSection
                Divider().opacity(0.4)
                searchAndFilterBar
                Divider().opacity(0.35)
                destinationList
                Divider().opacity(0.35)
                instructionComposer
                footerBar
            }
        }
        .frame(width: 660, height: 600)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.14), lineWidth: 1)
        )
        .onChange(of: viewModel.focusNonce) { _, _ in
            let target = viewModel.focusedField
            DispatchQueue.main.async {
                swiftUIFocus = target
            }
        }
        .onChange(of: swiftUIFocus) { _, newValue in
            if let newValue, viewModel.focusedField != newValue {
                viewModel.focusedField = newValue
            }
        }
        .onAppear {
            DispatchQueue.main.async {
                swiftUIFocus = viewModel.focusedField
            }
        }
    }

    // MARK: - Context Header

    @ViewBuilder
    private var contextSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let ctx = viewModel.context {
                HStack(spacing: 10) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(sourceAccent(ctx.kind).opacity(0.18))
                            .frame(width: 30, height: 30)
                        Image(systemName: ctx.kind.symbolName)
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(sourceAccent(ctx.kind))
                    }

                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            Text(ctx.kind.displayName.uppercased())
                                .font(.system(size: 10, weight: .bold))
                                .tracking(0.5)
                                .foregroundStyle(sourceAccent(ctx.kind))

                            Text(ctx.title)
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(.primary)
                                .lineLimit(1)
                        }
                        if let subtitle = ctx.subtitle, !subtitle.isEmpty {
                            Text(subtitle)
                                .font(.system(size: 11.5))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    }

                    Spacer(minLength: 6)

                    Button {
                        viewModel.attachClipboardContext()
                    } label: {
                        Image(systemName: "doc.on.clipboard")
                            .font(.system(size: 12))
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
                    .help("Use clipboard instead")

                    Button {
                        viewModel.clearContext()
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 13))
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
                    .help("Clear attached context")
                }

                // Live Slack message picker strip (when Slack token is configured).
                if !viewModel.slackMessages.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(Array(viewModel.slackMessages.enumerated()), id: \.element.id) { index, msg in
                                let isSelected = viewModel.selectedSlackMessageId == msg.id
                                Button {
                                    viewModel.selectSlackMessage(msg)
                                } label: {
                                    HStack(spacing: 5) {
                                        Text("⌥\(index + 1)")
                                            .font(.system(size: 10, weight: .semibold, design: .monospaced))
                                            .foregroundStyle(isSelected ? .white.opacity(0.85) : .secondary)
                                        Text("\(msg.author):")
                                            .font(.system(size: 11, weight: .semibold))
                                            .lineLimit(1)
                                        Text(msg.singleLinePreview)
                                            .font(.system(size: 11))
                                            .lineLimit(1)
                                            .frame(maxWidth: 180, alignment: .leading)
                                    }
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 5)
                                    .background(
                                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                                            .fill(isSelected ? Color.accentColor : Color.primary.opacity(0.07))
                                    )
                                    .foregroundStyle(isSelected ? .white : .primary)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                } else if viewModel.isLoadingSlackMessages {
                    HStack(spacing: 6) {
                        ProgressView().controlSize(.mini)
                        Text("Loading recent messages in \(ctx.slackChannelName ?? "Slack")…")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }
                }
            } else {
                HStack(spacing: 8) {
                    Image(systemName: "paperplane.fill")
                        .font(.system(size: 13))
                        .foregroundStyle(.secondary)
                    Text("No context attached — type a prompt below or paste from clipboard")
                        .font(.system(size: 12.5))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("Use Clipboard") {
                        viewModel.attachClipboardContext()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(Color.primary.opacity(0.03))
    }

    // MARK: - Search & Filter Bar

    private var searchAndFilterBar: some View {
        VStack(spacing: 8) {
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(.secondary)

                TextField("Search active threads or start a new agent…", text: $viewModel.searchQuery)
                    .textFieldStyle(.plain)
                    .font(.system(size: 15))
                    .focused($swiftUIFocus, equals: .search)

                if !viewModel.searchQuery.isEmpty {
                    Button {
                        viewModel.searchQuery = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                }

                if viewModel.isRefreshingDestinations {
                    ProgressView().controlSize(.small)
                }
            }

            HStack(spacing: 6) {
                ForEach(Array(TargetFilter.allCases.enumerated()), id: \.element.id) { index, filter in
                    let active = viewModel.activeFilter == filter
                    Button {
                        viewModel.activeFilter = filter
                    } label: {
                        HStack(spacing: 4) {
                            Text(filter.label)
                                .font(.system(size: 11.5, weight: active ? .semibold : .medium))
                            Text("⌘\(index + 1)")
                                .font(.system(size: 10, design: .monospaced))
                                .foregroundStyle(active ? Color.white.opacity(0.75) : Color.secondary.opacity(0.8))
                        }
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background(
                            Capsule()
                                .fill(active ? Color.accentColor : Color.primary.opacity(0.07))
                        )
                        .foregroundStyle(active ? .white : .primary)
                    }
                    .buttonStyle(.plain)
                }
                Spacer()
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }

    // MARK: - Destination List

    private var destinationList: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 2) {
                    let hasQuery = !viewModel.searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty

                    if viewModel.orderedVisibleDestinations.isEmpty {
                        VStack(spacing: 6) {
                            Text("No matching destinations")
                                .font(.system(size: 13, weight: .medium))
                                .foregroundStyle(.secondary)
                            Text("Check your project folders or enabled targets in Settings (⌘,).")
                                .font(.system(size: 11.5))
                                .foregroundStyle(.tertiary)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 36)
                    } else if hasQuery {
                        ForEach(viewModel.orderedVisibleDestinations) { dest in
                            destinationRow(dest)
                                .id(dest.id)
                        }
                    } else {
                        if !viewModel.newActionDestinations.isEmpty {
                            sectionHeader("Start New")
                            ForEach(viewModel.newActionDestinations) { dest in
                                destinationRow(dest)
                                    .id(dest.id)
                            }
                        }
                        if !viewModel.existingDestinations.isEmpty {
                            sectionHeader("Active Threads & Sessions")
                            ForEach(viewModel.existingDestinations) { dest in
                                destinationRow(dest)
                                    .id(dest.id)
                            }
                        }
                    }
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 6)
            }
            .onChange(of: viewModel.selectedDestinationId) { _, newId in
                if let newId {
                    withAnimation(.easeOut(duration: 0.1)) {
                        proxy.scrollTo(newId, anchor: .center)
                    }
                }
            }
        }
    }

    private func sectionHeader(_ title: String) -> some View {
        Text(title.uppercased())
            .font(.system(size: 10, weight: .bold))
            .tracking(0.6)
            .foregroundStyle(.secondary)
            .padding(.horizontal, 10)
            .padding(.top, 8)
            .padding(.bottom, 3)
    }

    private func destinationRow(_ dest: AgentDestination) -> some View {
        let isSelected = viewModel.selectedDestination?.id == dest.id
        let isHovered = hoveredDestinationId == dest.id && !isSelected

        return HStack(spacing: 10) {
            ZStack {
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(targetColor(dest.target).opacity(isSelected ? 0.28 : 0.14))
                    .frame(width: 28, height: 28)
                Image(systemName: dest.isNewAction ? "plus" : dest.target.symbolName)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(isSelected ? Color.white : targetColor(dest.target))
            }

            VStack(alignment: .leading, spacing: 1.5) {
                HStack(spacing: 6) {
                    Text(dest.title)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(isSelected ? .white : .primary)
                        .lineLimit(1)

                    if dest.isPinned {
                        Image(systemName: "pin.fill")
                            .font(.system(size: 9))
                            .foregroundStyle(isSelected ? .white.opacity(0.8) : .secondary)
                    }
                }

                Text(dest.subtitle)
                    .font(.system(size: 11))
                    .foregroundStyle(isSelected ? .white.opacity(0.78) : .secondary)
                    .lineLimit(1)
            }

            Spacer(minLength: 6)

            HStack(spacing: 6) {
                if let badge = dest.badge {
                    HStack(spacing: 4) {
                        if dest.isActive {
                            Circle()
                                .fill(Color.green)
                                .frame(width: 6, height: 6)
                        }
                        Text(badge)
                            .font(.system(size: 10.5, weight: .medium))
                    }
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2.5)
                    .background(
                        Capsule()
                            .fill(isSelected ? Color.white.opacity(0.2) : Color.primary.opacity(0.08))
                    )
                    .foregroundStyle(isSelected ? .white : .secondary)
                }

                Text(dest.target.shortName)
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(isSelected ? .white.opacity(0.85) : targetColor(dest.target))

                if isSelected {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 12))
                        .foregroundStyle(.white)
                }
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(isSelected ? Color.accentColor : (isHovered ? Color.primary.opacity(0.07) : Color.clear))
        )
        .contentShape(Rectangle())
        .onHover { hovering in
            if hovering {
                hoveredDestinationId = dest.id
            } else if hoveredDestinationId == dest.id {
                hoveredDestinationId = nil
            }
        }
        .onTapGesture {
            viewModel.selectedDestinationId = dest.id
            viewModel.focusedField = .instruction
            viewModel.focusNonce += 1
        }
    }

    // MARK: - Instruction Composer

    private var instructionComposer: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let error = viewModel.inlineError {
                HStack(spacing: 6) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 11))
                        .foregroundStyle(.red)
                    Text(error)
                        .font(.system(size: 11.5))
                        .foregroundStyle(.red)
                        .lineLimit(2)
                }
            }

            VStack(spacing: 0) {
                ZStack(alignment: .topLeading) {
                    if viewModel.instructionText.isEmpty {
                        Text("Optional instructions for the agent… (⇧↩ for a new line)")
                            .font(.system(size: 13.5))
                            .foregroundStyle(.secondary.opacity(0.75))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 10)
                            .allowsHitTesting(false)
                    }

                    TextEditor(text: $viewModel.instructionText)
                        .font(.system(size: 13.5))
                        .scrollContentBackground(.hidden)
                        .focused($swiftUIFocus, equals: .instruction)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 6)
                        .frame(minHeight: 74, maxHeight: 110)
                }

                Divider().opacity(0.25)

                HStack(spacing: 8) {
                    if let selected = viewModel.selectedDestination {
                        HStack(spacing: 5) {
                            Image(systemName: "arrow.right.circle.fill")
                                .font(.system(size: 11))
                                .foregroundStyle(targetColor(selected.target))
                            Text(selected.title)
                                .font(.system(size: 11.5, weight: .medium))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    }

                    Spacer(minLength: 8)

                    Button {
                        viewModel.sendSelected(openAfterSend: true)
                    } label: {
                        Text("Beam & Open")
                            .font(.system(size: 11.5, weight: .medium))
                            .padding(.horizontal, 9)
                            .padding(.vertical, 5)
                            .background(
                                RoundedRectangle(cornerRadius: 7, style: .continuous)
                                    .fill(Color.primary.opacity(0.08))
                            )
                            .foregroundStyle(.primary)
                    }
                    .buttonStyle(.plain)
                    .disabled(viewModel.isSending || viewModel.selectedDestination == nil)

                    Button {
                        viewModel.sendSelected()
                    } label: {
                        HStack(spacing: 5) {
                            if viewModel.isSending {
                                ProgressView().controlSize(.mini)
                            } else {
                                Image(systemName: "paperplane.fill")
                                    .font(.system(size: 11))
                            }
                            Text("Beam")
                                .font(.system(size: 12, weight: .semibold))
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 5)
                        .background(
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .fill(Color.accentColor)
                        )
                        .foregroundStyle(.white)
                    }
                    .buttonStyle(.plain)
                    .disabled(viewModel.isSending || viewModel.selectedDestination == nil)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
            }
            .background(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .fill(Color.primary.opacity(0.045))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .strokeBorder(
                        viewModel.focusedField == .instruction
                            ? Color.accentColor.opacity(0.55)
                            : Color.primary.opacity(0.12),
                        lineWidth: 1
                    )
            )
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(Color.primary.opacity(0.02))
    }

    // MARK: - Footer

    private var footerBar: some View {
        HStack(spacing: 12) {
            keyHint("↑↓", "Select")
            keyHint("⇥", "Note")
            keyHint("↩", "Beam")
            keyHint("⌘↩", "Beam & Open")
            keyHint("⇧↩", "New line")
            Spacer()
            Button {
                viewModel.onRequestOpenSettings?()
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "gearshape")
                    Text("⌘,")
                        .font(.system(size: 10.5, design: .monospaced))
                }
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 7)
        .background(Color.primary.opacity(0.04))
    }

    private func keyHint(_ key: String, _ label: String) -> some View {
        HStack(spacing: 4) {
            Text(key)
                .font(.system(size: 10, weight: .semibold, design: .monospaced))
                .padding(.horizontal, 4.5)
                .padding(.vertical, 1.5)
                .background(
                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                        .fill(Color.primary.opacity(0.09))
                )
            Text(label)
                .font(.system(size: 10.5))
                .foregroundStyle(.secondary)
        }
    }

    private func sourceAccent(_ kind: SourceKind) -> Color {
        switch kind {
        case .slackMessage, .slackChannel: return .purple
        case .gmail: return .red
        case .appleMail: return .blue
        case .webPage: return .teal
        case .selection: return .orange
        case .clipboard, .app: return .gray
        }
    }

    private func targetColor(_ kind: TargetKind) -> Color {
        switch kind {
        case .t3Code: return .indigo
        case .claudeCode: return .orange
        case .claudeDesktop: return .brown
        }
    }
}
