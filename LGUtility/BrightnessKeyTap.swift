import AppKit
import ApplicationServices

/// Intercepts the keyboard's brightness keys (and F14/F15, which macOS also treats
/// as brightness) so they can drive the LG. Needs Accessibility permission.
final class BrightnessKeyTap {
    /// Called on the main thread for each press. Return true to swallow the key.
    var onKey: ((_ up: Bool) -> Bool)?

    private var tap: CFMachPort?
    private var source: CFRunLoopSource?
    /// Media keys whose press was swallowed and whose release has not arrived yet.
    private var swallowedMediaKeys: Set<Int> = []

    var isRunning: Bool { tap != nil }

    static func hasPermission(prompt: Bool) -> Bool {
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: prompt] as CFDictionary
        return AXIsProcessTrustedWithOptions(options)
    }

    func start() -> Bool {
        guard tap == nil else { return true }
        let systemDefined: CGEventMask = 1 << 14
        let keyDown: CGEventMask = 1 << CGEventType.keyDown.rawValue
        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: systemDefined | keyDown,
            callback: { _, type, event, context in
                let me = Unmanaged<BrightnessKeyTap>.fromOpaque(context!).takeUnretainedValue()
                return me.handle(type: type, event: event) ? nil : Unmanaged.passUnretained(event)
            },
            userInfo: Unmanaged.passUnretained(self).toOpaque()
        ) else { return false }
        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        self.tap = tap
        self.source = source
        return true
    }

    func stop() {
        if let tap { CGEvent.tapEnable(tap: tap, enable: false) }
        if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
        tap = nil
        source = nil
    }

    /// Returns true when the event was consumed.
    private func handle(type: CGEventType, event: CGEvent) -> Bool {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            return false
        }
        if type == .keyDown {
            let modifiers: CGEventFlags = [.maskCommand, .maskControl, .maskAlternate, .maskShift]
            guard event.flags.isDisjoint(with: modifiers) else { return false }
            switch event.getIntegerValueField(.keyboardEventKeycode) {
            case 107: return onKey?(false) ?? false // F14
            case 113: return onKey?(true) ?? false // F15
            default: return false
            }
        }
        // Media keys arrive as "system defined" events, subtype 8.
        guard type.rawValue == 14, let nsEvent = NSEvent(cgEvent: event), nsEvent.subtype.rawValue == 8 else { return false }
        let keyCode = (nsEvent.data1 & 0xFFFF_0000) >> 16
        let isDown = (nsEvent.data1 & 0xFF00) >> 8 == 0x0A
        let brightnessUp = 2, brightnessDown = 3
        guard keyCode == brightnessUp || keyCode == brightnessDown else { return false }
        // A release goes the same way as its press: swallowed only if the press was.
        guard isDown else { return swallowedMediaKeys.remove(keyCode) != nil }
        let swallowed = onKey?(keyCode == brightnessUp) ?? false
        if swallowed { swallowedMediaKeys.insert(keyCode) }
        return swallowed
    }
}
