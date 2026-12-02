import AppKit
import Combine
import LGUtilityCore
import ServiceManagement

@MainActor
final class DisplayController: ObservableObject {
    @Published private(set) var connected = false
    @Published private(set) var brightness: Double = 50
    @Published private(set) var volume: Double = 50
    @Published private(set) var contrast: Double = 70
    /// True when the monitor ignored the last brightness command, which is what it
    /// does while its own Auto Brightness setting is on.
    @Published private(set) var brightnessLocked = false
    @Published private(set) var reference: ReferenceDisplay.Reading?
    @Published private(set) var curve: BrightnessCurve
    @Published private(set) var keysNeedPermission = false
    @Published private(set) var launchAtLogin = SMAppService.mainApp.status == .enabled

    @Published var syncEnabled: Bool {
        didSet {
            defaults.set(syncEnabled, forKey: Keys.sync)
            lastSyncTarget = nil
        }
    }

    @Published var keysEnabled: Bool {
        didSet {
            defaults.set(keysEnabled, forKey: Keys.keys)
            updateKeyTap(prompt: keysEnabled)
        }
    }

    private enum Keys {
        static let sync = "syncEnabled"
        static let keys = "keysEnabled"
        static let curve = "brightnessCurve"
    }

    private let link = LGMonitorLink()
    private let keyTap = BrightnessKeyTap()
    private let defaults = UserDefaults.standard

    private var pendingWrites: [UInt8: Int] = [:]
    private var writerRunning = false
    private var lastWrittenBrightness: Int?
    private var verifyTask: Task<Void, Never>?
    private var rampTask: Task<Void, Never>?
    private var lastSyncTarget: Int?
    private var syncTimer: Timer?
    private var isDraggingBrightness = false

