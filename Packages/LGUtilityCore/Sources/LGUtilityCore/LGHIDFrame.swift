import Foundation

/// Monitor settings addressed by their DDC/CI VCP code.
public enum VCP {
    public static let brightness: UInt8 = 0x10
    public static let contrast: UInt8 = 0x12
    public static let volume: UInt8 = 0x62
}

public enum VCPReply: Equatable, Sendable {
    case value(current: Int, maximum: Int)
    case unsupported
}

/// Framing for the "LG Monitor Controls" USB HID device (043E:9A39), which tunnels
/// DDC/CI messages to the monitor inside 64-byte vendor reports.
///
/// Every command is two output reports: one that writes the DDC message to the
/// monitor's I2C address (0x37), and one that asks the bridge to read the reply back.
/// The reply arrives as an input report: 4 header bytes, then the raw DDC reply.
public enum LGHIDFrame {
    public static let reportSize = 64
    public static let vendorID = 0x043E
    public static let productID = 0x9A39

    public static func getVCPPayload(_ code: UInt8) -> [UInt8] {
        [0x01, code]
    }

    public static func setVCPPayload(_ code: UInt8, value: Int) -> [UInt8] {
        let v = UInt16(clamping: value)
        return [0x03, code, UInt8(v >> 8), UInt8(v & 0xFF)]
    }

    /// DDC/CI message as sent on the wire after the destination address:
    /// source address, length, payload, XOR checksum (seeded with the destination 0x6E).
    static func ddcMessage(_ payload: [UInt8]) -> [UInt8] {
        var message: [UInt8] = [0x51, 0x80 | UInt8(payload.count)] + payload
        message.append(message.reduce(0x6E, ^))
        return message
    }

    /// First report of a command: write the DDC message to the monitor.
    public static func writeReport(payload: [UInt8]) -> [UInt8] {
        let message = ddcMessage(payload)
        return pad([0x08, 0x01, 0x55, 0x03, UInt8(message.count), 0x00, 0x03, 0x37] + message)
    }

    /// Second report of a command: read `replyLength` bytes back from the monitor.
    public static func readReport(payload: [UInt8], replyLength: UInt8 = 11) -> [UInt8] {
        pad([0x08, 0x02, 0x55, 0x04, replyLength, 0x00, 0x0B, 0x37] + ddcMessage(payload))
    }

    /// Parses an input report as the reply to "get VCP `code`".
    /// Returns nil when the report is not a valid reply for that code.
    public static func parseVCPReply(_ report: [UInt8], code: UInt8) -> VCPReply? {
        guard report.count >= 15,
              report[4] == 0x6E, report[5] == 0x88, report[6] == 0x02, report[8] == code,
              report[4...13].reduce(0x50, ^) == report[14]
        else { return nil }
        if report[7] != 0 { return .unsupported }
        return .value(
            current: Int(report[12]) << 8 | Int(report[13]),
            maximum: Int(report[10]) << 8 | Int(report[11])
        )
    }

    private static func pad(_ bytes: [UInt8]) -> [UInt8] {
        bytes + [UInt8](repeating: 0, count: max(0, reportSize - bytes.count))
    }
}
