//
//  FrameMetricsTests.swift
//  TrackOSC Colours tests
//
//  The readings added for the Router's VTube Studio output: how the body
//  leans, the slope of the shoulders and how open a hand is. Hosted here
//  because ReceiverCore compiles into every receiver app.
//

import Foundation
import PoseioscShared
import Testing
@testable import TrackOSCColours

@Suite("Frame metrics")
struct FrameMetricsTests {
    /// A body with its shoulders and hips where given (pixels, y down); everything else out of sight.
    private func body(leftShoulder: (Float, Float), rightShoulder: (Float, Float), leftHip: (Float, Float), rightHip: (Float, Float), hipsVisible: Bool = true) -> PoseDetection {
        var joints = [WirePoint](repeating: WirePoint(x: 0, y: 0, confidence: 0), count: 17)
        joints[5] = WirePoint(x: leftShoulder.0, y: leftShoulder.1, confidence: 1)
        joints[6] = WirePoint(x: rightShoulder.0, y: rightShoulder.1, confidence: 1)
        joints[11] = WirePoint(x: leftHip.0, y: leftHip.1, confidence: hipsVisible ? 1 : 0)
        joints[12] = WirePoint(x: rightHip.0, y: rightHip.1, confidence: hipsVisible ? 1 : 0)
        return PoseDetection(confidence: 1, joints: joints)
    }

    @Test func bodyLean() throws {
        let upright = body(leftShoulder: (600, 300), rightShoulder: (400, 300), leftHip: (560, 600), rightHip: (440, 600))
        #expect(abs(try #require(FrameMetrics.bodyLean(of: upright))) < 1e-6)
        // Shoulders 300 px above the hips and 300 px to the right of them: 45 degrees to the right.
        let right = body(leftShoulder: (900, 300), rightShoulder: (700, 300), leftHip: (560, 600), rightHip: (440, 600))
        #expect(abs(try #require(FrameMetrics.bodyLean(of: right)) - 45) < 1e-4)
        let left = body(leftShoulder: (300, 300), rightShoulder: (100, 300), leftHip: (560, 600), rightHip: (440, 600))
        #expect(abs(try #require(FrameMetrics.bodyLean(of: left)) + 45) < 1e-4)
        // The same whichever way the person faces (left and right joints exchanged).
        let turned = body(leftShoulder: (700, 300), rightShoulder: (900, 300), leftHip: (440, 600), rightHip: (560, 600))
        #expect(abs(try #require(FrameMetrics.bodyLean(of: turned)) - 45) < 1e-4)
        #expect(FrameMetrics.bodyLean(of: body(leftShoulder: (600, 300), rightShoulder: (400, 300), leftHip: (0, 0), rightHip: (0, 0), hipsVisible: false)) == nil)
    }

    @Test func shoulderTilt() throws {
        let level = body(leftShoulder: (600, 300), rightShoulder: (400, 300), leftHip: (0, 0), rightHip: (0, 0), hipsVisible: false)
        #expect(abs(try #require(FrameMetrics.shoulderTilt(of: level))) < 1e-6)
        // The shoulder on the right of the picture 200 px lower over 200 px: 45 degrees.
        let dropped = body(leftShoulder: (600, 500), rightShoulder: (400, 300), leftHip: (0, 0), rightHip: (0, 0), hipsVisible: false)
        #expect(abs(try #require(FrameMetrics.shoulderTilt(of: dropped)) - 45) < 1e-4)
        // Facing away, the same slope reads the same.
        let turned = body(leftShoulder: (400, 300), rightShoulder: (600, 500), leftHip: (0, 0), rightHip: (0, 0), hipsVisible: false)
        #expect(abs(try #require(FrameMetrics.shoulderTilt(of: turned)) - 45) < 1e-4)
        let raised = body(leftShoulder: (600, 100), rightShoulder: (400, 300), leftHip: (0, 0), rightHip: (0, 0), hipsVisible: false)
        #expect(abs(try #require(FrameMetrics.shoulderTilt(of: raised)) + 45) < 1e-4)
    }

    /// A hand pointing up from the wrist, its fingertips `reach` times as far from the wrist as its knuckles.
    private func hand(reach: Float, scale: Float = 1, tipsVisible: Bool = true) -> HandDetection {
        var joints = [WirePoint](repeating: WirePoint(x: 500, y: 500, confidence: 1), count: 21)
        for (finger, base) in [5, 9, 13, 17].enumerated() {
            let x = 500 + (Float(finger) - 1.5) * 20 * scale
            joints[base] = WirePoint(x: x, y: 500 - 100 * scale, confidence: 1)
            joints[base + 3] = WirePoint(x: x, y: 500 - 100 * scale * reach, confidence: tipsVisible ? 1 : 0)
        }
        return HandDetection(confidence: 1, joints: joints)
    }

    @Test func handOpenness() throws {
        #expect(try #require(FrameMetrics.handOpenness(of: hand(reach: 1.0))) == 0)
        #expect(try #require(FrameMetrics.handOpenness(of: hand(reach: 2.0))) == 1)
        let half = try #require(FrameMetrics.handOpenness(of: hand(reach: 1.45)))
        #expect(half > 0.4 && half < 0.6)
        // The hand's size in the picture does not matter.
        #expect(abs(try #require(FrameMetrics.handOpenness(of: hand(reach: 1.45, scale: 3))) - half) < 1e-3)
        #expect(FrameMetrics.handOpenness(of: hand(reach: 2, tipsVisible: false)) == nil)
    }
}
