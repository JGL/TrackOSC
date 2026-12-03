//
//  FrameMetrics.swift
//  TrackOSC (ReceiverCore)
//
//  Small, pure readings of a decoded frame that apps narrate, route or map:
//  normalised positions, raised hands, how the body leans, how open a hand
//  is, face angles, 3D distance.
//  Coordinates on the wire are pixels with the origin top-left, so "higher
//  on screen" means a smaller y.
//

import Foundation
import PoseioscShared

enum FrameMetrics {
    /// Vision's yaw is positive when the face turns towards its own left,
    /// which appears as the viewer's right on an unmirrored image. Kept as
    /// one constant so the wording can be flipped once if a device says so.
    static let positiveYawIsSubjectLeft = true

    struct Normalised: Equatable, Sendable {
        var x: Double   // 0 = left edge, 1 = right edge
        var y: Double   // 0 = top, 1 = bottom
    }

    static func isVisible(_ point: WirePoint) -> Bool {
        point.confidence > 0
    }

    static func normalised(_ point: WirePoint, in frame: (width: Int32, height: Int32)) -> Normalised? {
        guard isVisible(point), frame.width > 0, frame.height > 0 else { return nil }
        return Normalised(x: Double(point.x) / Double(frame.width), y: Double(point.y) / Double(frame.height))
    }

    static func normalisedCentre(of box: WireRect, in frame: (width: Int32, height: Int32)) -> Normalised? {
        guard frame.width > 0, frame.height > 0 else { return nil }
        return Normalised(x: Double(box.left + box.width / 2) / Double(frame.width),
                          y: Double(box.top + box.height / 2) / Double(frame.height))
    }

    // MARK: - Body (17 PoseNet joints)

    static let noseIndex = 0
    static let leftShoulderIndex = 5, rightShoulderIndex = 6
    static let leftWristIndex = 9, rightWristIndex = 10

    static func nose(of pose: PoseDetection, in frame: (width: Int32, height: Int32)) -> Normalised? {
        guard pose.joints.count > noseIndex else { return nil }
        return normalised(pose.joints[noseIndex], in: frame)
    }

    /// A hand counts as raised when its wrist is visible and above the
    /// matching shoulder. Left/right are the subject's own.
    static func raisedHands(of pose: PoseDetection) -> (left: Bool, right: Bool) {
        guard pose.joints.count >= 11 else { return (false, false) }
        func raised(wrist: Int, shoulder: Int) -> Bool {
            let w = pose.joints[wrist], s = pose.joints[shoulder]
            return isVisible(w) && isVisible(s) && w.y < s.y
        }
        return (raised(wrist: leftWristIndex, shoulder: leftShoulderIndex),
                raised(wrist: rightWristIndex, shoulder: rightShoulderIndex))
    }

    static let leftHipIndex = 11, rightHipIndex = 12

    /// How far the body leans from upright, in degrees: the line from the middle of the hips to the middle
    /// of the shoulders, positive when it leans towards the right of the picture.
    static func bodyLean(of pose: PoseDetection) -> Double? {
        guard pose.joints.count > rightHipIndex else { return nil }
        let ls = pose.joints[leftShoulderIndex], rs = pose.joints[rightShoulderIndex], lh = pose.joints[leftHipIndex], rh = pose.joints[rightHipIndex]
        guard isVisible(ls), isVisible(rs), isVisible(lh), isVisible(rh) else { return nil }
        let across = Double(ls.x + rs.x - lh.x - rh.x) / 2, up = Double(lh.y + rh.y - ls.y - rs.y) / 2
        guard abs(across) + abs(up) > 1e-6 else { return nil }
        return atan2(across, up) * 180 / .pi
    }

    /// The slope of the shoulder line in degrees, read left to right across the picture whichever way the
    /// person faces: positive when the shoulder on the right of the picture is the lower one.
    static func shoulderTilt(of pose: PoseDetection) -> Double? {
        guard pose.joints.count > rightShoulderIndex else { return nil }
        var a = pose.joints[leftShoulderIndex], b = pose.joints[rightShoulderIndex]
        guard isVisible(a), isVisible(b) else { return nil }
        if a.x > b.x { swap(&a, &b) }
        guard b.x - a.x > 1e-6 || abs(b.y - a.y) > 1e-6 else { return nil }
        return atan2(Double(b.y - a.y), Double(b.x - a.x)) * 180 / .pi
    }

    // MARK: - Hands (21 joints)

    /// How open a hand is, from 0 (a fist) to 1 (fingers straight): how far the four fingertips are from
    /// the wrist, measured against the knuckles' distance from it, so it does not depend on the hand's size
    /// in the picture.
    static func handOpenness(of hand: HandDetection) -> Double? {
        guard hand.joints.count >= 21 else { return nil }
        let wrist = hand.joints[0]
        guard isVisible(wrist) else { return nil }
        func distance(_ index: Int) -> Double? {
            let p = hand.joints[index]
            guard isVisible(p) else { return nil }
            return (Double(p.x - wrist.x) * Double(p.x - wrist.x) + Double(p.y - wrist.y) * Double(p.y - wrist.y)).squareRoot()
        }
        // Index, middle, ring and little fingers: knuckle and tip.
        let fingers = [(5, 8), (9, 12), (13, 16), (17, 20)].compactMap { pair -> (Double, Double)? in
            guard let knuckle = distance(pair.0), let tip = distance(pair.1) else { return nil }
            return (knuckle, tip)
        }
        guard fingers.count >= 2 else { return nil }
        let knuckles = fingers.reduce(0) { $0 + $1.0 }, tips = fingers.reduce(0) { $0 + $1.1 }
        guard knuckles > 1e-6 else { return nil }
        // A fist brings the tips about as far from the wrist as the knuckles; a flat hand, nearly twice as far.
        return min(max((tips / knuckles - 1.05) / (1.85 - 1.05), 0), 1)
    }

    // MARK: - Face box angles

    enum Turn: String, Sendable { case straight, left, right }
    enum Tilt: String, Sendable { case level, up, down }

    static func turn(of face: FaceBoxDetection, threshold: Float = 15) -> Turn {
        guard abs(face.yawDegrees) > threshold else { return .straight }
        let subjectLeft = (face.yawDegrees > 0) == positiveYawIsSubjectLeft
        return subjectLeft ? .left : .right
    }

    static func tilt(of face: FaceBoxDetection, threshold: Float = 12) -> Tilt {
        guard abs(face.pitchDegrees) > threshold else { return .level }
        return face.pitchDegrees > 0 ? .up : .down
    }

    // MARK: - 3D body

    static let rootIndex3D = 0

    /// Distance from the camera to the body's root joint, in metres.
    static func distance(of pose: Pose3DDetection) -> Double? {
        guard pose.joints.count > rootIndex3D else { return nil }
        let root = pose.joints[rootIndex3D]
        let d = (Double(root.x) * Double(root.x) + Double(root.y) * Double(root.y) + Double(root.z) * Double(root.z)).squareRoot()
        return d.isFinite && d > 0.05 ? d : nil
    }

    // MARK: - Words

    static func percent(_ value: Double) -> Int {
        Int((min(max(value, 0), 1) * 100).rounded())
    }
}
