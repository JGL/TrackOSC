//
//  ChainBinder.swift
//  CostumeCore
//
//  Binding art to a chain of bones (a limb, later a dangling chain). Each
//  point belongs to its nearest bone and blends smoothly into the
//  neighbours close to a joint, so the far end of a limb never drags the
//  near end with it. A limb's single joint is rounded with a few short
//  helper bones on a curve, which keeps the width through a bend.
//

import CoreGraphics
import Foundation

public enum ChainBinder {
    /// Bones between consecutive nodes.
    public static func bones(_ nodes: [CGPoint]) -> [BoneSegment] {
        zip(nodes, nodes.dropFirst()).map { BoneSegment($0, $1) }
    }

    /// (bone, weight) for a point: its home bone and, within the blend
    /// width of a joint, up to one neighbour on each side. Weights sum to 1.
    public static func weights(for p: CGPoint, bones: [BoneSegment], maxBlend: CGFloat) -> [(bone: Int, weight: CGFloat)] {
        guard !bones.isEmpty else { return [] }
        var home = 0
        var best = CGFloat.greatestFiniteMagnitude
        for (i, bone) in bones.enumerated() {
            let d = bone.distance(to: p)
            if d < best - 1e-9 { best = d; home = i }
        }
        let length = bones[home].length
        let t = bones[home].closest(to: p).t
        func smooth(_ u: CGFloat) -> CGFloat { let x = min(max(u, 0), 1); return x * x * (3 - 2 * x) }
        func blendWidth(_ a: Int, _ b: Int) -> CGFloat { max(1e-6, min(bones[a].length / 2, bones[b].length / 2, maxBlend)) }
        var previous: CGFloat = 0, next: CGFloat = 0
        if home > 0 { previous = 0.5 * (1 - smooth(t * length / blendWidth(home - 1, home))) }
        if home < bones.count - 1 { next = 0.5 * (1 - smooth((1 - t) * length / blendWidth(home, home + 1))) }
        var out: [(bone: Int, weight: CGFloat)] = []
        if previous > 1e-6 { out.append((home - 1, previous)) }
        out.append((home, 1 - previous - next))
        if next > 1e-6 { out.append((home + 1, next)) }
        return out
    }

    /// Subdivide a path where it crosses blend zones, then bind every point.
    /// Control points take their anchor's bones and weights so curves stay smooth.
    public static func bind(_ path: FlatPath, nodes: [CGPoint], maxBlend: CGFloat, minChord: CGFloat, maxDepth: Int = 6) -> (flat: FlatPath, binding: SkinBinding) {
        let rest = bones(nodes)
        func isSingle(_ w: [(bone: Int, weight: CGFloat)]) -> Int? { w.count == 1 ? w[0].bone : nil }
        let flat = path.subdivided(minChord: minChord, maxDepth: maxDepth) { a, b in
            let wa = weights(for: a, bones: rest, maxBlend: maxBlend)
            let wb = weights(for: b, bones: rest, maxBlend: maxBlend)
            if let x = isSingle(wa), let y = isSingle(wb), x == y { return false }
            return true
        }
        var binding = SkinBinding()
        let anchorOf = flat.anchorIndices
        var cache: [Int: [(bone: Int, weight: CGFloat)]] = [:]
        let last = rest.count - 1
        for (i, p) in flat.points.enumerated() {
            let anchor = anchorOf[i]
            let w = cache[anchor] ?? weights(for: flat.points[anchor], bones: rest, maxBlend: maxBlend)
            cache[anchor] = w
            binding.append(w.map { entry in
                // Only the chain's two outer ends are clamped, so caps keep their shape while the middle follows bone length.
                BoneInfluence(point: p, bone: entry.bone, rest: rest[entry.bone], weight: entry.weight,
                              clampStart: entry.bone == 0, clampEnd: entry.bone == last)
            })
        }
        return (flat, binding)
    }
}

/// A whole limb's rest pose: three joints and the rounded chain through them.
public struct LimbRest: Sendable, Equatable {
    public static let helperBones = 4

    public var joints: [CGPoint]       // root, middle, tip
    public var radius: CGFloat
    public var nodes: [CGPoint]

    public init(joints: [CGPoint], halfWidth: CGFloat) {
        precondition(joints.count == 3)
        self.joints = joints
        let l1 = hypot(joints[1].x - joints[0].x, joints[1].y - joints[0].y)
        let l2 = hypot(joints[2].x - joints[1].x, joints[2].y - joints[1].y)
        let shortest = max(1e-3, min(l1, l2))
        // The curve round the joint has a radius of about 0.7 × this at a right angle; 1.5 half-widths
        // keeps the inside of the bend from pinching until the limb folds further than that.
        radius = min(max(1.5 * halfWidth, 0.08 * shortest), 0.45 * shortest)
        nodes = Self.nodes(joints: joints, r1: radius, r2: radius)
    }

    public var restLengths: (CGFloat, CGFloat) {
        (hypot(joints[1].x - joints[0].x, joints[1].y - joints[0].y), hypot(joints[2].x - joints[1].x, joints[2].y - joints[1].y))
    }

    /// Root, the start of the bend, points on a quadratic curve round the
    /// joint, the end of the bend, tip: `helperBones + 3` nodes.
    public static func nodes(joints j: [CGPoint], r1: CGFloat, r2: CGFloat) -> [CGPoint] {
        func unit(_ a: CGPoint, _ b: CGPoint) -> CGPoint {
            let l = hypot(b.x - a.x, b.y - a.y)
            return l > 1e-9 ? CGPoint(x: (b.x - a.x) / l, y: (b.y - a.y) / l) : CGPoint(x: 0, y: 1)
        }
        let d1 = unit(j[0], j[1]), d2 = unit(j[1], j[2])
        let a = CGPoint(x: j[1].x - d1.x * r1, y: j[1].y - d1.y * r1)
        let b = CGPoint(x: j[1].x + d2.x * r2, y: j[1].y + d2.y * r2)
        var out = [j[0]]
        for k in 0...helperBones {
            let t = CGFloat(k) / CGFloat(helperBones)
            let u = 1 - t
            out.append(CGPoint(x: u * u * a.x + 2 * u * t * j[1].x + t * t * b.x,
                               y: u * u * a.y + 2 * u * t * j[1].y + t * t * b.y))
        }
        out.append(j[2])
        return out
    }

    /// The live chain for live joints: the bend radius scales with each half's length.
    public func liveNodes(_ live: [CGPoint]) -> [CGPoint] {
        let (l1, l2) = restLengths
        let m1 = hypot(live[1].x - live[0].x, live[1].y - live[0].y)
        let m2 = hypot(live[2].x - live[1].x, live[2].y - live[1].y)
        return Self.nodes(joints: live, r1: radius * (l1 > 1e-6 ? m1 / l1 : 1), r2: radius * (l2 > 1e-6 ? m2 / l2 : 1))
    }
}
