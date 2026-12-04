//
//  main.swift
//  poseiosc-testsend
//
//  Sends synthetic animated Poseiosc/VisionOSC frames over OSC so the macOS
//  receiver can be tested without an iPhone.
//
//  Usage: swift run poseiosc-testsend [--landscape] [--lively] [--back] [--turn]
//                                     [--people N] [host] [port]
//  Defaults: one figure facing the camera, portrait frames, to 127.0.0.1 9527.
//    --lively    head shakes, hops, arms up and down, and a slow turn on the
//                spot that crosses the shoulders (for bending and physics)
//    --back      the figure stands with its back to the camera
//    --people N  N figures side by side (1…6), each with its own face, in 2D
//                and in 3D
//    --turn      the 3D figure turns right round on the spot every eight
//                seconds, arms swinging (for rigs that must follow a turn)
//

import Foundation
import PoseioscShared
import SwiftOSC

struct Options {
    var isLandscape = false, isLively = false, isBack = false, isTurning = false
    var peopleCount = 1
    var positional: [String] = []

    init(_ arguments: [String]) {
        var index = 0
        while index < arguments.count {
            switch arguments[index] {
            case "--landscape": isLandscape = true
            case "--lively": isLively = true
            case "--back": isBack = true
            case "--turn": isTurning = true
            case "--people":
                if index + 1 < arguments.count, let n = Int(arguments[index + 1]) {
                    peopleCount = min(max(n, 1), 6)
                    index += 1
                }
            default: positional.append(arguments[index])
            }
            index += 1
        }
    }
}
let options = Options(Array(CommandLine.arguments.dropFirst()))
let isLandscape = options.isLandscape
let isLively = options.isLively
let isBack = options.isBack
let isTurning = options.isTurning
let peopleCount = options.peopleCount
let arguments = options.positional
let host = arguments.count > 0 ? arguments[0] : "127.0.0.1"
let port = arguments.count > 1 ? UInt16(arguments[1]) ?? 9527 : 9527

// Mimics the sender's 720p capture: portrait 720x1280, landscape 1280x720.
let frameWidth: Int32 = isLandscape ? 1280 : 720
let frameHeight: Int32 = isLandscape ? 720 : 1280
let cameraInfo = CameraInfo(
    width: frameWidth, height: frameHeight,
    orientationDegrees: isLandscape ? 0 : 90,
    facing: 1
)
let fps = 30.0

let client = OSCUDPClient()
do {
    try client.start()
} catch {
    FileHandle.standardError.write("Failed to start OSC client: \(error)\n".data(using: .utf8)!)
    exit(1)
}

print("poseiosc-testsend → \(host):\(port) at \(Int(fps)) fps, \(frameWidth)x\(frameHeight) \(cameraInfo.orientationName), \(peopleCount) \(peopleCount == 1 ? "figure" : "figures")\(isLively ? ", lively" : "")\(isBack ? ", back to camera" : "") (Ctrl-C to stop)")

/// One synthetic person: the 2D pose and, while they face the camera, a
/// face in the real 76-point layout sitting on the pose's head.
struct SyntheticFigure {
    var pose: PoseDetection
    var face: FaceDetection?
    var faceBox: FaceBoxDetection?
    var faceContour: FaceContourDetection?
}

