import AppKit
import SwiftUI

@MainActor
final class ToastController {
    private var panel: NSPanel?
    private var dismissTask: Task<Void, Never>?

    func show(message: String, isError: Bool = false, action: (() -> Void)? = nil) {
        dismissTask?.cancel()
        panel?.orderOut(nil)

        let view = ToastBannerView(
            message: message,
            isError: isError,
            hasAction: action != nil,
            onOpen: {
                action?()
                self.hide()
            },
            onClose: {
                self.hide()
            }
        )

        let hosting = NSHostingView(rootView: view)
        let fitting = hosting.fittingSize
        let width = max(280, min(460, fitting.width + 20))
        let height = max(44, fitting.height + 8)

        let toastPanel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: width, height: height),
            styleMask: [.nonactivatingPanel, .borderless],
            backing: .buffered,
            defer: false
        )
        toastPanel.level = .statusBar
        toastPanel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        toastPanel.isOpaque = false
        toastPanel.backgroundColor = .clear
        toastPanel.hasShadow = true
        toastPanel.contentView = hosting

        let mouseLocation = NSEvent.mouseLocation
        let screen = NSScreen.screens.first(where: { NSMouseInRect(mouseLocation, $0.frame, false) })
            ?? NSScreen.main
            ?? NSScreen.screens.first
        if let frame = screen?.visibleFrame {
            let x = frame.maxX - width - 18
            let y = frame.maxY - height - 18
            toastPanel.setFrameOrigin(NSPoint(x: round(x), y: round(y)))
        }

        toastPanel.alphaValue = 0
        toastPanel.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.16
            toastPanel.animator().alphaValue = 1
        }

        self.panel = toastPanel

        dismissTask = Task { @MainActor in
            try? await Task.sleep(for: .seconds(isError ? 5.0 : 3.2))
            if !Task.isCancelled {
                self.hide()
            }
        }
    }

    func hide() {
        dismissTask?.cancel()
        guard let panel else { return }
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.18
            panel.animator().alphaValue = 0
        } completionHandler: {
            Task { @MainActor in
                panel.orderOut(nil)
            }
        }
    }
}

private struct ToastBannerView: View {
    let message: String
    let isError: Bool
    let hasAction: Bool
    let onOpen: () -> Void
    let onClose: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: isError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(isError ? Color.red : Color.green)

            Text(message)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(.primary)
                .lineLimit(2)

            Spacer(minLength: 4)

            if hasAction && !isError {
                Button("Open", action: onOpen)
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(.ultraThickMaterial)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.14), lineWidth: 1)
        )
        .onTapGesture {
            if hasAction && !isError {
                onOpen()
            } else {
                onClose()
            }
        }
    }
}
