//
//  ExampleRig.swift
//  Costume3DCore
//
//  Blocky again, as other tools would have rigged it: the same figure
//  with the joint names of Mixamo, Unreal, Blender's Rigify or VRoid (as
//  they come out in a USD file, where a name cannot hold ":" or "."),
//  standing in a T-pose or an A-pose, with its bones' own axes turned any
//  way, in metres or centimetres, Y up or Z up. Each is a fixture for the
//  tests and a model to try in the app; none is anyone else's artwork.
//

import Foundation
import simd

public struct ExampleRig: Sendable {
    public enum Scheme: String, CaseIterable, Sendable { case apple, mixamo, unreal, rigify, vroid }
    public enum Pose: String, CaseIterable, Sendable { case t, a }
    public enum Axes: String, CaseIterable, Sendable {
        /// +X down each bone (Apple).
        case x
        /// +Y down each bone (Blender, Mixamo).
        case y
        /// Every joint turned its own arbitrary way.
        case random
    }

    public var scheme: Scheme
    public var pose = Pose.t
    public var axes = Axes.x
    /// File units per metre: 1, or 100 for centimetres.
    public var unitsPerMetre: Float = 1
    public var zUp = false

    public init(scheme: Scheme, pose: Pose = .t, axes: Axes = .x, unitsPerMetre: Float = 1, zUp: Bool = false) {
        self.scheme = scheme; self.pose = pose; self.axes = axes; self.unitsPerMetre = unitsPerMetre; self.zUp = zUp
    }

    public struct Built: Sendable {
        public var rest: RestPose
        /// Rest positions by joint name, in the file's units and axes (plus "head_top").
        public var positions: [String: SIMD3<Float>]
        public var blocks: [USDAWriter.Block]
        /// Which joint each bone should be found as.
        public var truth: [HumanBone: String]
        /// How many joints the spine and the neck should have.
        public var spineCount: Int
        public var neckCount: Int
        /// Joints that are there to be ignored (twist, IK, hair, ends).
        public var helpers: [String]
    }

    private struct Entry { var name: String; var parent: String?; var position: SIMD3<Float>; var bone: HumanBone?; var isHelper = false }

    /// A position between two of the bundled T-pose's joints.
    private static func between(_ a: String, _ b: String, _ t: Float) -> SIMD3<Float> {
        let p = RestPose.tPosePositions
        return p[a]! + (p[b]! - p[a]!) * t
    }

