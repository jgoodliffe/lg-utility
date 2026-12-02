import AppKit
import SwiftUI

/// Small on-screen bar shown when brightness is changed from the keyboard.
@MainActor
final class BrightnessHUD {
    static let shared = BrightnessHUD()

    private final class Model: ObservableObject {
        @Published var value: Double = 0
    }

    private struct HUDView: View {
        @ObservedObject var model: Model

        var body: some View {
            HStack(spacing: 12) {
                Image(systemName: "sun.max.fill")
                    .font(.system(size: 18, weight: .medium))
                ProgressView(value: model.value, total: 100)
                    .tint(.white)
                Text("\(Int(model.value.rounded()))")
                    .font(.system(size: 14, weight: .medium).monospacedDigit())
                    .frame(width: 30, alignment: .trailing)
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 18)
            .frame(width: 260, height: 52)
            .background(.ultraThinMaterial.opacity(0.95), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .environment(\.colorScheme, .dark)
        }
    }

    private let model = Model()
    private var panel: NSPanel?
    private var hideTask: Task<Void, Never>?

    func show(value: Double) {
        model.value = value
        let panel = self.panel ?? makePanel()
        self.panel = panel
        let screen = NSScreen.screens.first { $0.localizedName.localizedCaseInsensitiveContains("LG") } ?? NSScreen.main
        if let frame = screen?.visibleFrame {
            panel.setFrameOrigin(NSPoint(x: frame.midX - panel.frame.width / 2, y: frame.minY + 120))
        }
        panel.alphaValue = 1
        panel.orderFrontRegardless()
        hideTask?.cancel()
        hideTask = Task { [weak panel] in
            try? await Task.sleep(for: .milliseconds(1300))
            guard !Task.isCancelled else { return }
            panel?.orderOut(nil)
        }
    }

    private func makePanel() -> NSPanel {
        let panel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 260, height: 52),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.level = .statusBar
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        panel.collectionBehavior = [.canJoinAllSpaces, .transient, .ignoresCycle]
        panel.contentView = NSHostingView(rootView: HUDView(model: model))
        return panel
    }
}
