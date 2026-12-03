//
//  DrawnCharacter.swift
//  CostumeCore
//
//  A Meta Animated Drawings character ready to wear: the drawing as a
//  premultiplied texture cut out by its mask, a mesh over it, and every
//  vertex bound to the bones of the sixteen-joint skeleton. The rig maps
//  the tracked person's seventeen joints onto those sixteen and bends the
//  mesh; the drawing keeps its own proportions unless asked to take the
//  wearer's.
//

import CoreGraphics
import Foundation

public struct DrawnCharacter: @unchecked Sendable {
    public struct Bone: Sendable, Equatable {
        public var parent: ADJoint
        public var child: ADJoint
        public var group: BodyGroup
    }

    public let id: UUID
    public var name: String
    public var config: ADCharacterConfig
    /// The drawing, premultiplied, transparent outside the mask.
    public var texture: CGImage
    public var mesh: CharacterMesh
    public var binding: SkinBinding
    public var bones: [Bone]
    /// How many triangles each body group owns, in drawing order.
    public var groupTriangles: [Int]
    public var restBones: [BoneSegment]
    public var rest: [ADJoint: CGPoint]
    public var warnings: [String]

    public var restTorso: CGFloat {
        guard let hip = rest[.hip], let torso = rest[.torso] else { return 1 }
        return max(4, hypot(hip.x - torso.x, hip.y - torso.y))
    }

    public var restShoulderWidth: CGFloat {
        guard let l = rest[.left_shoulder], let r = rest[.right_shoulder] else { return 1 }
        return max(2, hypot(l.x - r.x, l.y - r.y))
    }

    public var summary: String {
        "Animated Drawings character: \(config.width) \u{00D7} \(config.height) pixels, \(mesh.vertices.count) mesh points, \(bones.count) bones"
    }

    static func group(of joint: ADJoint) -> BodyGroup {
        switch joint {
        case .neck: .head
        case .left_elbow, .left_hand: .leftArm
        case .right_elbow, .right_hand: .rightArm
        case .left_knee, .left_foot: .leftLeg
        case .right_knee, .right_foot: .rightLeg
        default: .torso
        }
    }