    private func entries() -> [Entry] {
        let p = RestPose.tPosePositions
        var out: [Entry] = []
        func add(_ name: String, _ parent: String?, _ position: SIMD3<Float>, _ bone: HumanBone? = nil, helper: Bool = false) {
            out.append(Entry(name: name, parent: parent, position: position, bone: bone, isHelper: helper))
        }
        func spineHeight(_ k: Int, of n: Int) -> SIMD3<Float> { Self.between("spine_1_joint", "spine_7_joint", n == 1 ? 1 : Float(k) / Float(n - 1)) }
        let headTop = p["head_joint"]! + SIMD3<Float>(0, 0.14, 0)
        let fingers: [(apple: String, title: String)] = [("Index", "Index"), ("Mid", "Middle"), ("Ring", "Ring"), ("Pinky", "Little")]

        switch scheme {
        case .apple:
            for joint in AppleRig.joints {
                add(joint.name, joint.parent, p[joint.name] ?? .zero)
            }
        case .mixamo:
            let m = "mixamorig_"
            add(m + "Hips", nil, p["hips_joint"]!, .hips)
            add(m + "Spine", m + "Hips", spineHeight(0, of: 3), .spine)
            add(m + "Spine1", m + "Spine", spineHeight(1, of: 3), .chest)
            add(m + "Spine2", m + "Spine1", spineHeight(2, of: 3), .upperChest)
            add(m + "Neck", m + "Spine2", p["neck_1_joint"]!, .neck)
            add(m + "Head", m + "Neck", p["head_joint"]!, .head)
            add(m + "HeadTop_End", m + "Head", headTop, helper: true)
            for (side, s) in [(BodySide.left, "left"), (.right, "right")] {
                let S = s.prefix(1).uppercased() + s.dropFirst()
                add(m + S + "Shoulder", m + "Spine2", p["\(s)_shoulder_1_joint"]!, HumanBone(side, "Shoulder"))
                add(m + S + "Arm", m + S + "Shoulder", p["\(s)_arm_joint"]!, HumanBone(side, "UpperArm"))
                add(m + S + "ForeArm", m + S + "Arm", p["\(s)_forearm_joint"]!, HumanBone(side, "LowerArm"))
                add(m + S + "Hand", m + S + "ForeArm", p["\(s)_hand_joint"]!, HumanBone(side, "Hand"))
                for (apple, title) in fingers {
                    let mixamo = title == "Little" ? "Pinky" : title
                    let segments = ["Proximal", "Intermediate", "Distal"]
                    for k in 1...3 {
                        add(m + S + "Hand\(mixamo)\(k)", k == 1 ? m + S + "Hand" : m + S + "Hand\(mixamo)\(k - 1)", p["\(s)_hand\(apple)_\(k)_joint"]!, HumanBone(side, title + segments[k - 1]))
                    }
                    add(m + S + "Hand\(mixamo)4", m + S + "Hand\(mixamo)3", p["\(s)_hand\(apple)End_joint"]!)
                }
                let thumb = [p["\(s)_handThumbStart_joint"]!, p["\(s)_handThumb_1_joint"]!, p["\(s)_handThumb_2_joint"]!, p["\(s)_handThumbEnd_joint"]!]
                for k in 1...4 {
                    add(m + S + "HandThumb\(k)", k == 1 ? m + S + "Hand" : m + S + "HandThumb\(k - 1)", thumb[k - 1], k <= 3 ? HumanBone(side, "Thumb" + ["Metacarpal", "Proximal", "Distal"][k - 1]) : nil)
                }
                add(m + S + "UpLeg", m + "Hips", p["\(s)_upLeg_joint"]!, HumanBone(side, "UpperLeg"))
                add(m + S + "Leg", m + S + "UpLeg", p["\(s)_leg_joint"]!, HumanBone(side, "LowerLeg"))
                add(m + S + "Foot", m + S + "Leg", p["\(s)_foot_joint"]!, HumanBone(side, "Foot"))
                add(m + S + "ToeBase", m + S + "Foot", p["\(s)_toes_joint"]!, HumanBone(side, "Toes"))
                add(m + S + "Toe_End", m + S + "ToeBase", p["\(s)_toesEnd_joint"]!, helper: true)
            }
        case .unreal:
            add("root", nil, .zero)
            add("pelvis", "root", p["hips_joint"]!, .hips)
            add("spine_01", "pelvis", spineHeight(0, of: 3), .spine)
            add("spine_02", "spine_01", spineHeight(1, of: 3), .chest)
            add("spine_03", "spine_02", spineHeight(2, of: 3), .upperChest)
            add("neck_01", "spine_03", p["neck_1_joint"]!, .neck)
            add("head", "neck_01", p["head_joint"]!, .head)
            for (side, s, l) in [(BodySide.left, "left", "l"), (.right, "right", "r")] {
                add("clavicle_\(l)", "spine_03", p["\(s)_shoulder_1_joint"]!, HumanBone(side, "Shoulder"))
                add("upperarm_\(l)", "clavicle_\(l)", p["\(s)_arm_joint"]!, HumanBone(side, "UpperArm"))
                add("upperarm_twist_01_\(l)", "upperarm_\(l)", Self.between("\(s)_arm_joint", "\(s)_forearm_joint", 0.5), helper: true)
                add("lowerarm_\(l)", "upperarm_\(l)", p["\(s)_forearm_joint"]!, HumanBone(side, "LowerArm"))
                add("hand_\(l)", "lowerarm_\(l)", p["\(s)_hand_joint"]!, HumanBone(side, "Hand"))
                for (apple, title) in fingers {
                    let unreal = title == "Little" ? "pinky" : title.lowercased()
                    let segments = ["Proximal", "Intermediate", "Distal"]
                    for k in 1...3 {
                        add("\(unreal)_0\(k)_\(l)", k == 1 ? "hand_\(l)" : "\(unreal)_0\(k - 1)_\(l)", p["\(s)_hand\(apple)_\(k)_joint"]!, HumanBone(side, title + segments[k - 1]))
                    }
                }
                let thumb = [p["\(s)_handThumbStart_joint"]!, p["\(s)_handThumb_1_joint"]!, p["\(s)_handThumb_2_joint"]!]
                for k in 1...3 { add("thumb_0\(k)_\(l)", k == 1 ? "hand_\(l)" : "thumb_0\(k - 1)_\(l)", thumb[k - 1], HumanBone(side, "Thumb" + ["Metacarpal", "Proximal", "Distal"][k - 1])) }
                add("thigh_\(l)", "pelvis", p["\(s)_upLeg_joint"]!, HumanBone(side, "UpperLeg"))
                add("calf_\(l)", "thigh_\(l)", p["\(s)_leg_joint"]!, HumanBone(side, "LowerLeg"))
                add("foot_\(l)", "calf_\(l)", p["\(s)_foot_joint"]!, HumanBone(side, "Foot"))
                add("ball_\(l)", "foot_\(l)", p["\(s)_toes_joint"]!, HumanBone(side, "Toes"))
                add("ik_foot_\(l)", "root", p["\(s)_foot_joint"]!, helper: true)
            }
        case .rigify:
            // The whole column is called "spine": hips, three spine joints (the last bears the arms), two of neck, and the head.
            let column: [(SIMD3<Float>, HumanBone?)] = [(p["hips_joint"]!, .hips), (spineHeight(0, of: 3), .spine), (spineHeight(1, of: 3), .chest), (spineHeight(2, of: 3), .upperChest),
                                                      (p["neck_1_joint"]!, .neck), (p["neck_3_joint"]!, nil), (p["head_joint"]!, .head)]
            for (k, (position, bone)) in column.enumerated() {
                add(k == 0 ? "DEF_spine" : String(format: "DEF_spine_%03d", k), k == 0 ? nil : (k == 1 ? "DEF_spine" : String(format: "DEF_spine_%03d", k - 1)), position, bone)
            }
            for (side, s, L) in [(BodySide.left, "left", "L"), (.right, "right", "R")] {
                add("DEF_shoulder_\(L)", "DEF_spine_003", p["\(s)_shoulder_1_joint"]!, HumanBone(side, "Shoulder"))
                add("DEF_upper_arm_\(L)", "DEF_shoulder_\(L)", p["\(s)_arm_joint"]!, HumanBone(side, "UpperArm"))
                add("DEF_upper_arm_\(L)_001", "DEF_upper_arm_\(L)", Self.between("\(s)_arm_joint", "\(s)_forearm_joint", 0.5))
                add("DEF_forearm_\(L)", "DEF_upper_arm_\(L)_001", p["\(s)_forearm_joint"]!, HumanBone(side, "LowerArm"))
                add("DEF_forearm_\(L)_001", "DEF_forearm_\(L)", Self.between("\(s)_forearm_joint", "\(s)_hand_joint", 0.5))
                add("DEF_hand_\(L)", "DEF_forearm_\(L)_001", p["\(s)_hand_joint"]!, HumanBone(side, "Hand"))
                for (apple, title) in fingers {
                    let rigify = title == "Little" ? "pinky" : title.lowercased()
                    let segments = ["Proximal", "Intermediate", "Distal"]
                    for k in 1...3 {
                        add("DEF_f_\(rigify)_0\(k)_\(L)", k == 1 ? "DEF_hand_\(L)" : "DEF_f_\(rigify)_0\(k - 1)_\(L)", p["\(s)_hand\(apple)_\(k)_joint"]!, HumanBone(side, title + segments[k - 1]))
                    }
                }
                let thumb = [p["\(s)_handThumbStart_joint"]!, p["\(s)_handThumb_1_joint"]!, p["\(s)_handThumb_2_joint"]!]
                for k in 1...3 { add("DEF_thumb_0\(k)_\(L)", k == 1 ? "DEF_hand_\(L)" : "DEF_thumb_0\(k - 1)_\(L)", thumb[k - 1], HumanBone(side, "Thumb" + ["Metacarpal", "Proximal", "Distal"][k - 1])) }
                add("DEF_thigh_\(L)", "DEF_spine", p["\(s)_upLeg_joint"]!, HumanBone(side, "UpperLeg"))
                add("DEF_thigh_\(L)_001", "DEF_thigh_\(L)", Self.between("\(s)_upLeg_joint", "\(s)_leg_joint", 0.5))
                add("DEF_shin_\(L)", "DEF_thigh_\(L)_001", p["\(s)_leg_joint"]!, HumanBone(side, "LowerLeg"))
                add("DEF_shin_\(L)_001", "DEF_shin_\(L)", Self.between("\(s)_leg_joint", "\(s)_foot_joint", 0.5))
                add("DEF_foot_\(L)", "DEF_shin_\(L)_001", p["\(s)_foot_joint"]!, HumanBone(side, "Foot"))
                add("DEF_toe_\(L)", "DEF_foot_\(L)", p["\(s)_toes_joint"]!, HumanBone(side, "Toes"))
            }
        case .vroid:
            let b = "J_Bip_"
            add("Root", nil, .zero)
            add(b + "C_Hips", "Root", p["hips_joint"]!, .hips)
            add(b + "C_Spine", b + "C_Hips", spineHeight(0, of: 3), .spine)
            add(b + "C_Chest", b + "C_Spine", spineHeight(1, of: 3), .chest)
            add(b + "C_UpperChest", b + "C_Chest", spineHeight(2, of: 3), .upperChest)
            add(b + "C_Neck", b + "C_UpperChest", p["neck_1_joint"]!, .neck)
            add(b + "C_Head", b + "C_Neck", p["head_joint"]!, .head)
            add("J_Sec_Hair1_01", b + "C_Head", headTop, helper: true)
            add("J_Sec_Hair2_01", "J_Sec_Hair1_01", headTop + SIMD3<Float>(0, -0.1, -0.1), helper: true)
            for (side, s, L) in [(BodySide.left, "left", "L"), (.right, "right", "R")] {
                add("J_Adj_\(L)_FaceEye", b + "C_Head", p["\(s)_eye_joint"]!, HumanBone(side, "Eye"))
                add(b + "\(L)_Shoulder", b + "C_UpperChest", p["\(s)_shoulder_1_joint"]!, HumanBone(side, "Shoulder"))
                add(b + "\(L)_UpperArm", b + "\(L)_Shoulder", p["\(s)_arm_joint"]!, HumanBone(side, "UpperArm"))
                add(b + "\(L)_LowerArm", b + "\(L)_UpperArm", p["\(s)_forearm_joint"]!, HumanBone(side, "LowerArm"))
                add(b + "\(L)_Hand", b + "\(L)_LowerArm", p["\(s)_hand_joint"]!, HumanBone(side, "Hand"))
                for (apple, title) in fingers {
                    let segments = ["Proximal", "Intermediate", "Distal"]
                    for k in 1...3 {
                        add(b + "\(L)_\(title)\(k)", k == 1 ? b + "\(L)_Hand" : b + "\(L)_\(title)\(k - 1)", p["\(s)_hand\(apple)_\(k)_joint"]!, HumanBone(side, title + segments[k - 1]))
                    }
                }
                let thumb = [p["\(s)_handThumbStart_joint"]!, p["\(s)_handThumb_1_joint"]!, p["\(s)_handThumb_2_joint"]!]
                for k in 1...3 { add(b + "\(L)_Thumb\(k)", k == 1 ? b + "\(L)_Hand" : b + "\(L)_Thumb\(k - 1)", thumb[k - 1], HumanBone(side, "Thumb" + ["Metacarpal", "Proximal", "Distal"][k - 1])) }
                add(b + "\(L)_UpperLeg", b + "C_Hips", p["\(s)_upLeg_joint"]!, HumanBone(side, "UpperLeg"))
                add(b + "\(L)_LowerLeg", b + "\(L)_UpperLeg", p["\(s)_leg_joint"]!, HumanBone(side, "LowerLeg"))
                add(b + "\(L)_Foot", b + "\(L)_LowerLeg", p["\(s)_foot_joint"]!, HumanBone(side, "Foot"))
                add(b + "\(L)_ToeBase", b + "\(L)_Foot", p["\(s)_toes_joint"]!, HumanBone(side, "Toes"))
            }
        }
        return out
    }

