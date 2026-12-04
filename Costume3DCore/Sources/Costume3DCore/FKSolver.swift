//
//  FKSolver.swift
//  Costume3DCore
//
//  Poses a rig from the 17 live joints by forward kinematics of
//  rotations, so the model keeps its own bone lengths and any proportions
//  work. The trunk takes a whole frame at each end (the spine with the hip
//  line below, with the shoulder line above) and blends between them along
//  however many spine bones there are, so yaw and twist follow. Each limb
//  bone is carried by its solved parent and then swung onto the live
//  direction, so a body that turns right round takes its arms with it; a
//  bent elbow or knee also sets the upper bone's twist, the lower bone
//  being a hinge. Only the hips translate. Rotations are smoothed with
//  slerp; a missing body holds its last pose.
//

import Foundation
import simd

public enum Retarget17 {
    /// Model-space height of Apple's rest pose from the top of the head to the lowest joint.
    public static func restHeight(_ rest: RestPose) -> Float {
        let world = rest.worldTransforms().positions
        guard let top = rest.index(of: "head_joint") else { return 1.6 }
        let minY = world.map(\.y).min() ?? 0
        return max(0.1, world[top].y + 0.12 - minY)
    }
}

public struct FKResult: Sendable {
    /// Local rotation per rest-pose joint index (unchanged joints keep their rest rotation).
    public var localRotations: [simd_quatf]
    /// Where the hips joint's world position should be (scene space, model units already scaled).
    public var hipsPosition: SIMD3<Float>
    /// Uniform scale to make the rest pose the person's height.
    public var scale: Float
    /// World rotations per joint (for attaching extras).
    public var worldRotations: [simd_quatf]
}

public struct FKSolver: Sendable {
    /// Seconds to reach a new pose (one-pole).
    public var smoothing: Float = 0.06
    private var previous: FKResult?
    private var lastLive: Live3D?
    private var cached: HumanoidRig?
    public init() {}

    public mutating func reset() { previous = nil; lastLive = nil }

    /// Solve a rest pose whose bones are found by name. Passing nil holds the last pose.
    public mutating func solve(rest: RestPose, live: Live3D?, deltaTime: Float) -> FKResult? {
        if cached == nil || cached?.rest.paths != rest.paths { cached = HumanoidRig(rest: rest) }
        guard let rig = cached else { return nil }
        return solve(rig: rig, live: live, deltaTime: deltaTime)
    }

