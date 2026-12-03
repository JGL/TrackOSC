//
//  PoseAnimatorTests.swift
//  CostumeCoreTests
//
//  A Pose Animator-format character built for the purpose (skeleton group
//  of named circles, illustration group of art, one keyed sub-group), the
//  Vision → Pose Animator face mapping, and the rig that drives it.
//

import CoreGraphics
import Foundation
import Testing
@testable import CostumeCore

private func close(_ a: CGPoint, _ b: CGPoint, _ tolerance: CGFloat = 1e-6) -> Bool {
    abs(a.x - b.x) <= tolerance && abs(a.y - b.y) <= tolerance
}

/// The canonical 76-point face: interocular units, the subject's left at +x, y down.
func canonicalFace(mouthOpen: CGFloat = 0.1) -> [CGPoint] { CanonicalFace.points(mouthOpen: mouthOpen) }

/// The canonical face placed on a 1200 × 1200 drawing: pupils' midpoint at (600, 300), 60 px between them.
let fixtureFace: [CGPoint] = canonicalFace().map { CGPoint(x: 600 + $0.x * 60, y: 300 + $0.y * 60) }

let fixtureBody: [String: CGPoint] = [
    "leftShoulder": CGPoint(x: 700, y: 480), "rightShoulder": CGPoint(x: 500, y: 480),
    "leftElbow": CGPoint(x: 760, y: 620), "rightElbow": CGPoint(x: 440, y: 620),
    "leftWrist": CGPoint(x: 780, y: 760), "rightWrist": CGPoint(x: 420, y: 760),
    "leftHip": CGPoint(x: 660, y: 760), "rightHip": CGPoint(x: 540, y: 760),
    "leftKnee": CGPoint(x: 665, y: 930), "rightKnee": CGPoint(x: 535, y: 930),
    "leftAnkle": CGPoint(x: 668, y: 1100), "rightAnkle": CGPoint(x: 532, y: 1100),
]

/// Rest positions of the face points: what the mapping gives for the fixture face, plus a forehead.
let fixtureFacePoints: [String: CGPoint] = {
    var points = VisionFaceMap.derive(fixtureFace)
    points["topMid"] = CGPoint(x: 600, y: 222)
    points["leftTop0"] = CGPoint(x: 630, y: 228); points["rightTop0"] = CGPoint(x: 570, y: 228)
    points["leftTop1"] = CGPoint(x: 655, y: 250); points["rightTop1"] = CGPoint(x: 545, y: 250)
    return points
}()

/// A character in Pose Animator's format, written the way Illustrator writes it (`skeleton_1_`, `illustration_1_`).
func poseAnimatorSVG() -> String {
    var s = "<svg xmlns=\"http://www.w3.org/2000/svg\" viewBox=\"0 0 1200 1200\" width=\"1200px\" height=\"1200px\">\n"
    s += "<g id=\"illustration_1_\">\n"
    s += "  <path style=\"fill:#3366CC;\" d=\"M500,480 L700,480 L660,760 L540,760 Z\"/>\n"
    s += "  <path style=\"fill:#FFCC99;\" d=\"M706,519 L724,511 L770,620 L790,760 L770,760 L750,620 Z\"/>\n"
    s += "  <ellipse style=\"fill:#FFE0B2;stroke:#000000;stroke-width:2;\" cx=\"600\" cy=\"320\" rx=\"75\" ry=\"95\"/>\n"
    s += "  <g>\n    <ellipse style=\"fill:#CC0000;\" cx=\"600\" cy=\"363\" rx=\"22\" ry=\"8\"/>\n  </g>\n"
    // A keyed sub-group: copies of the left eye's keypoints, shifted 4 px, and the eye drawn with them.
    s += "  <g>\n"
    for k in 0..<6 {
        let p = fixtureFacePoints["leftEye\(k)"]!
        s += "    <circle id=\"leftEye\(k)_1_\" cx=\"\(p.x + 4)\" cy=\"\(p.y)\" r=\"0.8\"/>\n"
    }
    s += "    <ellipse style=\"fill:#FFFFFF;stroke:#333333;\" cx=\"634\" cy=\"300\" rx=\"13\" ry=\"6\"/>\n  </g>\n"
    s += "</g>\n<g id=\"skeleton_1_\">\n"
    s += "  <polygon style=\"fill:none;stroke:#000000;\" points=\"500,480 700,480 660,760 540,760\"/>\n"
    for (name, p) in fixtureBody.sorted(by: { $0.key < $1.key }) {
        s += "  <circle id=\"\(name)\" cx=\"\(p.x)\" cy=\"\(p.y)\" r=\"8.2\"/>\n"
    }
    for (name, p) in fixtureFacePoints.sorted(by: { $0.key < $1.key }) {
        s += "  <circle id=\"\(name)\" cx=\"\(p.x)\" cy=\"\(p.y)\" r=\"0.8\"/>\n"
    }
    s += "</g>\n</svg>\n"
    return s
}

