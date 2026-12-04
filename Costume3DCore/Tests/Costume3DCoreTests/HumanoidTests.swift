//
//  HumanoidTests.swift
//
//  Any humanoid rig: reading joint names, finding the bones, and posing a
//  skeleton whatever its names, rest pose, bone axes, units or up axis.
//

import Foundation
import simd
import Testing
@testable import Costume3DCore

/// Joint positions after a solve, by forward kinematics with the rig's own bone lengths (costume space, before the height scale).
func solvedPositions(_ rest: RestPose, _ result: FKResult) -> [SIMD3<Float>] {
    var out = [SIMD3<Float>](repeating: .zero, count: rest.count)
    for i in 0..<rest.count {
        let p = rest.parents[i]
        out[i] = p < 0 ? rest.rootTranslation + rest.rootRotation.act(rest.localTranslations[i] * rest.rootScale)
                       : out[p] + result.worldRotations[p].act(rest.localTranslations[i] * rest.rootScale)
    }
    return out
}

/// Where the main bones end up relative to the hips, in metres at the wearer's size.
func bonePositions(_ rig: HumanoidRig, _ result: FKResult) -> [HumanBone: SIMD3<Float>] {
    let positions = solvedPositions(rig.rest, result)
    guard let hips = rig.map.bones[.hips] else { return [:] }
    var out: [HumanBone: SIMD3<Float>] = [:]
    for bone in comparedBones { if let joint = rig.map.bones[bone] { out[bone] = (positions[joint] - positions[hips]) * result.scale } }
    return out
}

let comparedBones: [HumanBone] = [.head, .leftUpperArm, .leftLowerArm, .leftHand, .rightUpperArm, .rightLowerArm, .rightHand,
                                  .leftUpperLeg, .leftLowerLeg, .leftFoot, .rightUpperLeg, .rightLowerLeg, .rightFoot]

/// An example rig as the app would hold it: upright and in metres whatever the file's units and up axis.
func rig(_ example: ExampleRig) -> (rig: HumanoidRig, built: ExampleRig.Built) {
    let built = example.build()
    var rest = built.rest
    rest.rootScale = 1 / example.unitsPerMetre
    if example.zUp { rest.rootRotation = simd_quatf(angle: -.pi / 2, axis: SIMD3<Float>(1, 0, 0)) }
    return (HumanoidRig(rest: rest)!, built)
}

func solve(_ rig: HumanoidRig, _ live: Live3D) -> FKResult {
    var solver = FKSolver()
    solver.smoothing = 0
    return solver.solve(rig: rig, live: live, deltaTime: 1)!
}

/// Live bodies to pose with. The trunk stays rigid in all of them, so rigs with different numbers of spine joints agree.
func livePoses() -> [(name: String, live: Live3D)] {
    var out: [(String, Live3D)] = [("T-pose", tPoseLive())]
    var arms = tPoseLive()
    // Left arm down with the forearm forward; right arm up with the forearm bent in over the head.
    arms.joints[Body3D.leftElbow] = arms.joints[Body3D.leftShoulder] + SIMD3<Float>(0.05, -0.27, 0)
    arms.joints[Body3D.leftWrist] = arms.joints[Body3D.leftElbow] + SIMD3<Float>(0, -0.05, 0.25)
    arms.joints[Body3D.rightElbow] = arms.joints[Body3D.rightShoulder] + SIMD3<Float>(-0.1, 0.26, 0)
    arms.joints[Body3D.rightWrist] = arms.joints[Body3D.rightElbow] + SIMD3<Float>(0.2, 0.15, 0.05)
    out.append(("arms", arms))
    var legs = tPoseLive()
    // Left knee lifted and bent; right leg out to the side.
    legs.joints[Body3D.leftKnee] = legs.joints[Body3D.leftHip] + SIMD3<Float>(0, -0.2, 0.37)
    legs.joints[Body3D.leftAnkle] = legs.joints[Body3D.leftKnee] + SIMD3<Float>(0, -0.4, -0.1)
    legs.joints[Body3D.rightKnee] = legs.joints[Body3D.rightHip] + SIMD3<Float>(-0.25, -0.33, 0)
    legs.joints[Body3D.rightAnkle] = legs.joints[Body3D.rightKnee] + SIMD3<Float>(-0.1, -0.4, 0)
    out.append(("legs", legs))
    return out
}