/// A stick figure facing the camera (so its left is on the picture's
/// right), limbs swaying with sine waves. With several people each gets a
/// slot across the frame and a phase of its own. `--lively` adds head
/// shakes, hops, arms going up and down and a turn on the spot; `--back`
/// turns the figure round.
func syntheticFigure(time t: Double, index: Int = 0, count: Int = 1) -> SyntheticFigure {
    let w = Float(frameWidth), h = Float(frameHeight)
    let tf = Float(t) + Float(index) * 1.7
    let slot = w / Float(count)
    let scale = min(1, slot / 600)
    let cx = slot * (Float(index) + 0.5) + sinf(tf * 0.7) * slot * 0.1
    let sway = sinf(tf * 2) * 60
    let step = sinf(tf * 4) * 80

    // 1 = facing the camera, −1 = back to it; in between the body narrows and the shoulders cross.
    var turn: Float = isBack ? -1 : 1
    var hop: Float = 0
    var raise: Float = 0
    var headRoll = sinf(tf * 1.1) * 0.08
    if isLively {
        let cycle = fmodf(tf, 12)
        if cycle > 8 && cycle < 11 { turn *= cosf((cycle - 8) / 3 * 2 * .pi) }
        let hopPhase = fmodf(tf, 4)
        if hopPhase < 0.6 { hop = -sinf(hopPhase / 0.6 * .pi) * 120 }
        raise = (sinf(tf * 1.7) + 1) / 2
        headRoll = sinf(tf * 5) * 0.3 * max(0, sinf(tf * 0.9))
    }

    let hipY = h * 0.55
    func p(_ dx: Float, _ y: Float) -> WirePoint {
        WirePoint(x: cx + dx * turn * scale, y: hipY + (y - hipY) * scale + hop, confidence: 0.9)
    }
    let headY = h * 0.2
    let shoulderY = h * 0.32
    let kneeY = h * 0.72
    let ankleY = h * 0.9
    func head(_ dx: Float, _ dy: Float) -> WirePoint {
        p(dx * cosf(headRoll) - dy * sinf(headRoll), headY + dx * sinf(headRoll) + dy * cosf(headRoll))
    }
    let elbowY = shoulderY + 180 - raise * 300
    let wristY = shoulderY + 360 - raise * 640

    // The subject's left is at +x when they face the camera.
    let pose = PoseDetection(confidence: 0.95, joints: [
        head(0, 0),                          // nose
        head(25, -15),                       // leftEye
        head(-25, -15),                      // rightEye
        head(50, 0),                         // leftEar
        head(-50, 0),                        // rightEar
        p(110, shoulderY),                   // leftShoulder
        p(-110, shoulderY),                  // rightShoulder
        p(150 + sway, elbowY),               // leftElbow
        p(-150 - sway, elbowY),              // rightElbow
        p(170 + sway * 1.5, wristY),         // leftWrist
        p(-170 - sway * 1.5, wristY),        // rightWrist
        p(80, hipY),                         // leftHip
        p(-80, hipY),                        // rightHip
        p(90 + step, kneeY),                 // leftKnee
        p(-90 - step, kneeY),                // rightKnee
        p(95 + step, ankleY),                // leftAnkle
        p(-95 - step, ankleY)                // rightAnkle
    ])

    // The face: only while enough of it is turned to the camera.
    guard turn > 0.25 else { return SyntheticFigure(pose: pose) }
    let leftEye = pose.joints[1], rightEye = pose.joints[2]
    let ux = leftEye.x - rightEye.x, uy = leftEye.y - rightEye.y
    let unit = max(1, hypotf(ux, uy))
    let ax = ux / unit, ay = uy / unit           // towards the subject's left
    let dx = -ay, dy = ax                        // down the face
    let ox = (leftEye.x + rightEye.x) / 2, oy = (leftEye.y + rightEye.y) / 2
    let blink: Float = fmodf(tf, 3.1) < 0.15 ? 0.05 : 1
    let mouthOpen = 0.05 + 0.45 * (sinf(tf * 2.3) + 1) / 2
    let browRaise = (sinf(tf * 0.8) + 1) / 2
    let points = FaceLandmarks.canonical(eyeOpen: blink, browRaise: browRaise, mouthOpen: mouthOpen).map { q in
        WirePoint(x: ox + (q.x * ax + q.y * dx) * unit, y: oy + (q.x * ay + q.y * dy) * unit, confidence: 0.8)
    }
    let xs = points.map(\.x), ys = points.map(\.y)
    let box = FaceBoxDetection(
        confidence: 0.92,
        box: WireRect(left: xs.min()!, top: ys.min()!, width: xs.max()! - xs.min()!, height: ys.max()! - ys.min()!),
        rollDegrees: atan2f(ay, ax) * 180 / .pi,
        yawDegrees: (1 - turn) * 60 + cosf(tf * 0.5) * 10,
        pitchDegrees: 0
    )
    let contour = FaceContourDetection(confidence: 0.92, points: points[FaceLandmarks.faceContour].map { WireXY(x: $0.x, y: $0.y) })
    return SyntheticFigure(pose: pose, face: FaceDetection(confidence: 0.92, points: points), faceBox: box, faceContour: contour)
}

func syntheticPose(time t: Double) -> PoseDetection { syntheticFigure(time: t).pose }

