//
//  HumanoidRig.swift
//  Costume3DCore
//
//  A skeleton measured once, ready to be posed: where each mapped bone
//  points at rest (towards its mapped child, whatever the bone's own axes
//  are), which way the body faces and stands, and which way each elbow
//  and knee bends. Nothing here assumes a T-pose, an A-pose, bones along
//  +X, metres or +Y up in the file.
//

import Foundation
import simd

public struct HumanoidRig: Sendable {
    public var rest: RestPose
    public var map: HumanoidMap

    struct Limb: Sendable {
        var upper: Int, lower: Int
        var restUpper: SIMD3<Float>, restLower: SIMD3<Float>, restHinge: SIMD3<Float>
        /// Body3D indices of the live joints at the top, the middle and the end.
        var liveTop: Int, liveMiddle: Int, liveEnd: Int
    }

    let restRotations: [simd_quatf]
    let restPositions: [SIMD3<Float>]
    let hips: Int
    let restUp: SIMD3<Float>
    let restForward: SIMD3<Float>
    /// The inverse of the body's rest frame at the hips and at the chest (left, up, forward).
    let hipsFrameInverse: simd_quatf
    let chestFrameInverse: simd_quatf
    let limbs: [Limb]
    let feet: [Int]
    let head: Int?

    /// The hips at rest, in the costume's space (file units × the root scale).
    public let restHipsPosition: SIMD3<Float>
    /// Head to sole at rest, in the same units, for scaling the model to a person's height.
    public let restHeight: Float

    /// The body's frame from an up direction and a line pointing to the character's left: x left, y up, z forward.
    static func frame(up: SIMD3<Float>, left: SIMD3<Float>) -> simd_quatf {
        let u = simd_length(up) > 1e-6 ? simd_normalize(up) : SIMD3<Float>(0, 1, 0)
        var l = left - u * simd_dot(left, u)
        if simd_length(l) < 1e-5 {
            let other = abs(u.x) < 0.9 ? SIMD3<Float>(1, 0, 0) : SIMD3<Float>(0, 0, 1)
            l = other - u * simd_dot(other, u)
        }
        l = simd_normalize(l)
        return simd_quatf(simd_float3x3(columns: (l, u, simd_cross(l, u))))
    }

    /// A frame whose x is `along` and whose z is `axis` (made square to it): a bone and the hinge it turns about.
    static func hingeFrame(along: SIMD3<Float>, axis: SIMD3<Float>) -> simd_quatf {
        let x = simd_normalize(along)
        var z = axis - x * simd_dot(axis, x)
        if simd_length(z) < 1e-5 {
            let other = abs(x.y) < 0.9 ? SIMD3<Float>(0, 1, 0) : SIMD3<Float>(1, 0, 0)
            z = other - x * simd_dot(other, x)
        }
        z = simd_normalize(z)
        return simd_quatf(simd_float3x3(columns: (x, simd_cross(z, x), z)))
    }