func turned(_ live: Live3D, degrees: Float) -> Live3D {
    let q = simd_quatf(angle: degrees * .pi / 180, axis: SIMD3<Float>(0, 1, 0))
    let hips = live.joints[Body3D.root]
    return Live3D(joints: live.joints.map { hips + q.act($0 - hips) }, bodyHeight: live.bodyHeight)
}

@Suite("Joint names")
struct JointNameTests {
    @Test func namesAreReadAcrossTools() {
        let cases: [(String, ParsedJointName.Part?, BodySide?, Bool)] = [
            ("mixamorig:Hips", .hips, nil, false), ("mixamorig:LeftForeArm", .lowerArm, .left, false), ("mixamorig_RightUpLeg", .upperLeg, .right, false),
            ("mixamorig9:LeftLeg", .leg, .left, false), ("mixamorig:LeftArm", .arm, .left, false), ("mixamorig:RightToeBase", .toes, .right, false),
            ("mixamorig:HeadTop_End", .head, nil, true), ("mixamorig:LeftHandIndex2", .finger(.index), .left, false), ("mixamorig:Spine2", .trunk, nil, false),
            ("pelvis", .hips, nil, false), ("upperarm_l", .upperArm, .left, false), ("lowerarm_twist_01_r", .lowerArm, .right, true), ("calf_r", .lowerLeg, .right, false),
            ("ball_l", .toes, .left, false), ("clavicle_r", .shoulder, .right, false), ("ik_foot_l", .foot, .left, true), ("pinky_03_r", .finger(.little), .right, false),
            ("DEF-spine.004", .trunk, nil, false), ("DEF-upper_arm.L", .upperArm, .left, false), ("DEF-forearm.R.001", .lowerArm, .right, false),
            ("DEF-thigh.L", .upperLeg, .left, false), ("DEF-shin.R", .lowerLeg, .right, false), ("DEF-f_index.01.L", .finger(.index), .left, false),
            ("ORG-hand.L", .hand, .left, true), ("MCH-forearm_tweak.L", nil, .left, true),
            ("J_Bip_C_Hips", .hips, nil, false), ("J_Bip_L_UpperArm", .upperArm, .left, false), ("J_Bip_R_LowerLeg", .lowerLeg, .right, false),
            ("J_Bip_C_UpperChest", .trunk, nil, false), ("J_Bip_L_Little3", .finger(.little), .left, false), ("J_Adj_R_FaceEye", .eye, .right, false), ("J_Sec_Hair3_02", nil, nil, true),
            ("root/hips_joint/left_upLeg_joint", .upperLeg, .left, false), ("left_forearm_joint", .lowerArm, .left, false), ("right_handMidStart_joint", .finger(.middle), .right, false),
            ("left_toesEnd_joint", .toes, .left, true), ("neck_3_joint", .neck, nil, false), ("right_eyeUpperLid_joint", nil, .right, true),
            ("Left Elbow", .lowerArm, .left, false), ("RightWrist", .hand, .right, false), ("lShldr", .upperArm, .left, false), ("rThigh", .upperLeg, .right, false),
            ("Armature|Hip", .hips, nil, false), ("L_Ankle", .foot, .left, false), ("Tail_03", nil, nil, true),
        ]
        for (name, part, side, helper) in cases {
            let parsed = JointNameParser.parse(name)
            #expect(parsed.part == part, "\(name): part \(String(describing: parsed.part)), words \(parsed.words)")
            #expect(parsed.side == side, "\(name): side")
            #expect(parsed.isHelper == helper, "\(name): helper")
        }
        #expect(JointNameParser.parse("mixamorig:LeftHandIndex2").numbers == [2])
        #expect(JointNameParser.parse("mixamorig:Hips").schemeHint == "Mixamo")
        #expect(JointNameParser.parse("DEF-spine.004").schemeHint == "Rigify")
        #expect(JointNameParser.parse("J_Bip_C_Hips").schemeHint == "VRoid")
        #expect(JointNameParser.parse("left_forearm_joint").schemeHint == "Apple")
        #expect(JointNameParser.parse("upperarm_l").schemeHint == "Unreal")
    }