/// A waving hand on the first figure's left wrist: fingers continue the
/// forearm and fan with time.
func syntheticHand(time t: Double) -> HandDetection {
    let joints17 = syntheticFigure(time: t, index: 0, count: peopleCount).pose.joints
    let elbow = joints17[7], wrist = joints17[9]
    let forearm = atan2f(wrist.y - elbow.y, wrist.x - elbow.x)
    let size = max(12, hypotf(wrist.x - elbow.x, wrist.y - elbow.y) / 8)
    let wave = sinf(Float(t) * 3) * 0.3

    var joints: [WirePoint] = [WirePoint(x: wrist.x, y: wrist.y, confidence: 0.9)]
    for finger in 0..<5 {
        let baseAngle = forearm + (Float(finger) - 2) * (0.28 + wave * 0.15)
        for segment in 1...4 {
            let radius = Float(segment) * size
            joints.append(WirePoint(
                x: wrist.x + cosf(baseAngle) * radius,
                y: wrist.y + sinf(baseAngle) * radius,
                confidence: 0.85
            ))
        }
    }
    return HandDetection(confidence: 0.9, joints: joints)
}

func syntheticText(time t: Double) -> BoxDetection {
    let w = Float(frameWidth), h = Float(frameHeight)
    return BoxDetection(
        confidence: 0.88,
        box: WireRect(
            left: w * 0.1 + sinf(Float(t) * 0.5) * w * 0.05,
            top: h * 0.65,
            width: w * 0.35,
            height: h * 0.05
        ),
        label: "HELLO"
    )
}

func syntheticAnimal(time t: Double) -> BoxDetection {
    let w = Float(frameWidth), h = Float(frameHeight)
    return BoxDetection(
        confidence: 0.8,
        box: WireRect(
            left: w * 0.55 + cosf(Float(t) * 0.8) * w * 0.08,
            top: h * 0.75,
            width: w * 0.3,
            height: h * 0.15
        ),
        label: "Cat"
    )
}

/// A 1.75 m figure walking on the spot about 2 m from the camera, in metres
/// (Vision camera-relative space: x right, y up), with each joint's pixel
/// projection computed by a simple pinhole model so the 2D and 3D pictures
/// agree. It faces the camera, so its left is at +x. The sign of z is
/// provisional until confirmed on device. With several people they stand
/// 0.9 m apart, each a little out of step with the next.
func syntheticPose3D(time t: Double, index: Int = 0, count: Int = 1) -> Pose3DDetection {
    let w = Float(frameWidth), h = Float(frameHeight)
    let tf = Float(t) + Float(index) * 0.7
    let place = (Float(index) - Float(count - 1) / 2) * 0.9
    let drift = place + sinf(tf * 0.5) * (count > 1 ? 0.15 : 0.4)   // sway left/right
    let swing = sinf(tf * 4) * 0.15           // arm/leg swing along z
    let distance: Float = 2.0                 // metres from the camera
    let focal = h * 0.7                       // pinhole focal length in pixels
    let ry: Float = -0.2                      // root (hip) height relative to the camera

    // With --turn the whole figure turns about the vertical through its hips, once every eight seconds.
    let angle = isTurning ? tf * (2 * .pi / 8) : 0
    func j(_ x: Float, _ y: Float, _ dz: Float = 0) -> WirePoint3D {
        let dx = x - drift
        let turnedX = drift + dx * cosf(angle) + dz * sinf(angle)
        let z = distance - dx * sinf(angle) + dz * cosf(angle)
        return WirePoint3D(x: turnedX, y: y, z: z, px: w / 2 + turnedX * focal / z, py: h / 2 - y * focal / z)
    }

    return Pose3DDetection(confidence: 0.93, bodyHeight: 1.75, joints: [
        j(drift, ry),                                   // root
        j(drift, ry + 0.25),                            // spine
        j(drift, ry + 0.50),                            // centerShoulder
        j(drift, ry + 0.65),                            // centerHead
        j(drift, ry + 0.78),                            // topHead
        j(drift + 0.20, ry + 0.50),                     // leftShoulder
        j(drift + 0.25, ry + 0.25, swing),              // leftElbow
        j(drift + 0.28, ry, swing * 2),                 // leftWrist
        j(drift - 0.20, ry + 0.50),                     // rightShoulder
        j(drift - 0.25, ry + 0.25, -swing),             // rightElbow
        j(drift - 0.28, ry, -swing * 2),                // rightWrist
        j(drift + 0.10, ry),                            // leftHip
        j(drift + 0.12, ry - 0.45, -swing),             // leftKnee
        j(drift + 0.12, ry - 0.90, -swing * 1.5),       // leftAnkle
        j(drift - 0.10, ry),                            // rightHip
        j(drift - 0.12, ry - 0.45, swing),              // rightKnee
        j(drift - 0.12, ry - 0.90, swing * 1.5)         // rightAnkle
    ])
}