    /// Nil when there is nothing to hang a pose on (no hips found).
    public init?(rest: RestPose, map: HumanoidMap) {
        guard let hips = map.bones[.hips], hips < rest.count else { return nil }
        self.rest = rest
        self.map = map
        self.hips = hips
        let world = rest.worldTransforms()
        restRotations = world.rotations
        restPositions = world.positions
        let p = world.positions
        func direction(_ from: Int, _ to: Int) -> SIMD3<Float>? {
            let d = p[to] - p[from]
            return simd_length(d) > 1e-6 * max(1, rest.rootScale) ? simd_normalize(d) : nil
        }

        // Up: from the hips to the top of the spine (or the head); left: across the legs and across the arms.
        let top = map.spineChain.last ?? map.bones[.head]
        var up = top.flatMap { direction(hips, $0) } ?? SIMD3<Float>(0, 1, 0)
        if map.spineChain.isEmpty, let l = map.bones[.leftUpperLeg], let r = map.bones[.rightUpperLeg], let knee = map.bones[.leftLowerLeg] {
            // No spine at all: stand against the legs.
            let down = p[knee] - p[l]
            let across = p[l] - p[r]
            if simd_length(down) > 1e-6, simd_length(across) > 1e-6, top == nil { up = -simd_normalize(down) }
        }
        func across(_ left: HumanBone, _ right: HumanBone) -> SIMD3<Float>? {
            guard let l = map.bones[left], let r = map.bones[right] else { return nil }
            return direction(r, l)
        }
        let legLine = across(.leftUpperLeg, .rightUpperLeg) ?? across(.leftUpperArm, .rightUpperArm) ?? SIMD3<Float>(1, 0, 0)
        let armLine = across(.leftUpperArm, .rightUpperArm) ?? legLine
        let hipsFrame = Self.frame(up: up, left: legLine), chestFrame = Self.frame(up: up, left: armLine)
        hipsFrameInverse = hipsFrame.inverse
        chestFrameInverse = chestFrame.inverse
        restUp = up
        restForward = chestFrame.act(SIMD3<Float>(0, 0, 1))

        var limbs: [Limb] = []
        for side in BodySide.allCases {
            let isLeft = side == .left
            let arm = (HumanBone(side, "UpperArm")!, HumanBone(side, "LowerArm")!, HumanBone(side, "Hand")!,
                       isLeft ? Body3D.leftShoulder : Body3D.rightShoulder, isLeft ? Body3D.leftElbow : Body3D.rightElbow, isLeft ? Body3D.leftWrist : Body3D.rightWrist, true)
            let leg = (HumanBone(side, "UpperLeg")!, HumanBone(side, "LowerLeg")!, HumanBone(side, "Foot")!,
                       isLeft ? Body3D.leftHip : Body3D.rightHip, isLeft ? Body3D.leftKnee : Body3D.rightKnee, isLeft ? Body3D.leftAnkle : Body3D.rightAnkle, false)
            for (upperBone, lowerBone, endBone, liveTop, liveMiddle, liveEnd, isArm) in [arm, leg] {
                guard let upper = map.bones[upperBone], let lower = map.bones[lowerBone], let restUpper = direction(upper, lower) else { continue }
                // The lower bone points at the hand or foot if there is one, else carries straight on.
                let restLower = map.bones[endBone].flatMap { direction(lower, $0) } ?? restUpper
                // The hinge: the rest pose's own bend if it has one, else elbows fold forwards and knees back.
                var hinge = simd_cross(restUpper, restLower)
                if simd_length(hinge) < 0.05 { hinge = simd_cross(restUpper, isArm ? restForward : -restForward) }
                if simd_length(hinge) < 1e-4 { hinge = simd_cross(restUpper, up) }
                limbs.append(Limb(upper: upper, lower: lower, restUpper: restUpper, restLower: restLower, restHinge: simd_normalize(hinge),
                                  liveTop: liveTop, liveMiddle: liveMiddle, liveEnd: liveEnd))
            }
        }
        self.limbs = limbs
        feet = BodySide.allCases.compactMap { map.bones[HumanBone($0, "Foot")!] }
        head = map.bones[.head]

        restHipsPosition = p[hips]
        // Head joint to the lowest joint, along the body's own up; the crown is a little above the head joint
        // (on the bundled rig the head joint is at 1.55 m and the figure is taken as 1.67 m tall).
        let heights = p.map { simd_dot($0, up) }
        let lowest = heights.min() ?? 0
        let headHeight = (map.bones[.head].map { heights[$0] } ?? heights.max() ?? 1) - lowest
        restHeight = max(1e-4, headHeight * (1.67 / 1.55))
    }

    /// A rig for a skeleton whose bones are found by their names and its shape.
    public init?(rest: RestPose, stated: [String: Int] = [:], override: RigOverride? = nil) {
        let positions = rest.worldTransforms().positions
        self.init(rest: rest, map: HumanoidMap.resolve(names: rest.paths, parents: rest.parents, positions: positions, stated: stated, override: override))
    }
}