    @Test func bonesHaveSidesAndLabels() {
        #expect(HumanBone.leftUpperArm.side == .left)
        #expect(HumanBone.hips.side == nil)
        #expect(HumanBone.leftLittleDistal.mirrored == .rightLittleDistal)
        #expect(HumanBone.head.mirrored == .head)
        #expect(HumanBone.leftUpperArm.label == "Left upper arm")
        #expect(HumanBone(.right, "Foot") == .rightFoot)
        #expect(HumanBone.fromVRM0("leftThumbIntermediate") == .leftThumbProximal)
        #expect(HumanBone.fromVRM0("leftThumbProximal") == .leftThumbMetacarpal)
        #expect(HumanBone.fromVRM0("rightIndexProximal") == .rightIndexProximal)
        #expect(HumanBone.leftIndexDistal.isFinger && !HumanBone.leftHand.isFinger)
    }
}

@Suite("Finding the bones")
struct HumanoidMapTests {
    @Test(arguments: ExampleRig.Scheme.allCases) func everySchemeMapsCompletely(scheme: ExampleRig.Scheme) {
        let built = ExampleRig(scheme: scheme).build()
        let rest = built.rest
        let map = HumanoidMap.resolve(names: rest.paths, parents: rest.parents, positions: rest.worldTransforms().positions)
        for (bone, name) in built.truth {
            let found = map.bones[bone].map { AppleRig.name(fromPath: rest.paths[$0]) }
            #expect(found == name, "\(scheme.rawValue): \(bone.rawValue) should be \(name), found \(found ?? "nothing")")
        }
        #expect(map.spineChain.count == built.spineCount, "\(scheme.rawValue) spine")
        #expect(map.neckChain.count == built.neckCount, "\(scheme.rawValue) neck")
        #expect(map.missingRequired.isEmpty)
        #expect(map.warnings.isEmpty, "\(scheme.rawValue): \(map.warnings)")
        let mapped = Set(map.bones.values.map { AppleRig.name(fromPath: rest.paths[$0]) })
        for helper in built.helpers { #expect(!mapped.contains(helper), "\(helper) is a helper and should not be a bone") }
        let expected = ["apple": "Apple", "mixamo": "Mixamo", "unreal": "Unreal", "rigify": "Rigify", "vroid": "VRoid"][scheme.rawValue]
        #expect(map.scheme == expected)
    }

    /// A small skeleton with any names: hips, a spine of `spine` joints, a head, two arms and two legs.
    static func skeleton(spine: Int, names: (hips: String, spine: String, head: String, arm: [String], leg: [String], left: String, right: String)) -> (names: [String], parents: [Int], positions: [SIMD3<Float>]) {
        var list: [(String, Int, SIMD3<Float>)] = [(names.hips, -1, SIMD3(0, 1, 0))]
        var top = 0
        for k in 0..<spine { list.append(("\(names.spine)\(k + 1)", top, SIMD3(0, 1.1 + 0.1 * Float(k), 0))); top = list.count - 1 }
        list.append((names.head, top, SIMD3(0, 1.6, 0)))
        for (side, sign) in [(names.left, Float(1)), (names.right, -1)] {
            var parent = top
            for (k, part) in names.arm.enumerated() { list.append((side + part, parent, SIMD3(sign * (0.2 + 0.25 * Float(k)), 1.4, 0))); parent = list.count - 1 }
            parent = 0
            for (k, part) in names.leg.enumerated() { list.append((side + part, parent, SIMD3(sign * 0.1, 0.9 - 0.4 * Float(k), k == names.leg.count - 1 && names.leg.count > 3 ? 0.12 : 0))); parent = list.count - 1 }
        }
        return (list.map(\.0), list.map(\.1), list.map(\.2))
    }

    @Test func plainAndOddNames() {
        // Shoulder, elbow, wrist; hip, knee, ankle.
        let odd = Self.skeleton(spine: 2, names: ("Root", "Back", "Skull", ["Shoulder", "Elbow", "Wrist"], ["Hip", "Knee", "Ankle"], "Left", "Right"))
        let map = HumanoidMap.resolve(names: odd.names, parents: odd.parents, positions: odd.positions)
        #expect(map.bones[.leftUpperArm].map { odd.names[$0] } == "LeftShoulder")
        #expect(map.bones[.leftLowerArm].map { odd.names[$0] } == "LeftElbow")
        #expect(map.bones[.leftHand].map { odd.names[$0] } == "LeftWrist")
        #expect(map.bones[.rightUpperLeg].map { odd.names[$0] } == "RightHip")
        #expect(map.bones[.rightLowerLeg].map { odd.names[$0] } == "RightKnee")
        #expect(map.bones[.hips].map { odd.names[$0] } == "Root")           // found as the joint above both legs
        #expect(map.sources[.hips] == .shape)
        #expect(map.spineChain.map { odd.names[$0] } == ["Back1", "Back2"])
        #expect(map.bones[.head] == nil)                                     // "Skull" says nothing; the rest still moves
        #expect(map.canAnimate)

        // "Arm" twice and "Leg" twice: upper then lower.
        let twice = Self.skeleton(spine: 1, names: ("Hips", "Spine", "Head", ["Arm", "ArmLower", "Hand"], ["Leg", "LegLower", "Foot"], "L_", "R_"))
        let second = HumanoidMap.resolve(names: twice.names, parents: twice.parents, positions: twice.positions)
        #expect(second.bones[.leftUpperArm].map { twice.names[$0] } == "L_Arm")
        #expect(second.bones[.leftLowerArm].map { twice.names[$0] } == "L_ArmLower")
        #expect(second.bones[.rightUpperLeg].map { twice.names[$0] } == "R_Leg")
        #expect(second.bones[.rightLowerLeg].map { twice.names[$0] } == "R_LegLower")
        #expect(second.bones[.head].map { twice.names[$0] } == "Head")

        // Nothing recognisable: it says what is missing.
        let none = HumanoidMap.resolve(names: ["a", "b", "c"], parents: [-1, 0, 1])
        #expect(!none.canAnimate)
        #expect(none.missingRequired.count == HumanBone.required.count)
        #expect(none.warnings.count == 1)
    }

    @Test func aStatedMapAndAPersonsChoicesTakePrecedence() throws {
        let built = ExampleRig(scheme: .mixamo).build()
        let rest = built.rest
        let positions = rest.worldTransforms().positions
        func index(_ name: String) -> Int { rest.paths.firstIndex { AppleRig.name(fromPath: $0) == name }! }
        // A file that states its bones (as a VRM does) is believed over the names, even when it disagrees with them.
        let stated = ["hips": index("mixamorig_Spine"), "leftUpperArm": index("mixamorig_LeftShoulder"), "leftThumbIntermediate": index("mixamorig_LeftHandThumb2")]
        let map = HumanoidMap.resolve(names: rest.paths, parents: rest.parents, positions: positions, stated: stated)
        #expect(map.bones[.hips] == index("mixamorig_Spine"))
        #expect(map.sources[.hips] == .stated)
        #expect(map.bones[.leftUpperArm] == index("mixamorig_LeftShoulder"))
        #expect(map.bones[.leftThumbProximal] == index("mixamorig_LeftHandThumb2"))   // VRM 0.x's thumb naming
        #expect(map.bones[.rightUpperArm] == index("mixamorig_RightArm"))             // the rest still comes from names
        #expect(map.scheme == "VRM")

        // A person's choice beats both; null leaves a bone out on purpose; a joint that is not there is reported.
        var override = RigOverride()
        override.humanoid = ["hips": "mixamorig_Hips", "head": "NoSuchJoint"]
        override.humanoid["leftToes"] = .some(nil)
        let chosen = HumanoidMap.resolve(names: rest.paths, parents: rest.parents, positions: positions, stated: stated, override: override)
        #expect(chosen.bones[.hips] == index("mixamorig_Hips"))
        #expect(chosen.sources[.hips] == .chosen)
        #expect(chosen.bones[.leftToes] == nil)
        #expect(chosen.bones[.rightToes] != nil)
        #expect(chosen.warnings.contains { $0.contains("NoSuchJoint") })

        // The file round-trips, and an older or sparser file still reads.
        let data = try override.encoded()
        #expect(try JSONDecoder().decode(RigOverride.self, from: data) == override)
        #expect(try JSONDecoder().decode(RigOverride.self, from: Data("{}".utf8)).isEmpty)
        #expect(RigOverride.fileName(forModel: "Robot.usdz") == "Robot.usdz.trackosc.json")
    }

    @Test func swappedSidesAreNoticedAndCanBeSwappedBack() {
        let built = ExampleRig(scheme: .unreal).build()
        // The same skeleton with every _l called _r and the other way round.
        let renamed = built.rest.paths.map { path in
            path.split(separator: "/").map { part -> String in
                if part.hasSuffix("_l") { return part.dropLast(2) + "_r" }
                if part.hasSuffix("_r") { return part.dropLast(2) + "_l" }
                return String(part)
            }.joined(separator: "/")
        }
        let positions = built.rest.worldTransforms().positions
        let wrong = HumanoidMap.resolve(names: renamed, parents: built.rest.parents, positions: positions)
        #expect(wrong.warnings.contains { $0.contains("swapped") })
        var override = RigOverride()
        override.swapLeftRight = true
        let fixed = HumanoidMap.resolve(names: renamed, parents: built.rest.parents, positions: positions, override: override)
        // After the swap the bone called left is the joint on the figure's left (+X in the T-pose).
        #expect(positions[fixed.bones[.leftHand]!].x > 0.5)
        #expect(positions[fixed.bones[.rightFoot]!].x < 0)
    }
}

@Suite("Posing any rig")
struct RetargetTests {
    @Test func everyRigLandsItsJointsWhereApplesDoes() {
        let baselineRig = HumanoidRig(rest: RestPose.tPose())!
        var checked = 0
        for (poseName, live) in livePoses() {
            let baseline = bonePositions(baselineRig, solve(baselineRig, live))
            for scheme in ExampleRig.Scheme.allCases {
                for axes in ExampleRig.Axes.allCases {
                    for pose in ExampleRig.Pose.allCases {
                        for (units, zUp) in [(Float(1), false), (100, false), (100, true), (1, true)] {
                            let example = ExampleRig(scheme: scheme, pose: pose, axes: axes, unitsPerMetre: units, zUp: zUp)
                            let (candidate, _) = rig(example)
                            let result = solve(candidate, live)
                            let positions = bonePositions(candidate, result)
                            for bone in comparedBones {
                                guard let expected = baseline[bone], let actual = positions[bone] else { Issue.record("\(bone.rawValue) missing"); continue }
                                #expect(simd_length(actual - expected) < 0.02,
                                        "\(poseName), \(scheme.rawValue) \(pose.rawValue)-pose axes \(axes.rawValue) units \(units) zUp \(zUp): \(bone.rawValue) off by \(simd_length(actual - expected)) m")
                            }
                            // Head joint to lowest joint: rigs without a joint on the floor come out a couple of centimetres shorter.
                            #expect(abs(candidate.restHeight - baselineRig.restHeight) < 0.03, "\(scheme.rawValue) rest height \(candidate.restHeight)")
                            checked += 1
                        }
                    }
                }
            }
        }
        #expect(checked == 3 * 5 * 3 * 2 * 4)
    }