    public mutating func solve(rig: HumanoidRig, live: Live3D?, deltaTime: Float) -> FKResult? {
        guard let live = live ?? lastLive, live.joints.count >= 17 else { return previous }
        lastLive = live
        let rest = rig.rest
        let j = live.joints
        func direction(_ a: Int, _ b: Int) -> SIMD3<Float>? {
            let d = j[b] - j[a]
            let l = simd_length(d)
            return l > 1e-4 ? d / l : nil
        }
        let identity = simd_quatf(angle: 0, axis: SIMD3<Float>(0, 1, 0))

        // The trunk: how the body's frame at the hips and at the chest has turned from the rest pose.
        let wholeUp = direction(Body3D.root, Body3D.centerShoulder)
        let lowerUp = direction(Body3D.root, Body3D.spine) ?? wholeUp
        let upperUp = direction(Body3D.spine, Body3D.centerShoulder) ?? wholeUp
        let hipLine = direction(Body3D.rightHip, Body3D.leftHip), shoulderLine = direction(Body3D.rightShoulder, Body3D.leftShoulder)
        var hipsTurn = identity, chestTurn = identity
        if let lowerUp, let line = hipLine ?? shoulderLine { hipsTurn = HumanoidRig.frame(up: lowerUp, left: line) * rig.hipsFrameInverse }
        if let upperUp, let line = shoulderLine ?? hipLine { chestTurn = HumanoidRig.frame(up: upperUp, left: line) * rig.chestFrameInverse }
        var headTurn = chestTurn
        if let headUp = direction(Body3D.centerHead, Body3D.topHead), let line = shoulderLine ?? hipLine {
            headTurn = HumanoidRig.frame(up: headUp, left: line) * rig.chestFrameInverse
        }
        // Feet stay flat, turned to the hips' heading.
        var footTurn = hipsTurn
        if let line = hipLine ?? shoulderLine {
            let flat = SIMD3<Float>(line.x, 0, line.z)
            if simd_length(flat) > 1e-4 { footTurn = HumanoidRig.frame(up: SIMD3<Float>(0, 1, 0), left: flat) * rig.hipsFrameInverse }
        }

        var wanted: [Int: simd_quatf] = [rig.hips: hipsTurn * rig.restRotations[rig.hips]]
        let spine = rig.map.spineChain
        for (k, joint) in spine.enumerated() {
            wanted[joint] = simd_slerp(hipsTurn, chestTurn, Float(k + 1) / Float(spine.count)) * rig.restRotations[joint]
        }
        if spine.isEmpty, let wholeUp, let h = hipLine, let s = shoulderLine {
            // No spine bones: the hips stand for the whole trunk.
            wanted[rig.hips] = HumanoidRig.frame(up: wholeUp, left: simd_normalize(h + s)) * rig.hipsFrameInverse * rig.restRotations[rig.hips]
        }
        let neck = rig.map.neckChain
        for (k, joint) in neck.enumerated() {
            wanted[joint] = simd_slerp(chestTurn, headTurn, Float(k + 1) / Float(neck.count + 1)) * rig.restRotations[joint]
        }
        if let head = rig.head { wanted[head] = headTurn * rig.restRotations[head] }
        for foot in rig.feet { wanted[foot] = footTurn * rig.restRotations[foot] }

        var limbOf: [Int: (limb: HumanoidRig.Limb, isUpper: Bool)] = [:]
        for limb in rig.limbs { limbOf[limb.upper] = (limb, true); limbOf[limb.lower] = (limb, false) }

        var local = rest.localRotations
        var world = [simd_quatf](repeating: identity, count: rest.count)
        for i in 0..<rest.count {
            let p = rest.parents[i]
            let parentWorld = p >= 0 ? world[p] : rest.rootRotation
            let carried = parentWorld * rest.localRotations[i]
            var result = carried
            if let (limb, isUpper) = limbOf[i] {
                let liveUpper = direction(limb.liveTop, limb.liveMiddle), liveLower = direction(limb.liveMiddle, limb.liveEnd)
                if let aim = isUpper ? liveUpper : liveLower {
                    let restAim = isUpper ? limb.restUpper : limb.restLower
                    // Carried by the parent, then swung the short way onto the live direction.
                    let carriedAim = carried.act(rig.restRotations[i].inverse.act(restAim))
                    result = Self.rotation(from: carriedAim, to: aim) * carried
                    // A bent limb says which way its hinge faces, which fixes the twist.
                    if let liveUpper, let liveLower {
                        let hinge = simd_cross(liveUpper, liveLower)
                        let bend = simd_length(hinge)
                        let weight = Self.smoothstep(0.087, 0.342, bend)   // 5° to 20°
                        if weight > 0 {
                            let inPlane = HumanoidRig.hingeFrame(along: aim, axis: hinge) * HumanoidRig.hingeFrame(along: restAim, axis: limb.restHinge).inverse * rig.restRotations[i]
                            result = simd_slerp(result, inPlane, weight)
                        }
                    }
                }
            } else if let turned = wanted[i] {
                result = turned
            }
            world[i] = simd_normalize(result)
            local[i] = simd_normalize(parentWorld.inverse * world[i])
        }

        let scale = live.bodyHeight > 0.5 ? live.bodyHeight / rig.restHeight : 1
        var result = FKResult(localRotations: local, hipsPosition: live.joints[Body3D.root], scale: scale, worldRotations: world)
        if let previous, previous.localRotations.count == local.count, smoothing > 0 {
            let t = min(1, deltaTime / smoothing)
            for i in 0..<local.count {
                result.localRotations[i] = simd_slerp(previous.localRotations[i], local[i], t)
            }
            result.hipsPosition = previous.hipsPosition + (result.hipsPosition - previous.hipsPosition) * t
            result.scale = previous.scale + (result.scale - previous.scale) * t
            // Recompute world rotations from the smoothed locals.
            for i in 0..<rest.count {
                let p = rest.parents[i]
                result.worldRotations[i] = (p >= 0 ? result.worldRotations[p] : rest.rootRotation) * result.localRotations[i]
            }
        }
        previous = result
        return result
    }

    static func smoothstep(_ a: Float, _ b: Float, _ x: Float) -> Float {
        let t = min(max((x - a) / (b - a), 0), 1)
        return t * t * (3 - 2 * t)
    }

    /// Minimal rotation taking unit `a` to unit `b`.
    public static func rotation(from a: SIMD3<Float>, to b: SIMD3<Float>) -> simd_quatf {
        let d = simd_dot(a, b)
        if d > 0.99999 { return simd_quatf(angle: 0, axis: SIMD3<Float>(0, 1, 0)) }
        if d < -0.99999 {
            var axis = simd_cross(SIMD3<Float>(1, 0, 0), a)
            if simd_length(axis) < 1e-4 { axis = simd_cross(SIMD3<Float>(0, 1, 0), a) }
            return simd_quatf(angle: .pi, axis: simd_normalize(axis))
        }
        return simd_normalize(simd_quatf(from: a, to: b))
    }
}
