//
//  HumanoidMap.swift
//  Costume3DCore
//
//  Which joint of a model is which bone of a body. Limbs, hands and the
//  head are found by what their names say; the trunk is found by shape:
//  the hips are the joint above both legs, the spine runs from there up
//  to the joint both arms hang from, and the neck from there to the head.
//  So a rig may have one spine bone or seven, and may call them anything
//  (Blender's Rigify names the whole column "spine", "spine.001" …).
//  A VRM file's own bone map, and then a person's own choices, take
//  precedence over the names.
//

import Foundation
import simd

/// Choices a person made for one model, kept in a small file beside it.
public struct RigOverride: Codable, Sendable, Equatable {
    public var version = 1
    /// Bone name → joint name (the last path component, or a whole path where names repeat). `null` leaves the bone unmapped on purpose.
    public var humanoid: [String: String?] = [:]
    public var swapLeftRight = false

    public init() {}

    public var isEmpty: Bool { humanoid.isEmpty && !swapLeftRight }

    public static func fileName(forModel name: String) -> String { name + ".trackosc.json" }

    public func encoded() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(self)
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        version = try container.decodeIfPresent(Int.self, forKey: .version) ?? 1
        humanoid = try container.decodeIfPresent([String: String?].self, forKey: .humanoid) ?? [:]
        swapLeftRight = try container.decodeIfPresent(Bool.self, forKey: .swapLeftRight) ?? false
    }
}

public struct HumanoidMap: Sendable, Equatable {
    public enum Source: String, Sendable, Equatable {
        /// Chosen by hand (the override file).
        case chosen
        /// Stated by the file itself (a VRM's humanoid map).
        case stated
        /// Read from the joint's name.
        case name
        /// Worked out from the skeleton's shape.
        case shape
    }

    public var bones: [HumanBone: Int] = [:]
    public var sources: [HumanBone: Source] = [:]
    /// The joints between the hips and the joint the arms hang from, bottom to top (the last one bears the arms).
    public var spineChain: [Int] = []
    /// The joints between that one and the head.
    public var neckChain: [Int] = []
    /// What the names look like: "Mixamo", "Unreal", "Rigify", "VRoid", "Apple", "VRM", or "plain names".
    public var scheme = "plain names"
    public var warnings: [String] = []

    public init() {}

    public var missingRequired: [HumanBone] { HumanBone.required.filter { bones[$0] == nil } }
    public var canAnimate: Bool { missingRequired.isEmpty }