/// A QR code held in the lower-right quarter, rocking gently so the corner
/// order (TL, TR, BR, BL) is visible on screen.
func syntheticBarcode(time t: Double) -> BarcodeDetection {
    let w = Float(frameWidth), h = Float(frameHeight)
    let cx = w * 0.62, cy = h * 0.58
    let half: Float = 90
    let angle = sinf(Float(t) * 0.8) * 0.2
    func corner(_ dx: Float, _ dy: Float) -> WireXY {
        WireXY(
            x: cx + dx * cosf(angle) - dy * sinf(angle),
            y: cy + dx * sinf(angle) + dy * cosf(angle)
        )
    }
    let corners = [corner(-half, -half), corner(half, -half), corner(half, half), corner(-half, half)]
    let xs = corners.map(\.x), ys = corners.map(\.y)
    return BarcodeDetection(
        confidence: 1.0,
        box: WireRect(left: xs.min()!, top: ys.min()!, width: xs.max()! - xs.min()!, height: ys.max()! - ys.min()!),
        corners: corners,
        symbology: "QR",
        payload: "https://github.com/JGL/TrackOSC"
    )
}

/// A side-view quadruped in the lower-right, legs stepping and tail wagging,
/// with one joint (the far eye) missing to exercise the sentinel.
func syntheticAnimalPose(time t: Double) -> AnimalPoseDetection {
    let w = Float(frameWidth), h = Float(frameHeight)
    let cx = w * 0.7 + cosf(Float(t) * 0.8) * w * 0.08, cy = h * 0.82
    let step = sinf(Float(t) * 4) * 18
    let wag = sinf(Float(t) * 6) * 12
    func p(_ x: Float, _ y: Float) -> WirePoint { WirePoint(x: cx + x, y: cy + y, confidence: 0.85) }
    let missing = WirePoint.missing(frameHeight: h)

    return AnimalPoseDetection(confidence: 0.88, joints: [
        p(110, -40),                 // nose
        p(85, -60),                  // leftEye
        missing,                     // rightEye (occluded in side view)
        p(60, -95), p(65, -80), p(70, -65),     // leftEarTop/Middle/Bottom
        p(48, -92), p(53, -78), p(58, -64),     // rightEarTop/Middle/Bottom
        p(50, -40),                  // neck
        p(45, 5), p(45 + step, 40), p(45 + step * 1.5, 75),          // left front leg
        p(57, 5), p(57 - step, 40), p(57 - step * 1.5, 75),          // right front leg
        p(-55, 5), p(-55 - step, 40), p(-55 - step * 1.5, 75),       // left back leg
        p(-43, 5), p(-43 + step, 40), p(-43 + step * 1.5, 75),       // right back leg
        p(-80, -30), p(-115, -45 + wag), p(-145, -40 + wag * 2)      // tailTop/Middle/Bottom
    ])
}

/// A whole-body box hugging a synthetic 2D pose.
func syntheticHuman(around pose: PoseDetection) -> HumanDetection {
    let xs = pose.joints.map(\.x), ys = pose.joints.map(\.y)
    let margin: Float = 40
    return HumanDetection(
        confidence: 0.97,
        box: WireRect(
            left: xs.min()! - margin,
            top: ys.min()! - margin,
            width: xs.max()! - xs.min()! + margin * 2,
            height: ys.max()! - ys.min()! + margin * 2
        )
    )
}

/// Two drifting blobs' outlines, as the contour detector would report them.
func syntheticContours(time t: Double) -> [ContourDetection] {
    let w = Float(frameWidth), h = Float(frameHeight)
    func blob(cx: Float, cy: Float, radius: Float, wobble: Float, phase: Float) -> ContourDetection {
        let points = (0..<24).map { i -> WireXY in
            let a = Float(i) / 24 * 2 * .pi
            let r = radius * (1 + wobble * sinf(a * 3 + phase))
            return WireXY(x: cx + cosf(a) * r, y: cy + sinf(a) * r)
        }
        return ContourDetection(confidence: 1, points: points)
    }
    let ft = Float(t)
    return [
        blob(cx: w * 0.22, cy: h * 0.42 + sinf(ft * 0.9) * 40, radius: 70, wobble: 0.15, phase: ft),
        blob(cx: w * 0.8, cy: h * 0.32, radius: 45, wobble: 0.25, phase: -ft * 1.3)
    ]
}