    @Test func theLivePoseIsReachedNotJustMatched() {
        // Bone lengths are the model's own, so compare directions with the live body's.
        let (candidate, _) = rig(ExampleRig(scheme: .vroid, pose: .a, axes: .random))
        for (name, live) in livePoses() {
            let result = solve(candidate, live)
            let positions = solvedPositions(candidate.rest, result)
            func bone(_ a: HumanBone, _ b: HumanBone) -> SIMD3<Float> { simd_normalize(positions[candidate.map.bones[b]!] - positions[candidate.map.bones[a]!]) }
            func liveDirection(_ a: Int, _ b: Int) -> SIMD3<Float> { simd_normalize(live.joints[b] - live.joints[a]) }
            #expect(simd_dot(bone(.leftUpperArm, .leftLowerArm), liveDirection(Body3D.leftShoulder, Body3D.leftElbow)) > 0.999, "\(name) left upper arm")
            #expect(simd_dot(bone(.leftLowerArm, .leftHand), liveDirection(Body3D.leftElbow, Body3D.leftWrist)) > 0.999, "\(name) left forearm")
            #expect(simd_dot(bone(.rightLowerArm, .rightHand), liveDirection(Body3D.rightElbow, Body3D.rightWrist)) > 0.999, "\(name) right forearm")
            #expect(simd_dot(bone(.leftUpperLeg, .leftLowerLeg), liveDirection(Body3D.leftHip, Body3D.leftKnee)) > 0.999, "\(name) left thigh")
            #expect(simd_dot(bone(.rightLowerLeg, .rightFoot), liveDirection(Body3D.rightKnee, Body3D.rightAnkle)) > 0.999, "\(name) right shin")
        }
    }