    public static func build(name: String, source: CharacterSource, divisions: Int = 48) throws -> DrawnCharacter {
        var warnings = source.warnings
        var rest: [ADJoint: CGPoint] = [:]
        for joint in ADJoint.allCases {
            if let p = source.config.location(joint) { rest[joint] = p }
        }
        for required in [ADJoint.root, .hip, .torso, .left_shoulder, .right_shoulder] where rest[required] == nil {
            throw CharacterError.badConfig("the skeleton has no \u{201C}\(required.rawValue)\u{201D} joint")
        }
        let known = Set(ADJoint.allCases.map(\.rawValue))
        let extra = source.config.skeleton.map(\.name).filter { !known.contains($0) }
        if !extra.isEmpty { warnings.append("Joints this app does not know were ignored: \(extra.joined(separator: ", ")).") }

        var bones: [Bone] = []
        var restBones: [BoneSegment] = []
        for joint in ADJoint.allCases {
            guard let parent = joint.parent else { continue }
            guard let a = rest[parent], let b = rest[joint] else {
                if rest[joint] == nil { warnings.append("The skeleton has no \u{201C}\(joint.rawValue)\u{201D}; that part will not move on its own.") }
                continue
            }
            guard hypot(a.x - b.x, a.y - b.y) >= 2 else { continue }   // root and hip usually coincide
            bones.append(Bone(parent: parent, child: joint, group: group(of: joint)))
            restBones.append(BoneSegment(a, b))
        }
        guard !bones.isEmpty else { throw CharacterError.badConfig("the skeleton's joints are all in one place") }

        // Keep the largest piece of the mask (as Meta keeps the longest outline).
        var mask = source.mask
        let pieces = MaskTools.components(mask)
        if pieces.count > 1 {
            mask = MaskTools.largestComponent(mask)
            warnings.append("The mask has \(pieces.count) separate pieces; only the largest is used.")
        }
        let limit = 0.03 * CGFloat(source.config.height)
        let far = rest.filter { joint, p in
            let x = Int(p.x), y = Int(p.y)
            if mask.isInside(x, y) { return false }
            let r = Int(limit)
            return CharacterMesh.Area(mask).count(x - r, y - r, x + r + 1, y + r + 1) == 0 && joint != .root
        }.keys.map(\.rawValue).sorted()
        if !far.isEmpty { warnings.append("These joints are outside the drawing: \(far.joined(separator: ", ")).") }

        let mesh = CharacterMesh.build(mask: mask, divisions: divisions)
        guard !mesh.vertices.isEmpty else { throw CharacterError.emptyMask }
        let torso = max(4, hypot((rest[.hip]!.x - rest[.torso]!.x), (rest[.hip]!.y - rest[.torso]!.y)))
        let rows = GeodesicWeights.weights(vertices: mesh.vertices, triangles: mesh.indices, mask: mask, bones: restBones, reach: 2.5 * torso)
        var binding = SkinBinding()
        for (v, row) in zip(mesh.vertices, rows) {
            let kept = row.enumerated().filter { $0.element > 1e-4 }
            let total = kept.reduce(0) { $0 + $1.element }
            binding.append(kept.map { BoneInfluence(point: v, bone: $0.offset, rest: restBones[$0.offset], weight: $0.element / total) })
        }
        // Triangles in drawing order: legs, torso, head, arms.
        var grouped = [[UInt32]](repeating: [], count: BodyGroup.allCases.count)
        var t = 0
        while t + 2 < mesh.indices.count {
            var totals = [CGFloat](repeating: 0, count: BodyGroup.allCases.count)
            for k in 0..<3 {
                let row = rows[Int(mesh.indices[t + k])]
                for (b, w) in row.enumerated() where w > 0 { totals[bones[b].group.rawValue] += w }
            }
            let group = totals.indices.max { totals[$0] < totals[$1] } ?? BodyGroup.torso.rawValue
            grouped[group] += [mesh.indices[t], mesh.indices[t + 1], mesh.indices[t + 2]]
            t += 3
        }
        var ordered = mesh
        ordered.indices = grouped.flatMap { $0 }
        let groupTriangles = grouped.map { $0.count / 3 }

        guard let texture = MaskTools.cutOut(source.texture, mask: mask) else { throw CharacterError.unreadable(CharacterFolder.textureName) }
        return DrawnCharacter(id: UUID(), name: name, config: source.config, texture: texture, mesh: ordered, binding: binding,
                         bones: bones, groupTriangles: groupTriangles, restBones: restBones, rest: rest, warnings: warnings)
    }

    public static func load(name: String, folder: URL) throws -> DrawnCharacter {
        try build(name: name, source: CharacterFolder.read(folder))
    }
}

public enum CharacterProportions: String, Sendable, CaseIterable {
    /// The drawing keeps its own limb lengths; only directions come from the wearer.
    case character
    /// The drawing is stretched so its joints sit on the wearer's.
    case wearer
}

public struct CharacterRig: Sendable {
    public var fadeSeconds: CGFloat = 0.3
    public var proportions = CharacterProportions.character
    public var facingThreshold: CGFloat = 0.12

    private var opacity: CGFloat = 0
    private var scale: CGFloat = 1
    private var hasScale = false
    private var swapped = false
    private var lastPositions: [ADJoint: CGPoint] = [:]

    public init() {}

    /// True when the drawing's left is being driven by the wearer's right (they face away, or the stage is mirrored).
    public var sidesSwapped: Bool { swapped }

    public mutating func reset() {
        let (fade, prop) = (fadeSeconds, proportions)
        self = CharacterRig()
        fadeSeconds = fade; proportions = prop
    }