    init() {
        defaults.register(defaults: [Keys.sync: true])
        syncEnabled = defaults.bool(forKey: Keys.sync)
        keysEnabled = defaults.bool(forKey: Keys.keys)
        curve = defaults.data(forKey: Keys.curve).flatMap { try? JSONDecoder().decode(BrightnessCurve.self, from: $0) } ?? BrightnessCurve()

        link.onConnectionChange = { [weak self] isConnected in
            Task { @MainActor in self?.connectionChanged(isConnected) }
        }
        link.start()

        keyTap.onKey = { [weak self] up in
            MainActor.assumeIsolated { self?.handleBrightnessKey(up: up) ?? false }
        }
        updateKeyTap(prompt: false)

        syncTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.syncTick() }
        }
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.screensDidWakeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(3))
                self?.lastSyncTarget = nil
                await self?.refresh()
            }
        }
    }

    // MARK: Brightness

    /// Slider movement. Writes are coalesced, so dragging only sends the latest value.
    func userSetBrightness(_ value: Double, dragging: Bool) {
        isDraggingBrightness = dragging
        rampTask?.cancel()
        applyBrightness(value)
        if !dragging { learnCurrentBrightness() }
    }

    func brightnessDragEnded() {
        isDraggingBrightness = false
        learnCurrentBrightness()
    }

    func nudgeBrightness(by delta: Double) {
        rampTask?.cancel()
        applyBrightness(brightness + delta)
        learnCurrentBrightness()
    }

    /// Re-sends the current brightness to find out whether the monitor accepts it now.
    func retryBrightness() {
        applyBrightness(brightness)
    }

    func resetCurve() {
        curve.reset()
        saveCurve()
        lastSyncTarget = nil
    }

    private func applyBrightness(_ value: Double) {
        brightness = min(max(value.rounded(), 0), 100)
        enqueueWrite(VCP.brightness, Int(brightness))
    }

    /// While following a reference display, a manual adjustment teaches the curve
    /// what the LG should be at the reference's current brightness.
    private func learnCurrentBrightness() {
        guard syncEnabled, let reference else { return }
        curve.learn(reference: reference.brightness, target: brightness)
        saveCurve()
        lastSyncTarget = Int(brightness)
    }

    private func saveCurve() {
        defaults.set(try? JSONEncoder().encode(curve), forKey: Keys.curve)
    }

    // MARK: Other settings

    func userSetVolume(_ value: Double) {
        volume = min(max(value.rounded(), 0), 100)
        enqueueWrite(VCP.volume, Int(volume))
    }

    func userSetContrast(_ value: Double) {
        contrast = min(max(value.rounded(), 0), 100)
        enqueueWrite(VCP.contrast, Int(contrast))
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        do {
            if enabled { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            NSLog("LG Utility: launch at login failed: \(error.localizedDescription)")
        }
        launchAtLogin = SMAppService.mainApp.status == .enabled
    }

    // MARK: Permission

    /// What System Settings calls the permission that lets an app post input events.
    /// macOS 27.3 renamed it and reserved "Accessibility" for assistive apps.
    static var controlPermissionName: String {
        let version = ProcessInfo.processInfo.operatingSystemVersion
        let renamed = version.majorVersion > 27 || (version.majorVersion == 27 && version.minorVersion >= 3)
        return renamed ? "System & App Protection Override" : "Accessibility"
    }

    func openAccessibilitySettings() {
        let panes = [
            "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?Privacy_Accessibility",
            "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility",
        ]
        for pane in panes {
            if let url = URL(string: pane), NSWorkspace.shared.open(url) { return }
        }
    }

    // MARK: Sync with a reference display

    var syncTarget: Int? {
        reference.map { Int(curve.target(for: $0.brightness).rounded()) }
    }

    private func syncTick() {
        let reading = ReferenceDisplay.read()
        if reading != reference { reference = reading }
        guard syncEnabled, connected, !isDraggingBrightness, let target = syncTarget else { return }
        guard target != lastSyncTarget else { return }
        lastSyncTarget = target
        ramp(to: target)
    }

    /// Moves brightness to `target` in a few eased steps rather than one jump.
    private func ramp(to target: Int) {
        rampTask?.cancel()
        rampTask = Task {
            while !Task.isCancelled {
                let current = Int(brightness)
                let difference = target - current
                if difference == 0 { break }
                applyBrightness(Double(current + difference.signum() * max(1, abs(difference) / 3)))
                try? await Task.sleep(for: .milliseconds(120))
            }
        }
    }

    // MARK: Keyboard

    private func handleBrightnessKey(up: Bool) -> Bool {
        // With a reference display, macOS handles the keys there and the LG follows.
        guard connected, !(syncEnabled && reference != nil) else { return false }
        nudgeBrightness(by: up ? 5 : -5)
        BrightnessHUD.shared.show(value: brightness)
        return true
    }

    private func updateKeyTap(prompt: Bool) {
        guard keysEnabled else {
            keyTap.stop()
            keysNeedPermission = false
            return
        }
        let allowed = BrightnessKeyTap.hasPermission(prompt: prompt)
        keysNeedPermission = !(allowed && keyTap.start())
    }

    /// Called when the menu opens, in case permission was granted in the meantime.
    func recheckKeyPermission() {
        if keysEnabled, !keyTap.isRunning { updateKeyTap(prompt: false) }
    }

    // MARK: Monitor I/O

    private func connectionChanged(_ isConnected: Bool) {
        connected = isConnected
        lastSyncTarget = nil
        if isConnected {
            Task { await refresh() }
        } else {
            pendingWrites.removeAll()
            brightnessLocked = false
        }
    }

    private func refresh() async {
        guard connected else { return }
        if let value = await link.get(VCP.volume) { volume = Double(value.current) }
        if let value = await link.get(VCP.contrast) { contrast = Double(value.current) }
        if let value = await link.get(VCP.brightness), pendingWrites[VCP.brightness] == nil, !isDraggingBrightness {
            brightness = Double(value.current)
        }
    }

    private func enqueueWrite(_ code: UInt8, _ value: Int) {
        guard connected else { return }
        pendingWrites[code] = value
        guard !writerRunning else { return }
        writerRunning = true
        Task {
            while let (code, value) = pendingWrites.first {
                pendingWrites[code] = nil
                await link.set(code, value)
                if code == VCP.brightness {
                    lastWrittenBrightness = value
                    scheduleBrightnessCheck()
                }
            }
            writerRunning = false
        }
    }

    /// Reads brightness back once writes settle. A value that did not stick means the
    /// monitor is ignoring brightness commands.
    private func scheduleBrightnessCheck() {
        verifyTask?.cancel()
        verifyTask = Task {
            try? await Task.sleep(for: .milliseconds(700))
            guard !Task.isCancelled, pendingWrites[VCP.brightness] == nil, let expected = lastWrittenBrightness else { return }
            guard let actual = await link.get(VCP.brightness), !Task.isCancelled else { return }
            guard pendingWrites[VCP.brightness] == nil, lastWrittenBrightness == expected else { return }
            brightnessLocked = actual.current != expected
        }
    }
}