/// A horizon that slowly rocks about the frame's centre.
func syntheticHorizon(time t: Double) -> HorizonDetection {
    let w = Float(frameWidth), h = Float(frameHeight)
    let angle = sinf(Float(t) * 0.5) * 8   // degrees
    let cy = h * 0.5
    let dy = tanf(angle * .pi / 180) * (w / 2)
    return HorizonDetection(confidence: 0.95, angleDegrees: angle,
                            start: WireXY(x: 0, y: cy - dy), end: WireXY(x: w, y: cy + dy))
}

/// A rectangle seen in perspective, sliding along the bottom of the frame.
func syntheticRectangle(time t: Double) -> RectangleDetection {
    let w = Float(frameWidth), h = Float(frameHeight)
    let cx = w * 0.3 + sinf(Float(t) * 0.6) * w * 0.12, cy = h * 0.8
    let corners = [
        WireXY(x: cx - 90, y: cy - 40), WireXY(x: cx + 110, y: cy - 55),
        WireXY(x: cx + 120, y: cy + 50), WireXY(x: cx - 100, y: cy + 40)
    ]
    let xs = corners.map(\.x), ys = corners.map(\.y)
    return RectangleDetection(
        confidence: 0.9,
        box: WireRect(left: xs.min()!, top: ys.min()!, width: xs.max()! - xs.min()!, height: ys.max()! - ys.min()!),
        corners: corners
    )
}

let start = Date()
while true {
    let t = Date().timeIntervalSince(start)
    let figures = (0..<peopleCount).map { syntheticFigure(time: t, index: $0, count: peopleCount) }
    let messages: [OSCMessage] = [
        WireCodec.encodeCameraInfo(cameraInfo),
        WireCodec.encodePoses(DetectionFrame(width: frameWidth, height: frameHeight, detections: figures.map(\.pose))),
        WireCodec.encodeHands(DetectionFrame(width: frameWidth, height: frameHeight, detections: [syntheticHand(time: t)])),
        WireCodec.encodeFaces(DetectionFrame(width: frameWidth, height: frameHeight, detections: figures.compactMap(\.face))),
        WireCodec.encodeFaceBoxes(DetectionFrame(width: frameWidth, height: frameHeight, detections: figures.compactMap(\.faceBox))),
        WireCodec.encodeFaceContours(DetectionFrame(width: frameWidth, height: frameHeight, detections: figures.compactMap(\.faceContour))),
        WireCodec.encodeTexts(DetectionFrame(width: frameWidth, height: frameHeight, detections: [syntheticText(time: t)])),
        WireCodec.encodeAnimals(DetectionFrame(width: frameWidth, height: frameHeight, detections: [syntheticAnimal(time: t)])),
        WireCodec.encodePoses3D(DetectionFrame(width: frameWidth, height: frameHeight, detections: (0..<peopleCount).map { syntheticPose3D(time: t, index: $0, count: peopleCount) })),
        WireCodec.encodeBarcodes(DetectionFrame(width: frameWidth, height: frameHeight, detections: [syntheticBarcode(time: t)])),
        WireCodec.encodeAnimalPoses(DetectionFrame(width: frameWidth, height: frameHeight, detections: [syntheticAnimalPose(time: t)])),
        WireCodec.encodeHumans(DetectionFrame(width: frameWidth, height: frameHeight, detections: figures.map { syntheticHuman(around: $0.pose) })),
        WireCodec.encodeContours(DetectionFrame(width: frameWidth, height: frameHeight, detections: syntheticContours(time: t))),
        WireCodec.encodeHorizon(DetectionFrame(width: frameWidth, height: frameHeight, detections: [syntheticHorizon(time: t)])),
        WireCodec.encodeRectangles(DetectionFrame(width: frameWidth, height: frameHeight, detections: [syntheticRectangle(time: t)]))
    ]
    for message in messages {
        do {
            try client.send(message, to: host, port: port)
        } catch {
            FileHandle.standardError.write("send failed: \(error)\n".data(using: .utf8)!)
        }
    }
    Thread.sleep(forTimeInterval: 1.0 / fps)
}
