import Foundation
import Testing
@testable import LGUtilityCore

@Suite struct LGHIDFrameTests {
    @Test func getVolumeReportsMatchCapturedTraffic() {
        let payload = LGHIDFrame.getVCPPayload(VCP.volume)
        let write = LGHIDFrame.writeReport(payload: payload)
        let read = LGHIDFrame.readReport(payload: payload)
        #expect(write.count == 64)
        #expect(read.count == 64)
        #expect(Array(write.prefix(13)) == [0x08, 0x01, 0x55, 0x03, 0x05, 0x00, 0x03, 0x37, 0x51, 0x82, 0x01, 0x62, 0xDE])
        #expect(Array(read.prefix(13)) == [0x08, 0x02, 0x55, 0x04, 0x0B, 0x00, 0x0B, 0x37, 0x51, 0x82, 0x01, 0x62, 0xDE])
        #expect(write.dropFirst(13).allSatisfy { $0 == 0 })
    }

    @Test func setPayloadIsBigEndianAndClamped() {
        #expect(LGHIDFrame.setVCPPayload(VCP.brightness, value: 300) == [0x03, 0x10, 0x01, 0x2C])
        #expect(LGHIDFrame.setVCPPayload(VCP.brightness, value: -5) == [0x03, 0x10, 0x00, 0x00])
    }

    // Reply captured from a real 32U990A: volume 99 of 100.
    let volumeReply: [UInt8] = [0x0F, 0x02, 0x55, 0x00, 0x6E, 0x88, 0x02, 0x00, 0x62, 0x00, 0x00, 0x64, 0x00, 0x63, 0xD1] + [UInt8](repeating: 0, count: 49)

    @Test func parsesCapturedReply() {
        #expect(LGHIDFrame.parseVCPReply(volumeReply, code: VCP.volume) == .value(current: 99, maximum: 100))
    }

    @Test func rejectsReplyForAnotherCodeOrBadChecksum() {
        #expect(LGHIDFrame.parseVCPReply(volumeReply, code: VCP.brightness) == nil)
        var corrupt = volumeReply
        corrupt[13] = 0x10
        #expect(LGHIDFrame.parseVCPReply(corrupt, code: VCP.volume) == nil)
        // The acknowledgement the monitor sends after a write is not a value reply.
        let ack: [UInt8] = [0x0F, 0x02, 0x55, 0x00] + [UInt8](repeating: 0, count: 9) + [0x21, 0xFE] + [UInt8](repeating: 0, count: 49)
        #expect(LGHIDFrame.parseVCPReply(ack, code: VCP.volume) == nil)
    }

    @Test func reportsUnsupportedCode() {
        var reply = volumeReply
        reply[7] = 0x01
        reply[14] = reply[4...13].reduce(0x50, ^)
        #expect(LGHIDFrame.parseVCPReply(reply, code: VCP.volume) == .unsupported)
    }
}

@Suite struct BrightnessCurveTests {
    @Test func defaultsToStraightLine() {
        let curve = BrightnessCurve()
        #expect(curve.target(for: 0) == 0)
        #expect(curve.target(for: 0.5) == 50)
        #expect(curve.target(for: 1) == 100)
        #expect(curve.target(for: 7) == 100)
        #expect(curve.target(for: -1) == 0)
    }

    @Test func bendsThroughLearnedPoint() {
        var curve = BrightnessCurve()
        curve.learn(reference: 0.5, target: 30)
        #expect(curve.target(for: 0.5) == 30)
        #expect(curve.target(for: 0.25) == 15)
        #expect(curve.target(for: 0.75) == 65)
        #expect(curve.target(for: 1) == 100)
    }

    @Test func nearbyPointReplacesOlderOne() {
        var curve = BrightnessCurve()
        curve.learn(reference: 0.5, target: 30)
        curve.learn(reference: 0.53, target: 40)
        #expect(curve.points == [.init(reference: 0.53, target: 40)])
    }

    @Test func staysNonDecreasing() {
        var curve = BrightnessCurve()
        curve.learn(reference: 0.3, target: 60)
        curve.learn(reference: 0.7, target: 80)
        curve.learn(reference: 0.5, target: 20)
        #expect(curve.points == [.init(reference: 0.5, target: 20), .init(reference: 0.7, target: 80)])
        var previous = -1.0
        for step in 0...100 {
            let value = curve.target(for: Double(step) / 100)
            #expect(value >= previous)
            previous = value
        }
    }

    @Test func pointsAtTheEndsReplaceDefaults() {
        var curve = BrightnessCurve()
        curve.learn(reference: 0, target: 12)
        curve.learn(reference: 1, target: 80)
        #expect(curve.target(for: 0) == 12)
        #expect(curve.target(for: 1) == 80)
        #expect(curve.target(for: 0.5) == 46)
    }

    @Test func resetAndCodableRoundTrip() throws {
        var curve = BrightnessCurve()
        curve.learn(reference: 0.4, target: 35)
        let data = try JSONEncoder().encode(curve)
        #expect(try JSONDecoder().decode(BrightnessCurve.self, from: data) == curve)
        curve.reset()
        #expect(curve == BrightnessCurve())
    }
}
