import Foundation
import IOKit
import IOKit.hid
import LGUtilityCore

/// Talks to the monitor through its "LG Monitor Controls" USB HID device.
///
/// HID callbacks arrive on `callbackQueue`; commands run one at a time on
/// `commandQueue` and block there until the matching reply report shows up.
/// Create one and keep it for the life of the process.
final class LGMonitorLink: @unchecked Sendable {
    private let manager = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
    private let callbackQueue = DispatchQueue(label: "lgutility.hid.callbacks")
    private let commandQueue = DispatchQueue(label: "lgutility.hid.commands", qos: .userInitiated)

    private let state = NSCondition()
    private var device: IOHIDDevice?
    private var inbox: [[UInt8]] = []
    private var started = false

    /// Called on an arbitrary queue whenever the monitor's control device appears or disappears.
    var onConnectionChange: (@Sendable (Bool) -> Void)?

    var isConnected: Bool {
        state.lock()
        defer { state.unlock() }
        return device != nil
    }

    func start() {
        guard !started else { return }
        started = true
        let matching: [String: Any] = [
            kIOHIDVendorIDKey: LGHIDFrame.vendorID,
            kIOHIDProductIDKey: LGHIDFrame.productID,
            kIOHIDPrimaryUsagePageKey: 0xFF00,
        ]
        IOHIDManagerSetDeviceMatching(manager, matching as CFDictionary)
        let context = Unmanaged.passUnretained(self).toOpaque()
        IOHIDManagerRegisterDeviceMatchingCallback(manager, { context, _, _, device in
            Unmanaged<LGMonitorLink>.fromOpaque(context!).takeUnretainedValue().setDevice(device)
        }, context)
        IOHIDManagerRegisterDeviceRemovalCallback(manager, { context, _, _, device in
            Unmanaged<LGMonitorLink>.fromOpaque(context!).takeUnretainedValue().removeDevice(device)
        }, context)
        IOHIDManagerRegisterInputReportCallback(manager, { context, _, _, _, _, report, length in
            let bytes = Array(UnsafeBufferPointer(start: report, count: length))
            Unmanaged<LGMonitorLink>.fromOpaque(context!).takeUnretainedValue().receive(bytes)
        }, context)
        IOHIDManagerSetDispatchQueue(manager, callbackQueue)
        IOHIDManagerOpen(manager, IOOptionBits(kIOHIDOptionsTypeNone))
        IOHIDManagerActivate(manager)
    }

    // MARK: Commands

    func get(_ code: UInt8) async -> (current: Int, maximum: Int)? {
        await withCheckedContinuation { continuation in
            commandQueue.async { continuation.resume(returning: self.getNow(code)) }
        }
    }

    @discardableResult
    func set(_ code: UInt8, _ value: Int) async -> Bool {
        await withCheckedContinuation { continuation in
            commandQueue.async { continuation.resume(returning: self.setNow(code, value)) }
        }
    }

    /// Blocking variant for command-line use. Must not be called from `commandQueue`.
    func getBlocking(_ code: UInt8) -> (current: Int, maximum: Int)? {
        commandQueue.sync { getNow(code) }
    }

    private func getNow(_ code: UInt8) -> (current: Int, maximum: Int)? {
        for _ in 0..<4 {
            let reply = transact(LGHIDFrame.getVCPPayload(code), timeout: 0.4) {
                LGHIDFrame.parseVCPReply($0, code: code) != nil
            }
            switch reply.flatMap({ LGHIDFrame.parseVCPReply($0, code: code) }) {
            case .value(let current, let maximum): return (current, maximum)
            case .unsupported: return nil
            case nil: usleep(40_000)
            }
        }
        return nil
    }

    private func setNow(_ code: UInt8, _ value: Int) -> Bool {
        // The monitor acknowledges a write with a report that carries no value.
        transact(LGHIDFrame.setVCPPayload(code, value: value), timeout: 0.25) { _ in true } != nil
    }

    private func transact(_ payload: [UInt8], timeout: TimeInterval, accept: ([UInt8]) -> Bool) -> [UInt8]? {
        state.lock()
        let device = self.device
        inbox.removeAll()
        state.unlock()
        guard let device else { return nil }

        guard send(device, LGHIDFrame.writeReport(payload: payload)) else { return nil }
        usleep(50_000)
        guard send(device, LGHIDFrame.readReport(payload: payload)) else { return nil }

        let deadline = Date().addingTimeInterval(timeout)
        state.lock()
        defer { state.unlock() }
        while true {
            if let reply = inbox.first(where: accept) { return reply }
            if !state.wait(until: deadline) { return nil }
        }
    }

    private func send(_ device: IOHIDDevice, _ report: [UInt8]) -> Bool {
        IOHIDDeviceSetReport(device, kIOHIDReportTypeOutput, 0, report, report.count) == kIOReturnSuccess
    }

    // MARK: HID callbacks

    private func setDevice(_ device: IOHIDDevice) {
        state.lock()
        self.device = device
        state.unlock()
        onConnectionChange?(true)
    }

    private func removeDevice(_ device: IOHIDDevice) {
        state.lock()
        let wasCurrent = self.device === device
        if wasCurrent { self.device = nil }
        state.unlock()
        if wasCurrent { onConnectionChange?(false) }
    }

    private func receive(_ report: [UInt8]) {
        state.lock()
        inbox.append(report)
        state.broadcast()
        state.unlock()
    }
}