    /// The wearer's joints under the drawing's joint names (before any proportion fitting).
    public static func liveJoints(_ input: RigInput, swapped: Bool) -> [ADJoint: CGPoint] {
        func joint(_ i: Int) -> CGPoint? { input.bodyVisible.indices.contains(i) && input.bodyVisible[i] ? input.body[i] : nil }
        func mid(_ a: CGPoint?, _ b: CGPoint?) -> CGPoint? {
            guard let a, let b else { return a ?? b }
            return CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2)
        }
        var out: [ADJoint: CGPoint] = [:]
        let hips = mid(joint(BodyJoint.leftHip), joint(BodyJoint.rightHip))
        if joint(BodyJoint.leftHip) != nil, joint(BodyJoint.rightHip) != nil { out[.root] = hips; out[.hip] = hips }
        if let l = joint(BodyJoint.leftShoulder), let r = joint(BodyJoint.rightShoulder) { out[.torso] = CGPoint(x: (l.x + r.x) / 2, y: (l.y + r.y) / 2) }
        if let l = joint(BodyJoint.leftEar), let r = joint(BodyJoint.rightEar) { out[.neck] = CGPoint(x: (l.x + r.x) / 2, y: (l.y + r.y) / 2) }
        else if let l = joint(BodyJoint.leftEye), let r = joint(BodyJoint.rightEye) { out[.neck] = CGPoint(x: (l.x + r.x) / 2, y: (l.y + r.y) / 2) }
        else if let nose = joint(BodyJoint.nose) { out[.neck] = nose }
        let left: [(ADJoint, Int)] = [(.left_shoulder, BodyJoint.leftShoulder), (.left_elbow, BodyJoint.leftElbow), (.left_hand, BodyJoint.leftWrist),
                                      (.left_hip, BodyJoint.leftHip), (.left_knee, BodyJoint.leftKnee), (.left_foot, BodyJoint.leftAnkle)]
        let right: [(ADJoint, Int)] = [(.right_shoulder, BodyJoint.rightShoulder), (.right_elbow, BodyJoint.rightElbow), (.right_hand, BodyJoint.rightWrist),
                                       (.right_hip, BodyJoint.rightHip), (.right_knee, BodyJoint.rightKnee), (.right_foot, BodyJoint.rightAnkle)]
        for k in 0..<6 {
            let (drawnLeft, liveLeft) = left[k], (drawnRight, liveRight) = right[k]
            if let p = joint(swapped ? liveRight : liveLeft) { out[drawnLeft] = p }
            if let p = joint(swapped ? liveLeft : liveRight) { out[drawnRight] = p }
        }
        return out
    }

    public mutating func solve(character: DrawnCharacter, input: RigInput, deltaTime: CGFloat) -> [DrawItem] {
        func joint(_ i: Int) -> CGPoint? { input.bodyVisible.indices.contains(i) && input.bodyVisible[i] ? input.body[i] : nil }
        func cross(_ a: CGPoint, _ b: CGPoint) -> CGFloat { a.x * b.y - a.y * b.x }
        let step = fadeSeconds <= 0 ? 1 : min(1, deltaTime / fadeSeconds)
        let rest = character.rest

        // Which way round? Compare the handedness of the shoulders and spine with the drawing's.
        var visible = false
        if let ls = joint(BodyJoint.leftShoulder), let rs = joint(BodyJoint.rightShoulder), let restL = rest[.left_shoulder], let restR = rest[.right_shoulder],
           let restHip = rest[.hip], let restTorso = rest[.torso] {
            visible = true
            var down = CGPoint(x: 0, y: 1)
            if let lh = joint(BodyJoint.leftHip), let rh = joint(BodyJoint.rightHip) {
                down = CGPoint(x: (lh.x + rh.x - ls.x - rs.x) / 2, y: (lh.y + rh.y - ls.y - rs.y) / 2)
            }
            let side = CGPoint(x: rs.x - ls.x, y: rs.y - ls.y)
            // The shoulders' width across the spine, in torso lengths: near zero when the wearer is edge-on.
            let l = down.x * down.x + down.y * down.y
            let live = l > 1e-9 ? cross(side, down) / l : 0
            let drawn = cross(CGPoint(x: restR.x - restL.x, y: restR.y - restL.y), CGPoint(x: restHip.x - restTorso.x, y: restHip.y - restTorso.y))
            if abs(live) > facingThreshold, drawn != 0 { swapped = (live > 0) != (drawn > 0) }
        }
        opacity = visible ? min(1, opacity + step) : max(0, opacity - step)
        guard opacity > 0.005 else { return [] }

        let live = Self.liveJoints(input, swapped: swapped)

        // Scale: the wearer's torso over the drawing's, or shoulders over shoulders when the hips are out of sight.
        var sample: CGFloat?
        if let hip = live[.hip], let torso = live[.torso] { sample = hypot(hip.x - torso.x, hip.y - torso.y) / character.restTorso }
        else if let l = live[.left_shoulder], let r = live[.right_shoulder] { sample = hypot(l.x - r.x, l.y - r.y) / character.restShoulderWidth }
        if let sample, sample.isFinite, sample > 0 {
            scale = hasScale ? scale + (sample - scale) * min(1, deltaTime * 8) : sample
            hasScale = true
        }

        // The spine's turn from the drawing to the wearer, for parts with nothing of their own to follow.
        var spineTurn: CGFloat = 0
        var liveSpine: CGPoint?
        if let hip = live[.hip], let torso = live[.torso] { liveSpine = CGPoint(x: torso.x - hip.x, y: torso.y - hip.y) }
        else if let l = live[.left_shoulder], let r = live[.right_shoulder] {
            // Straight up from the shoulder line.
            var up = CGPoint(x: -(r.y - l.y), y: r.x - l.x)
            if up.y > 0 { up = CGPoint(x: -up.x, y: -up.y) }
            liveSpine = up
        }
        if let liveSpine, let hip = rest[.hip], let torso = rest[.torso] {
            spineTurn = atan2(liveSpine.y, liveSpine.x) - atan2(torso.y - hip.y, torso.x - hip.x)
        }
        func turned(_ v: CGPoint) -> CGPoint {
            CGPoint(x: v.x * cos(spineTurn) - v.y * sin(spineTurn), y: v.x * sin(spineTurn) + v.y * cos(spineTurn))
        }

        // Positions for the sixteen joints, parents first.
        var position: [ADJoint: CGPoint] = [:]
        if let root = live[.root] {
            position[.root] = root
        } else if let torso = live[.torso], let liveSpine, let restRoot = rest[.root], let restTorso = rest[.torso] {
            let l = hypot(liveSpine.x, liveSpine.y)
            let length = hypot(restTorso.x - restRoot.x, restTorso.y - restRoot.y) * scale
            position[.root] = l > 1e-9 ? CGPoint(x: torso.x - liveSpine.x / l * length, y: torso.y - liveSpine.y / l * length) : torso
        } else if let held = lastPositions[.root] {
            position[.root] = held
        }
        guard let rootPosition = position[.root] else { return [] }
        for joint in ADJoint.allCases {
            guard let parent = joint.parent, let parentPosition = position[parent], let restJoint = rest[joint], let restParent = rest[parent] else { continue }
            let restVector = CGPoint(x: restJoint.x - restParent.x, y: restJoint.y - restParent.y)
            let restLength = hypot(restVector.x, restVector.y)
            var direction = turned(restVector)
            var length = restLength * scale
            let liveParent = parent == .root ? rootPosition : live[parent]
            if let a = liveParent, let b = live[joint] {
                let v = CGPoint(x: b.x - a.x, y: b.y - a.y)
                let l = hypot(v.x, v.y)
                // A limb pointing at the camera has no direction worth following: keep the last one.
                if l > 0.15 * restLength * scale, l > 1e-6 {
                    direction = v
                    if proportions == .wearer, joint != .neck { length = l }
                } else if let held = lastPositions[joint], let heldParent = lastPositions[parent] {
                    direction = CGPoint(x: held.x - heldParent.x, y: held.y - heldParent.y)
                }
            }
            let l = hypot(direction.x, direction.y)
            position[joint] = l > 1e-9 ? CGPoint(x: parentPosition.x + direction.x / l * length, y: parentPosition.y + direction.y / l * length) : parentPosition
        }
        lastPositions = position

        let bones = zip(character.bones, character.restBones).map { bone, restBone -> BoneSegment in
            guard let a = position[bone.parent], let b = position[bone.child] else { return restBone }
            return BoneSegment(a, b)
        }
        let points = character.binding.evaluate(SkinPose(bones: bones, scale: scale))
        let item = MeshDrawItem(textureID: character.id, texture: character.texture,
                                positions: points.map { SIMD2<Float>(Float($0.x), Float($0.y)) },
                                uvs: character.mesh.uvs, indices: character.mesh.indices, opacity: opacity)
        return [.mesh(item)]
    }
}
