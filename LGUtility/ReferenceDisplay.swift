import AppKit
import CoreGraphics

/// Finds a connected display whose brightness macOS manages itself (an Apple Studio
/// Display, or a MacBook's built-in panel) and reads its current brightness.
///
/// macOS already drives that display from its ambient light sensor and the keyboard
/// brightness keys, so following it gives the LG both for free.
enum ReferenceDisplay {
    struct Reading: Equatable {
        let displayID: CGDirectDisplayID
        let name: String
        /// 0...1
        let brightness: Double
    }

    private typealias CanChangeFn = @convention(c) (CGDirectDisplayID) -> Bool
    private typealias GetFn = @convention(c) (CGDirectDisplayID, UnsafeMutablePointer<Float>) -> Int32

    private static let handle = dlopen("/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices", RTLD_NOW)
    private static let canChange: CanChangeFn? = dlsym(handle, "DisplayServicesCanChangeBrightness").map { unsafeBitCast($0, to: CanChangeFn.self) }
    private static let getBrightness: GetFn? = dlsym(handle, "DisplayServicesGetBrightness").map { unsafeBitCast($0, to: GetFn.self) }

    private static let lgDisplayVendor: UInt32 = 0x1E6D

    static func read() -> Reading? {
        guard let canChange, let getBrightness else { return nil }
        var ids = [CGDirectDisplayID](repeating: 0, count: 16)
        var count: UInt32 = 0
        guard CGGetOnlineDisplayList(UInt32(ids.count), &ids, &count) == .success else { return nil }
        for id in ids.prefix(Int(count)) where CGDisplayVendorNumber(id) != lgDisplayVendor && canChange(id) {
            var value: Float = 0
            guard getBrightness(id, &value) == 0 else { continue }
            return Reading(displayID: id, name: name(of: id), brightness: Double(min(max(value, 0), 1)))
        }
        return nil
    }

    private static func name(of id: CGDirectDisplayID) -> String {
        let key = NSDeviceDescriptionKey("NSScreenNumber")
        let screen = NSScreen.screens.first { ($0.deviceDescription[key] as? NSNumber)?.uint32Value == id }
        return screen?.localizedName ?? "Reference display"
    }
}