    /// Work out the map.
    /// - Parameters:
    ///   - names: joint names or paths, parents before children.
    ///   - parents: each joint's parent index, −1 for a root.
    ///   - positions: rest positions in a space with the model upright, for the left/right check (optional).
    ///   - stated: a map the file gives (VRM), bone name → joint index.
    ///   - override: a person's choices.
    public static func resolve(names: [String], parents: [Int], positions: [SIMD3<Float>]? = nil, stated: [String: Int] = [:], override: RigOverride? = nil) -> HumanoidMap {
        var map = HumanoidMap()
        let count = names.count
        guard count > 0, parents.count == count else { return map }
        let parsed = names.map(JointNameParser.parse)
        var depth = [Int](repeating: 0, count: count)
        var children = [[Int]](repeating: [], count: count)
        for i in 0..<count where parents[i] >= 0 && parents[i] < count {
            depth[i] = depth[parents[i]] + 1
            children[parents[i]].append(i)
        }
        func ancestors(_ i: Int) -> [Int] {   // nearest first, not including i
            var out: [Int] = [], current = parents[i]
            while current >= 0 { out.append(current); current = parents[current] }
            return out
        }
        func isAncestor(_ a: Int, of b: Int) -> Bool { ancestors(b).contains(a) }
        func lowestCommonAncestor(_ a: Int, _ b: Int) -> Int? {
            let up = Set([a] + ancestors(a))
            return ([b] + ancestors(b)).first { up.contains($0) }
        }
        func path(from top: Int, to bottom: Int) -> [Int] {   // joints strictly below `top` down to and including `bottom`
            var out: [Int] = [], current = bottom
            while current >= 0, current != top { out.append(current); current = parents[current] }
            return current == top ? out.reversed() : []
        }
        func set(_ bone: HumanBone, _ joint: Int?, _ source: Source) {
            guard let joint, map.bones[bone] == nil else { return }
            map.bones[bone] = joint
            map.sources[bone] = source
        }
        func candidates(_ parts: [ParsedJointName.Part], side: BodySide?) -> [Int] {
            (0..<count).filter { !parsed[$0].isHelper && parsed[$0].side == side && parsed[$0].part.map(parts.contains) == true }.sorted { depth[$0] < depth[$1] }
        }

        // What a person chose, then what the file states.
        var blocked: Set<HumanBone> = []
        if let override {
            for (key, value) in override.humanoid {
                guard let bone = HumanBone(rawValue: key) else { continue }
                guard let value else { blocked.insert(bone); continue }
                let joint = names.firstIndex(of: value) ?? names.firstIndex { JointNameParser.parse($0).leaf == value || $0.hasSuffix("/" + value) }
                if let joint { set(bone, joint, .chosen) } else { map.warnings.append("The joint \u{201C}\(value)\u{201D} chosen for \(bone.label.lowercased()) is not in this model.") }
            }
        }
        for (key, joint) in stated {
            guard let bone = HumanBone(rawValue: key) ?? HumanBone.fromVRM0(key), !blocked.contains(bone), joint >= 0, joint < count else { continue }
            set(bone, joint, .stated)
        }
        let hasStated = !stated.isEmpty

        // Limbs by name, each bone the shallowest joint of its kind that sits above the next one down.
        for side in BodySide.allCases {
            func limb(upper: ParsedJointName.Part, lower: ParsedJointName.Part, either: ParsedJointName.Part, end: ParsedJointName.Part,
                      upperBone: HumanBone, lowerBone: HumanBone, endBone: HumanBone) {
                let endJoint = map.bones[endBone] ?? candidates([end], side: side).first
                func above(_ joints: [Int], _ below: Int?) -> [Int] { below.map { b in joints.filter { isAncestor($0, of: b) } } ?? joints }
                var lowerJoint = map.bones[lowerBone] ?? above(candidates([lower], side: side), endJoint).first
                var upperJoint = map.bones[upperBone] ?? above(candidates([upper], side: side), lowerJoint ?? endJoint).first
                // "Arm" and "Leg" on their own mean the upper bone in some rigs and the lower in others.
                let loose = above(candidates([either], side: side), endJoint)
                if upperJoint == nil, let first = loose.first(where: { joint in lowerJoint.map { isAncestor(joint, of: $0) } ?? true }) { upperJoint = first }
                if lowerJoint == nil, let upperJoint, let next = loose.first(where: { isAncestor(upperJoint, of: $0) }) { lowerJoint = next }
                if !blocked.contains(endBone) { set(endBone, endJoint, .name) }
                if !blocked.contains(lowerBone) { set(lowerBone, lowerJoint, .name) }
                if !blocked.contains(upperBone) { set(upperBone, upperJoint, .name) }
            }
            limb(upper: .upperArm, lower: .lowerArm, either: .arm, end: .hand,
                 upperBone: HumanBone(side, "UpperArm")!, lowerBone: HumanBone(side, "LowerArm")!, endBone: HumanBone(side, "Hand")!)
            limb(upper: .upperLeg, lower: .lowerLeg, either: .leg, end: .foot,
                 upperBone: HumanBone(side, "UpperLeg")!, lowerBone: HumanBone(side, "LowerLeg")!, endBone: HumanBone(side, "Foot")!)

            let upperArm = HumanBone(side, "UpperArm")!, lowerArm = HumanBone(side, "LowerArm")!, shoulder = HumanBone(side, "Shoulder")!
            let shoulders = candidates([.shoulder], side: side)
            if map.bones[upperArm] == nil, let lower = map.bones[lowerArm], let named = shoulders.last(where: { isAncestor($0, of: lower) }), !blocked.contains(upperArm) {
                // Rigs named shoulder, elbow, wrist: the "shoulder" is the upper arm.
                set(upperArm, named, .shape)
            } else if let upper = map.bones[upperArm], !blocked.contains(shoulder) {
                set(shoulder, shoulders.last { isAncestor($0, of: upper) }, .name)
            }
            if let foot = map.bones[HumanBone(side, "Foot")!], !blocked.contains(HumanBone(side, "Toes")!) {
                set(HumanBone(side, "Toes")!, candidates([.toes], side: side).first { isAncestor(foot, of: $0) }, .name)
            }
        }

        // The trunk by shape.
        let leftLeg = map.bones[.leftUpperLeg], rightLeg = map.bones[.rightUpperLeg]
        let namedHips = candidates([.hips], side: nil)
        if !blocked.contains(.hips) {
            if let l = leftLeg, let r = rightLeg, let fork = lowestCommonAncestor(l, r) {
                // The joint called hips if it is at or above the fork, else the fork itself.
                let named = namedHips.last { $0 == fork || isAncestor($0, of: fork) }
                set(.hips, named ?? fork, named == nil ? .shape : .name)
            } else {
                set(.hips, namedHips.first, .name)
            }
        }
        if let hips = map.bones[.hips] {
            let leftArm = map.bones[.leftShoulder] ?? map.bones[.leftUpperArm], rightArm = map.bones[.rightShoulder] ?? map.bones[.rightUpperArm]
            var armsRoot = hips
            if let l = leftArm, let r = rightArm, let fork = lowestCommonAncestor(l, r), fork == hips || isAncestor(hips, of: fork) { armsRoot = fork }
            map.spineChain = path(from: hips, to: armsRoot).filter { !parsed[$0].isHelper || $0 == armsRoot }

            // The head: named, or the top of the column that carries on above the arms.
            var head = map.bones[.head]
            if head == nil, !blocked.contains(.head) {
                head = candidates([.head], side: nil).first { isAncestor(armsRoot, of: $0) }
                if let head { set(.head, head, .name) }
            }
            if head == nil, !blocked.contains(.head) {
                var current = armsRoot
                var climbed: [Int] = []
                while true {
                    let upward = children[current].filter { child in
                        guard !parsed[child].isHelper, parsed[child].side == nil else { return false }
                        guard let part = parsed[child].part, [.trunk, .neck, .head].contains(part) else { return false }
                        return ![leftArm, rightArm].compactMap({ $0 }).contains { $0 == child || isAncestor(child, of: $0) }
                    }
                    guard upward.count == 1 else { break }
                    current = upward[0]
                    climbed.append(current)
                }
                if let top = climbed.last { set(.head, top, .shape); head = top }
            }
            if let head, head != armsRoot {
                map.neckChain = path(from: armsRoot, to: head).dropLast().filter { !parsed[$0].isHelper }
            }
            // The named trunk bones, for whoever wants them one at a time.
            let spine = map.spineChain
            if !blocked.contains(.spine) { set(.spine, spine.first, .shape) }
            if spine.count == 2, !blocked.contains(.chest) { set(.chest, spine[1], .shape) }
            if spine.count >= 3 {
                if !blocked.contains(.chest) { set(.chest, spine[spine.count / 2], .shape) }
                if !blocked.contains(.upperChest) { set(.upperChest, spine[spine.count - 1], .shape) }
            }
            if !blocked.contains(.neck) { set(.neck, map.neckChain.first, .shape) }
        }

        // Face and fingers by name.
        if let head = map.bones[.head] {
            if !blocked.contains(.jaw) { set(.jaw, candidates([.jaw], side: nil).first { isAncestor(head, of: $0) }, .name) }
            for side in BodySide.allCases {
                let eye = HumanBone(side, "Eye")!
                if !blocked.contains(eye) { set(eye, candidates([.eye], side: side).first { isAncestor(head, of: $0) }, .name) }
            }
        }
        for side in BodySide.allCases {
            guard let hand = map.bones[HumanBone(side, "Hand")!] else { continue }
            for finger in ParsedJointName.Finger.allCases {
                var chain = (0..<count).filter { joint in
                    guard !parsed[joint].isHelper, parsed[joint].part == .finger(finger), isAncestor(hand, of: joint) else { return false }
                    return parsed[joint].side == side || parsed[joint].side == nil
                }.sorted { depth[$0] < depth[$1] }
                // A fourth joint at the end is the fingertip; one at the start is inside the palm.
                if chain.count >= 4, let last = chain.last, children[last].isEmpty { chain.removeLast() }
                while chain.count > 3 { chain.removeFirst() }
                let title = finger.rawValue.prefix(1).uppercased() + finger.rawValue.dropFirst()
                let segments = finger == .thumb ? (chain.count == 2 ? ["Proximal", "Distal"] : ["Metacarpal", "Proximal", "Distal"]) : ["Proximal", "Intermediate", "Distal"]
                for (joint, segment) in zip(chain, segments) {
                    guard let bone = HumanBone(side, title + segment), !blocked.contains(bone) else { continue }
                    set(bone, joint, .name)
                }
            }
        }

        if override?.swapLeftRight == true {
            var swapped: [HumanBone: Int] = [:], swappedSources: [HumanBone: Source] = [:]
            for (bone, joint) in map.bones { swapped[bone.mirrored] = joint; swappedSources[bone.mirrored] = map.sources[bone] }
            map.bones = swapped
            map.sources = swappedSources
        }

        // What the names look like.
        if hasStated {
            map.scheme = "VRM"
        } else {
            var votes: [String: Int] = [:]
            for joint in map.bones.values { if let hint = parsed[joint].schemeHint { votes[hint, default: 0] += 1 } }
            if let best = votes.max(by: { $0.value < $1.value }), best.value >= 3 { map.scheme = best.key }
        }

        // Is the model's left on its left? Up × forward (ankle to toes) points to the character's left.
        if let positions, positions.count == count, let hips = map.bones[.hips], let l = map.bones[.leftUpperArm], let r = map.bones[.rightUpperArm] {
            let top = map.spineChain.last ?? map.bones[.head] ?? hips
            let up = positions[top] - positions[hips]
            var forward = SIMD3<Float>.zero
            for side in BodySide.allCases {
                if let foot = map.bones[HumanBone(side, "Foot")!], let toes = map.bones[HumanBone(side, "Toes")!] { forward += positions[toes] - positions[foot] }
            }
            let left = simd_cross(up, forward)
            if simd_length(left) > 1e-6, simd_dot(positions[l] - positions[r], left) < 0 {
                map.warnings.append("Left and right look swapped: the joints named left are on the model's right. Use Swap Left and Right if it moves the wrong arm.")
            }
        }
        if !map.missingRequired.isEmpty {
            map.warnings.append("Not found: " + map.missingRequired.map { $0.label.lowercased() }.joined(separator: ", ") + ". Choose them in the table to make the model move.")
        }
        return map
    }
}