    @Test func turningRightRoundTakesTheArmsWithIt() {
        let (candidate, _) = rig(ExampleRig(scheme: .mixamo, pose: .a, axes: .y))
        let arms = livePoses()[1].live
        let front = bonePositions(candidate, solve(candidate, arms))
        var previousArm: simd_quatf?
        let armJoint = candidate.map.bones[.leftUpperArm]!, chest = candidate.map.spineChain.last!
        // All the way round in small steps, with the half turn itself in the sequence.
        for degrees in stride(from: Float(0), through: 360, by: 2) {
            let q = simd_quatf(angle: degrees * .pi / 180, axis: SIMD3<Float>(0, 1, 0))
            let result = solve(candidate, turned(arms, degrees: degrees))
            let positions = bonePositions(candidate, result)
            for bone in comparedBones {
                #expect(simd_length(positions[bone]! - q.act(front[bone]!)) < 0.02, "\(degrees)°: \(bone.rawValue)")
            }
            // The arm keeps its place on the chest: no flip as the body passes 180°.
            let relative = result.worldRotations[chest].inverse * result.worldRotations[armJoint]
            if let previousArm { #expect(abs(simd_dot(relative.vector, previousArm.vector)) > 0.999, "\(degrees)°: the arm turned on the chest") }
            previousArm = relative
        }
    }

    @Test func aBentElbowSetsTheUpperArmsTwist() {
        let (candidate, _) = rig(ExampleRig(scheme: .unreal, axes: .random))
        func hinge(_ live: Live3D) -> (rig: SIMD3<Float>, live: SIMD3<Float>) {
            let result = solve(candidate, live)
            let limb = candidate.limbs.first { $0.upper == candidate.map.bones[.leftUpperArm]! }!
            let turnedHinge = (result.worldRotations[limb.upper] * candidate.restRotations[limb.upper].inverse).act(limb.restHinge)
            let upper = simd_normalize(live.joints[Body3D.leftElbow] - live.joints[Body3D.leftShoulder]), lower = simd_normalize(live.joints[Body3D.leftWrist] - live.joints[Body3D.leftElbow])
            return (turnedHinge, simd_normalize(simd_cross(upper, lower)))
        }
        // Forearm forwards, upwards and backwards from a level upper arm: the elbow's hinge follows each time.
        for forearm in [SIMD3<Float>(0, 0, 0.26), SIMD3<Float>(0, 0.26, 0), SIMD3<Float>(0.1, 0.2, -0.14)] {
            var live = tPoseLive()
            live.joints[Body3D.leftWrist] = live.joints[Body3D.leftElbow] + forearm
            let (rigHinge, liveHinge) = hinge(live)
            #expect(simd_dot(rigHinge, liveHinge) > 0.995, "forearm \(forearm)")
        }
        // A straight arm asks for no twist at all: the upper arm stays as the rest pose has it.
        let straight = solve(candidate, tPoseLive())
        let arm = candidate.map.bones[.leftUpperArm]!
        #expect(abs(simd_dot(straight.localRotations[arm].vector, candidate.rest.localRotations[arm].vector)) > 0.999)
    }

    @Test func anySpineCountTurnsAndTwists() {
        for count in [0, 1, 3, 7] {
            let s = HumanoidMapTests.skeleton(spine: count, names: ("Hips", "Spine", "Head", ["UpperArm", "LowerArm", "Hand"], ["UpperLeg", "LowerLeg", "Foot", "Toes"], "Left", "Right"))
            // Rest: every joint unrotated, so local translations are the differences of the positions.
            let rest = RestPose(paths: s.names, parents: s.parents, localRotations: [simd_quatf](repeating: simd_quatf(angle: 0, axis: SIMD3(0, 1, 0)), count: s.names.count),
                                localTranslations: s.names.indices.map { s.parents[$0] < 0 ? s.positions[$0] : s.positions[$0] - s.positions[s.parents[$0]] })
            let candidate = HumanoidRig(rest: rest)!
            #expect(candidate.map.spineChain.count == count)
            // The live body: shoulders turned 40° on the hips.
            var live = tPoseLive()
            let twist = simd_quatf(angle: 40 * .pi / 180, axis: SIMD3<Float>(0, 1, 0))
            let pivot = live.joints[Body3D.centerShoulder]
            for joint in [Body3D.leftShoulder, Body3D.leftElbow, Body3D.leftWrist, Body3D.rightShoulder, Body3D.rightElbow, Body3D.rightWrist] {
                live.joints[joint] = pivot + twist.act(live.joints[joint] - pivot)
            }
            let result = solve(candidate, live)
            func yaw(_ joint: Int) -> Float {
                let x = result.worldRotations[joint].act(SIMD3<Float>(1, 0, 0))
                return atan2(-x.z, x.x) * 180 / .pi
            }
            let hips = candidate.map.bones[.hips]!
            if count == 0 {
                #expect(abs(yaw(hips) - 20) < 2, "no spine: the hips take the middle")
            } else {
                #expect(abs(yaw(hips)) < 1)
                var last: Float = 0
                for joint in candidate.map.spineChain { #expect(yaw(joint) >= last - 0.01); last = yaw(joint) }
                #expect(abs(last - 40) < 1, "\(count) spine joints: the top one faces with the shoulders")
            }
            // The arms point where the live arms point either way.
            let positions = solvedPositions(rest, result)
            let arm = simd_normalize(positions[candidate.map.bones[.leftLowerArm]!] - positions[candidate.map.bones[.leftUpperArm]!])
            #expect(simd_dot(arm, simd_normalize(live.joints[Body3D.leftElbow] - live.joints[Body3D.leftShoulder])) > 0.999)
        }
    }

    @Test func aRigWithNoHipsCannotBePosed() {
        let rest = RestPose(paths: ["a", "a/b"], parents: [-1, 0], localRotations: [simd_quatf](repeating: simd_quatf(angle: 0, axis: SIMD3(0, 1, 0)), count: 2), localTranslations: [.zero, SIMD3(0, 1, 0)])
        #expect(HumanoidRig(rest: rest) == nil)
        var solver = FKSolver()
        #expect(solver.solve(rest: rest, live: tPoseLive(), deltaTime: 1) == nil)
    }

    @Test func exampleFilesSayWhatTheyAre() {
        let text = ExampleRig(scheme: .rigify, pose: .a, axes: .y, unitsPerMetre: 100, zUp: true).usda(name: "Rigged")
        #expect(text.contains("metersPerUnit = 0.01"))
        #expect(text.contains("upAxis = \"Z\""))
        #expect(text.contains("DEF_spine/DEF_spine_001/DEF_spine_002/DEF_spine_003/DEF_shoulder_L/DEF_upper_arm_L"))
        #expect(text.contains("def SkelRoot \"Rigged\""))
        // The plain one is still the bundled file, to the byte.
        #expect(ExampleRig(scheme: .apple).build().rest.paths == RestPose.tPose().paths)
    }
}
