import SwiftUI

struct MenuView: View {
    @EnvironmentObject private var controller: DisplayController

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            header
            if controller.connected {
                controls
                Divider()
                syncSection
                Divider()
                options
            } else {
                Text("The monitor's control channel isn't visible. Check that the Thunderbolt/USB-C cable is connected directly to this Mac.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Divider()
            HStack {
                Toggle("Launch at login", isOn: Binding(
                    get: { controller.launchAtLogin },
                    set: { controller.setLaunchAtLogin($0) }
                ))
                .toggleStyle(.checkbox)
                Spacer()
                Button("Quit") { NSApplication.shared.terminate(nil) }
                    .keyboardShortcut("q")
            }
        }
        .padding(16)
        .frame(width: 320)
        .onAppear { controller.recheckKeyPermission() }
    }

    private var header: some View {
        HStack(spacing: 8) {
            Text("LG UltraFine 6K")
                .font(.headline)
            Spacer()
            Circle()
                .fill(controller.connected ? Color.green : Color.secondary)
                .frame(width: 8, height: 8)
            Text(controller.connected ? "Connected" : "Not connected")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private var controls: some View {
        VStack(alignment: .leading, spacing: 10) {
            SettingSlider(
                title: "Brightness",
                lowIcon: "sun.min",
                highIcon: "sun.max",
                value: controller.brightness,
                onChange: { controller.userSetBrightness($0, dragging: true) },
                onEnd: { controller.brightnessDragEnded() }
            )
            if controller.brightnessLocked {
                lockedNotice
            }
            SettingSlider(
                title: "Volume",
                lowIcon: "speaker",
                highIcon: "speaker.wave.3",
                value: controller.volume,
                onChange: { controller.userSetVolume($0) }
            )
            SettingSlider(
                title: "Contrast",
                lowIcon: "circle.lefthalf.filled",
                highIcon: "circle.righthalf.filled",
                value: controller.contrast,
                onChange: { controller.userSetContrast($0) }
            )
        }
    }

    private var lockedNotice: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label("The monitor ignored that brightness change", systemImage: "lock.fill")
                .font(.callout.weight(.medium))
            Text("Its own Auto Brightness setting takes over while it's on. Turn it off in the monitor's menu (joystick under the screen), then try again.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Button("Try again") { controller.retryBrightness() }
                .controlSize(.small)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.orange.opacity(0.15), in: RoundedRectangle(cornerRadius: 8))
    }

    private var syncSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            Toggle("Auto brightness", isOn: $controller.syncEnabled)
                .toggleStyle(.switch)
                .frame(maxWidth: .infinity, alignment: .leading)
            Group {
                if let reference = controller.reference {
                    if controller.syncEnabled, let target = controller.syncTarget {
                        Text("Following \(reference.name) (\(Int((reference.brightness * 100).rounded()))%) → LG \(target)%. Adjust the LG slider to teach it how bright you like it.")
                    } else {
                        Text("\(reference.name) is available to follow.")
                    }
                } else {
                    Text("Follows a display macOS dims by itself, such as a Studio Display. None is connected to this Mac right now, so brightness stays manual.")
                }
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
            if !controller.curve.points.isEmpty {
                Button("Forget learned adjustments (\(controller.curve.points.count))") { controller.resetCurve() }
                    .controlSize(.small)
            }
        }
    }

    private var options: some View {
        VStack(alignment: .leading, spacing: 6) {
            Toggle("Keyboard brightness keys control the LG", isOn: $controller.keysEnabled)
                .toggleStyle(.checkbox)
            if controller.keysNeedPermission {
                Text("Needs permission: System Settings → Privacy & Security → \(DisplayController.controlPermissionName) → LG Utility.")
                    .font(.caption)
                    .foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
                Button("Open settings") { controller.openAccessibilitySettings() }
                    .controlSize(.small)
            }
        }
    }
}

private struct SettingSlider: View {
    let title: String
    let lowIcon: String
    let highIcon: String
    let value: Double
    let onChange: (Double) -> Void
    var onEnd: () -> Void = {}

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(title)
                    .font(.subheadline)
                Spacer()
                Text("\(Int(value.rounded()))")
                    .font(.subheadline.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            Slider(
                value: Binding(get: { value }, set: { onChange($0) }),
                in: 0...100,
                label: { EmptyView() },
                minimumValueLabel: { Image(systemName: lowIcon).frame(width: 18) },
                maximumValueLabel: { Image(systemName: highIcon).frame(width: 18) },
                onEditingChanged: { editing in if !editing { onEnd() } }
            )
            .accessibilityLabel(title)
        }
    }
}