func fixtureCharacter() throws -> PoseAnimatorPuppet {
    guard case .poseAnimator(let p) = try PuppetLoader.load(name: "fixture", data: Data(poseAnimatorSVG().utf8)) else {
        throw SVGParseError.notSVG
    }
    return p
}

/// A tracked person standing exactly where the character was drawn, moved by `t`.
func restInput(_ t: CGAffineTransform = .identity, landmarks: Bool = false) -> RigInput {
    var body = [CGPoint](repeating: .zero, count: 17)
    var visible = [Bool](repeating: false, count: 17)
    for (k, name) in PoseAnimatorSkeleton.bodyJoints.enumerated() {
        let i = PoseAnimatorSkeleton.bodyJointIndices[k]
        body[i] = fixtureBody[name]!.applying(t); visible[i] = true
    }
    body[BodyJoint.leftEar] = fixtureFacePoints["leftJaw2"]!.applying(t); visible[BodyJoint.leftEar] = true
    body[BodyJoint.rightEar] = fixtureFacePoints["rightJaw2"]!.applying(t); visible[BodyJoint.rightEar] = true
    let face = landmarks ? RigFace(landmarks: fixtureFace.map { $0.applying(t) }, rollDegrees: 0, mouthOpenness: 0.1) : nil
    return RigInput(body: body, bodyVisible: visible, face: face)
}

private func points(of items: [DrawItem]) -> [[CGPoint]] {
    var out: [[CGPoint]] = []
    for item in items {
        if case .paths(let shapes, _) = item { out += shapes.map { FlatPath($0.path).points } }
    }
    return out
}

@Suite("Pose Animator skeleton and face mapping")
struct PoseAnimatorTableTests {
    @Test func theTablesMatchPoseAnimator() {
        #expect(PoseAnimatorSkeleton.bodyJoints.count == 12)
        #expect(PoseAnimatorSkeleton.facePoints.count == 73)
        #expect(Set(PoseAnimatorSkeleton.allPoints).count == 85)
        #expect(PoseAnimatorSkeleton.bones.count == 80)
        #expect(PoseAnimatorSkeleton.bones.filter(\.isFace).count == 68)
        for bone in PoseAnimatorSkeleton.bones {
            #expect(PoseAnimatorSkeleton.indexByName[bone.a] != nil && PoseAnimatorSkeleton.indexByName[bone.b] != nil, "\(bone.a)-\(bone.b)")
        }
        // 69 face points are bone ends; the top two jaw points on each side are in no bone.
        let ends = Set(PoseAnimatorSkeleton.bones.filter(\.isFace).flatMap { [$0.a, $0.b] })
        #expect(ends.count == 69)
        #expect(!ends.contains("leftJaw0") && !ends.contains("rightJaw1"))
        // Labels as Illustrator writes copies.
        #expect(PoseAnimatorSkeleton.pointName(for: "leftEye0") == "leftEye0")
        #expect(PoseAnimatorSkeleton.pointName(for: "rightUpperLipTop1_2_") == "rightUpperLipTop1")
        #expect(PoseAnimatorSkeleton.pointName(for: "Backdrop") == nil)
    }

    @Test func visionLandmarksBecomeTheNamedPoints() {
        let face = canonicalFace()
        let d = VisionFaceMap.derive(face)
        #expect(d.count == 64)                        // 73 less the forehead (5) and the four unused jaw points
        #expect(d.values.allSatisfy { $0.x.isFinite && $0.y.isFinite })
        // Eyes: 0 outer, 3 inner, 1–2 on the upper lid.
        #expect(d["leftEye0"] == face[0] && d["leftEye3"] == face[3])
        #expect(d["leftEye1"]!.y < 0 && d["leftEye4"]!.y > 0)
        #expect(d["rightEye0"]!.x < d["rightEye3"]!.x && d["rightEye0"]!.x < -0.5)
        // Brows from the outer end in; nose from between the eyes to the tip.
        #expect(d["leftBrow0"]!.x > d["leftBrow4"]!.x && d["rightBrow0"]!.x < d["rightBrow4"]!.x)
        #expect(d["nose0"]!.y < d["nose4"]!.y)
        #expect(d["leftNose0"]!.x > 0.2 && d["rightNose0"]!.x < -0.2)
        // Jaw: ear to chin on each side; the chin is the middle of the contour.
        #expect(d["jawMid"] == face[VisionFaceMap.contour.lowerBound + 8])
        #expect(d["leftJaw2"] == face[VisionFaceMap.contour.lowerBound])
        #expect(d["leftJaw7"]!.y > d["leftJaw2"]!.y && d["leftJaw7"]!.x > 0)
        #expect(d["rightJaw2"]!.x < -1)
        // Lips: corners, middles above and below.
        #expect(d["leftMouthCorner"]!.x > 0.4 && d["rightMouthCorner"]!.x < -0.4)
        #expect(abs(d["upperLipTopMid"]!.x) < 1e-6 && d["upperLipTopMid"]!.y < d["lowerLipBottomMid"]!.y)
        #expect(d["upperLipBottomMid"]!.y < d["lowerLipTopMid"]!.y)
        #expect(d["leftUpperLipTop0"]!.x > d["leftUpperLipTop1"]!.x)   // 0 is nearer the corner
    }