    public func build() -> Built {
        var list = entries()
        let index = Dictionary(uniqueKeysWithValues: list.enumerated().map { ($1.name, $0) })
        var truth: [HumanBone: String] = [:]
        if scheme == .apple {
            let apple: [(HumanBone, String)] = [(.hips, "hips_joint"), (.head, "head_joint"), (.jaw, "jaw_joint"), (.spine, "spine_1_joint"), (.chest, "spine_4_joint"), (.upperChest, "spine_7_joint"), (.neck, "neck_1_joint")]
            for (bone, name) in apple { truth[bone] = name }
            for side in BodySide.allCases {
                let s = side.rawValue
                for (part, name) in [("Shoulder", "shoulder_1"), ("UpperArm", "arm"), ("LowerArm", "forearm"), ("Hand", "hand"), ("UpperLeg", "upLeg"), ("LowerLeg", "leg"), ("Foot", "foot"), ("Toes", "toes"), ("Eye", "eye")] {
                    truth[HumanBone(side, part)!] = "\(s)_\(name)_joint"
                }
                for (apple, title) in [("Index", "Index"), ("Mid", "Middle"), ("Ring", "Ring"), ("Pinky", "Little")] {
                    for (k, segment) in ["Proximal", "Intermediate", "Distal"].enumerated() { truth[HumanBone(side, title + segment)!] = "\(s)_hand\(apple)_\(k + 1)_joint" }
                }
                truth[HumanBone(side, "ThumbMetacarpal")!] = "\(s)_handThumbStart_joint"
                truth[HumanBone(side, "ThumbProximal")!] = "\(s)_handThumb_1_joint"
                truth[HumanBone(side, "ThumbDistal")!] = "\(s)_handThumb_2_joint"
            }
        } else {
            for entry in list { if let bone = entry.bone { truth[bone] = entry.name } }
        }

        // The A-pose: each arm swung 45° down about its shoulder.
        if pose == .a {
            for side in BodySide.allCases {
                guard let armName = truth[HumanBone(side, "UpperArm")!], let arm = index[armName] else { continue }
                let pivot = list[arm].position
                let turn = simd_quatf(angle: (side == .left ? -1 : 1) * .pi / 4, axis: SIMD3<Float>(0, 0, 1))
                func isUnder(_ i: Int) -> Bool {
                    var current: Int? = i
                    while let c = current { if c == arm { return true }; current = list[c].parent.flatMap { index[$0] } }
                    return false
                }
                for i in list.indices where isUnder(i) { list[i].position = pivot + turn.act(list[i].position - pivot) }
            }
        }
        var headTop = (truth[.head].flatMap { index[$0] }.map { list[$0].position } ?? SIMD3<Float>(0, 1.55, 0)) + SIMD3<Float>(0, 0.24, 0)
        // Into the file's own units and axes.
        let toZUp = simd_quatf(angle: .pi / 2, axis: SIMD3<Float>(1, 0, 0))
        func filed(_ v: SIMD3<Float>) -> SIMD3<Float> { (zUp ? toZUp.act(v) : v) * unitsPerMetre }
        for i in list.indices { list[i].position = filed(list[i].position) }
        headTop = filed(headTop)

        // Frames: +X towards the first child, then turned as asked.
        let parents = list.map { $0.parent.flatMap { index[$0] } ?? -1 }
        var firstChild = [Int](repeating: -1, count: list.count)
        for (i, parent) in parents.enumerated() where parent >= 0 && firstChild[parent] < 0 && !list[i].isHelper { firstChild[parent] = i }
        var generator = SystemRandomSource(seed: 0x5EED)
        var worldRotations: [simd_quatf] = []
        for i in list.indices {
            var axis = SIMD3<Float>(0, 1, 0)
            if firstChild[i] >= 0, simd_length(list[firstChild[i]].position - list[i].position) > 1e-5 {
                axis = simd_normalize(list[firstChild[i]].position - list[i].position)
            } else if parents[i] >= 0 {
                axis = worldRotations[parents[i]].act(SIMD3<Float>(1, 0, 0))
            }
            var frame = RestPose.frame(x: axis, hint: zUp ? SIMD3<Float>(0, -1, 0) : SIMD3<Float>(0, 0, 1))
            switch axes {
            case .x: break
            case .y: frame = frame * simd_quatf(angle: -.pi / 2, axis: SIMD3<Float>(0, 0, 1))   // local +Y lands where +X was
            case .random:
                let turn = simd_quatf(angle: generator.next() * 2 * .pi, axis: simd_normalize(SIMD3<Float>(generator.next() - 0.5, generator.next() - 0.5, generator.next() - 0.5) + SIMD3<Float>(0.01, 0, 0)))
                frame = frame * turn
            }
            worldRotations.append(frame)
        }
        var localRotations: [simd_quatf] = [], localTranslations: [SIMD3<Float>] = [], paths: [String] = []
        for i in list.indices {
            let parent = parents[i]
            if parent < 0 {
                localRotations.append(worldRotations[i])
                localTranslations.append(list[i].position)
                paths.append(list[i].name)
            } else {
                localRotations.append(worldRotations[parent].inverse * worldRotations[i])
                localTranslations.append(worldRotations[parent].inverse.act(list[i].position - list[parent].position))
                paths.append(paths[parent] + "/" + list[i].name)
            }
        }
        let rest = RestPose(paths: paths, parents: parents, localRotations: localRotations, localTranslations: localTranslations)
        var positions = Dictionary(uniqueKeysWithValues: list.map { ($0.name, $0.position) })
        positions["head_top"] = headTop

        // The same blocks as Blocky, on this rig's names.
        func name(_ bone: HumanBone) -> String? { truth[bone] }
        let skin = SIMD3<Float>(0.93, 0.78, 0.62), shirt = SIMD3<Float>(0.95, 0.55, 0.25), trousers = SIMD3<Float>(0.25, 0.28, 0.45), shoe = SIMD3<Float>(0.15, 0.15, 0.17)
        var blocks: [USDAWriter.Block] = []
        func block(_ from: HumanBone, _ to: String?, _ thickness: Float, _ colour: SIMD3<Float>) {
            guard let a = name(from), let to else { return }
            blocks.append(USDAWriter.Block(joint: a, toJoint: to, thickness: thickness, colour: colour))
        }
        block(.hips, name(.upperChest) ?? name(.chest) ?? name(.spine), 0.30, shirt)
        block(.neck, name(.head), 0.10, skin)
        block(.head, "head_top", 0.22, skin)
        for side in BodySide.allCases {
            block(HumanBone(side, "UpperArm")!, name(HumanBone(side, "LowerArm")!), 0.10, shirt)
            block(HumanBone(side, "LowerArm")!, name(HumanBone(side, "Hand")!), 0.085, skin)
            block(HumanBone(side, "Hand")!, name(HumanBone(side, "MiddleDistal")!), 0.07, skin)
            block(HumanBone(side, "UpperLeg")!, name(HumanBone(side, "LowerLeg")!), 0.14, trousers)
            block(HumanBone(side, "LowerLeg")!, name(HumanBone(side, "Foot")!), 0.11, trousers)
            block(HumanBone(side, "Foot")!, name(HumanBone(side, "Toes")!), 0.09, shoe)
        }
        let spineCount: Int, neckCount: Int
        switch scheme {
        case .apple: spineCount = 7; neckCount = 4
        case .rigify: spineCount = 3; neckCount = 2
        default: spineCount = 3; neckCount = 1
        }
        return Built(rest: rest, positions: positions, blocks: blocks, truth: truth, spineCount: spineCount, neckCount: neckCount, helpers: list.filter(\.isHelper).map(\.name))
    }

    /// The rig as a USD text file.
    public func usda(name: String = "Blocky") -> String {
        let built = build()
        return USDAWriter.write(name: name, rest: built.rest, positions: built.positions, blocks: built.blocks, metersPerUnit: 1 / unitsPerMetre, upAxis: zUp ? "Z" : "Y")
    }
}

/// A small repeatable source of numbers in 0..<1 (the same rig every time).
struct SystemRandomSource {
    private var state: UInt64
    init(seed: UInt64) { state = seed }
    mutating func next() -> Float {
        state &+= 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        z ^= z >> 31
        return Float(z >> 40) / Float(1 << 24)
    }
}