    @Test func pointOrderInsideARegionDoesNotMatterAndMirrorsMirror() {
        let face = canonicalFace(mouthOpen: 0.3)
        let d = VisionFaceMap.derive(face)
        // Reverse every region's order.
        var shuffled = face
        for range in [VisionFaceMap.leftEye, VisionFaceMap.rightEye, VisionFaceMap.leftBrow, VisionFaceMap.rightBrow,
                      VisionFaceMap.outerLips, VisionFaceMap.innerLips, VisionFaceMap.nose, VisionFaceMap.noseCrest, VisionFaceMap.contour] {
            shuffled.replaceSubrange(range, with: face[range].reversed())
        }
        let e = VisionFaceMap.derive(shuffled)
        #expect(e.count == d.count)
        for (name, p) in d { #expect(close(e[name]!, p, 1e-9), "\(name)") }
        // A mirrored face gives mirrored points under the same names.
        let m = VisionFaceMap.derive(face.map { CGPoint(x: -$0.x, y: $0.y) })
        for (name, p) in d { #expect(close(m[name]!, CGPoint(x: -p.x, y: p.y), 1e-9), "\(name)") }
        // Swapping the sides swaps the names.
        let s = VisionFaceMap.derive(face, swapSides: true)
        #expect(close(s["rightEye0"]!, d["leftEye0"]!, 1e-9))
    }
}

@Suite("Pose Animator characters")
struct PoseAnimatorCharacterTests {
    @Test func loadingBindsTheArtAndDrawsNoSkeleton() throws {
        let p = try fixtureCharacter()
        #expect(p.warnings.isEmpty, "\(p.warnings)")
        #expect(p.viewBox == CGRect(x: 0, y: 0, width: 1200, height: 1200))
        // Torso, arm, head, mouth (an unkeyed sub-group, drawn), eye: in document order. No circles, no guide polygon.
        #expect(p.shapes.count == 5)
        #expect(p.shapes.map(\.group) == [.torso, .leftArm, .face, .face, .face])
        #expect(p.scenery.isEmpty)
        #expect(p.bones.filter { !$0.isSecondary }.count == 80)
        // The eye's sub-group carries six keypoints: six secondary bones, and the eye is bound to them alone.
        #expect(p.secondary.count == 6)
        #expect(p.bones.filter(\.isSecondary).count == 6)
        #expect(p.shapes[4].boneWeights.allSatisfy { p.bones[$0.bone].isSecondary })
        // The arm leans on the arm's two bones only; weights of every point sum to 1.
        #expect(Set(p.shapes[1].boneWeights.map { p.bones[$0.bone].group }) == [.leftArm])
        for shape in p.shapes {
            for i in 0..<shape.skinned.binding.pointCount {
                #expect(abs(shape.skinned.binding.influences(of: i).reduce(0) { $0 + $1.weight } - 1) < 1e-9)
            }
        }
        #expect(Puppet.poseAnimator(p).parts.count == 6)
    }

    @Test func standingAsDrawnReproducesTheDrawing() throws {
        let p = try fixtureCharacter()
        var rig = PoseAnimatorRig()
        // Ears only (no landmarks): the face rides on the ear line.
        let solved = rig.solve(puppet: p, input: restInput(), deltaTime: 1)
        let out = points(of: solved.items)
        #expect(out.count == 5)
        for (drawn, shape) in zip(out, p.shapes) {
            for (a, b) in zip(drawn, shape.skinned.flat.points) { #expect(close(a, b, 1e-6)) }
        }
        #expect(!rig.isMirrored)
        #expect(solved.liveGroups == [PoseAnimatorSkeleton.Group.torso.rawValue, PoseAnimatorSkeleton.Group.leftArm.rawValue, PoseAnimatorSkeleton.Group.face.rawValue])
        // With landmarks the face comes from Vision's points instead: the same drawing again.
        var rig2 = PoseAnimatorRig()
        let withFace = rig2.solve(puppet: p, input: restInput(landmarks: true), deltaTime: 1)
        for (drawn, shape) in zip(points(of: withFace.items), p.shapes) {
            for (a, b) in zip(drawn, shape.skinned.flat.points) { #expect(close(a, b, 1e-6)) }
        }
        #expect(withFace.debug.count == 64)
    }

    @Test func movingScalingAndMirroringCarryThrough() throws {
        let p = try fixtureCharacter()
        // Half size, moved: every point follows.
        let t = CGAffineTransform(translationX: 300, y: 50).scaledBy(x: 0.5, y: 0.5)
        var rig = PoseAnimatorRig()
        let moved = rig.solve(puppet: p, input: restInput(t, landmarks: true), deltaTime: 1)
        for (drawn, shape) in zip(points(of: moved.items), p.shapes) {
            for (a, b) in zip(drawn, shape.skinned.flat.points) { #expect(close(a, b.applying(t), 1e-6)) }
        }
        // Stroke widths follow the scale.
        if case .paths(let shapes, _) = moved.items[0] { #expect(abs(shapes[2].style.strokeWidth - 1) < 1e-6) }
        // A mirror image of the person draws the mirror image of the character (not a torso turned inside out).
        let flip = CGAffineTransform(translationX: 1200, y: 0).scaledBy(x: -1, y: 1)
        for landmarks in [false, true] {
            var mirrorRig = PoseAnimatorRig()
            let mirrored = mirrorRig.solve(puppet: p, input: restInput(flip, landmarks: landmarks), deltaTime: 1)
            #expect(mirrorRig.isMirrored)
            for (drawn, shape) in zip(points(of: mirrored.items), p.shapes) {
                for (a, b) in zip(drawn, shape.skinned.flat.points) { #expect(close(a, b.applying(flip), 1e-6)) }
            }
        }
    }

    @Test func raisingAnArmMovesOnlyTheArm() throws {
        let p = try fixtureCharacter()
        var rig = PoseAnimatorRig()
        var input = restInput()
        input.body[BodyJoint.leftElbow] = CGPoint(x: 820, y: 420)
        input.body[BodyJoint.leftWrist] = CGPoint(x: 900, y: 300)
        let out = points(of: rig.solve(puppet: p, input: input, deltaTime: 1).items)
        // The torso path leans on the torso bones only, so it stays put (the body scale changes a little with the arm's length).
        for (a, b) in zip(out[0], p.shapes[0].skinned.flat.points) { #expect(close(a, b, 3)) }
        // The arm's far end follows the wrist.
        let wristEnd = out[1][3]   // the path's point drawn at the wrist (790, 760)
        #expect(hypot(wristEnd.x - 900, wristEnd.y - 300) < 25, "\(wristEnd)")
    }

    @Test func pathsWhoseBonesAreUnseenFadeOutAlone() throws {
        let p = try fixtureCharacter()
        var rig = PoseAnimatorRig()
        rig.fadeSeconds = 0.5
        var input = restInput()
        _ = rig.solve(puppet: p, input: input, deltaTime: 1)
        input.bodyVisible[BodyJoint.leftElbow] = false
        input.bodyVisible[BodyJoint.leftWrist] = false
        let fading = rig.solve(puppet: p, input: input, deltaTime: 0.25).items
        var opacities: [CGFloat] = []
        for item in fading { if case .paths(let shapes, let opacity) = item { opacities += shapes.map { _ in opacity } } }
        #expect(opacities.count == 5)
        #expect(opacities[0] == 1 && abs(opacities[1] - 0.5) < 0.01 && opacities[2] == 1)
        let gone = rig.solve(puppet: p, input: input, deltaTime: 0.25)
        #expect(points(of: gone.items).count == 4)
        #expect(!gone.liveGroups.contains(PoseAnimatorSkeleton.Group.leftArm.rawValue))
        // A webcam that never sees the legs: nothing explodes and the upper body draws.
        var rig2 = PoseAnimatorRig()
        var upper = restInput()
        for i in 11...16 { upper.bodyVisible[i] = false }
        let half = rig2.solve(puppet: p, input: upper, deltaTime: 1)
        #expect(points(of: half.items).allSatisfy { $0.allSatisfy { $0.x.isFinite && $0.y.isFinite } })
        #expect(half.liveGroups.contains(PoseAnimatorSkeleton.Group.face.rawValue))
    }

    @Test func thePuppetRigWrapsBothKinds() throws {
        let p = try fixtureCharacter()
        var rig = PuppetRig()
        let frame = rig.solve(.poseAnimator(p), input: restInput(landmarks: true), deltaTime: 1)
        #expect(frame.items.count == 1)          // five paths at full opacity share one item
        #expect(frame.liveParts.count == 3)
        #expect(frame.debugPoints.count == 64)
        #expect(!frame.isFlipped)
    }
}
