//
//  Skin.swift
//  CostumeCore
//
//  Bone skinning for 2D art. A bone is a segment; a point is bound to a
//  few bones, and for each it remembers where along the bone it sits
//  (`t`), how far beyond the bone's end it is (`along`) and how far to the
//  side (`across`). Each frame the point is rebuilt from the live bones:
//
//    P = Σ wᵢ · (aᵢ + tᵢ(bᵢ − aᵢ) + sᵢ · (alongᵢ · dirᵢ + mirror · acrossᵢ · nᵢ))
//
//  with dir the bone's unit direction and n = (−dir.y, dir.x). This is the
//  scheme Pose Animator uses; whole limbs, chains and meshes use it too,
//  differing only in how the weights are chosen.
//

import CoreGraphics
import Foundation

public struct BoneSegment: Sendable, Equatable {
    public var a: CGPoint
    public var b: CGPoint
    public init(_ a: CGPoint, _ b: CGPoint) { self.a = a; self.b = b }

    public var length: CGFloat { hypot(b.x - a.x, b.y - a.y) }

    /// Unit direction and its normal (direction turned a quarter turn, y down: to the right of travel is −n).
    public var frame: (dir: CGPoint, normal: CGPoint) {
        let l = length
        let d = l > 1e-9 ? CGPoint(x: (b.x - a.x) / l, y: (b.y - a.y) / l) : CGPoint(x: 1, y: 0)
        return (d, CGPoint(x: -d.y, y: d.x))
    }

    /// The closest point on the segment and its parameter (0 at a, 1 at b).
    public func closest(to p: CGPoint) -> (point: CGPoint, t: CGFloat) {
        let dx = b.x - a.x, dy = b.y - a.y
        let l2 = dx * dx + dy * dy
        guard l2 > 1e-18 else { return (a, 0) }
        let t = min(max(((p.x - a.x) * dx + (p.y - a.y) * dy) / l2, 0), 1)
        return (CGPoint(x: a.x + dx * t, y: a.y + dy * t), t)
    }

    public func distance(to p: CGPoint) -> CGFloat {
        let c = closest(to: p).point
        return hypot(p.x - c.x, p.y - c.y)
    }
}

public struct BoneInfluence: Sendable, Equatable {
    public var bone: Int32
    public var weight: CGFloat
    public var t: CGFloat
    public var along: CGFloat
    public var across: CGFloat

    /// Bind `p` to a rest bone. Clamped: `t` stays on the bone and the
    /// overshoot goes into `along` (ends do not stretch). Unclamped: `t`
    /// runs past the ends, so length follows the bone.
    public init(point p: CGPoint, bone index: Int, rest: BoneSegment, weight: CGFloat, clampStart: Bool = true, clampEnd: Bool = true) {
        let (dir, normal) = rest.frame
        let l = rest.length
        let proj = (p.x - rest.a.x) * dir.x + (p.y - rest.a.y) * dir.y
        var t = l > 1e-9 ? proj / l : 0
        var along: CGFloat = 0
        if t < 0, clampStart { along = proj; t = 0 }
        if t > 1, clampEnd { along = proj - l; t = 1 }
        self.bone = Int32(index)
        self.weight = weight
        self.t = t
        self.along = along
        self.across = (p.x - rest.a.x) * normal.x + (p.y - rest.a.y) * normal.y
    }
}

/// Influences for a list of points, flattened: point i owns
/// `influences[offsets[i] ..< offsets[i + 1]]`.
public struct SkinBinding: Sendable, Equatable {
    public private(set) var offsets: [Int32] = [0]
    public private(set) var influences: [BoneInfluence] = []

    public init() {}

    public var pointCount: Int { offsets.count - 1 }

    public mutating func append(_ pointInfluences: [BoneInfluence]) {
        influences.append(contentsOf: pointInfluences)
        offsets.append(Int32(influences.count))
    }

    public func influences(of point: Int) -> ArraySlice<BoneInfluence> {
        influences[Int(offsets[point])..<Int(offsets[point + 1])]
    }

    /// Mean weight per bone over the given points (how much a shape depends on each bone).
    public func meanWeights(boneCount: Int, points: [Int]? = nil) -> [CGFloat] {
        var sums = [CGFloat](repeating: 0, count: boneCount)
        let indices = points ?? Array(0..<pointCount)
        guard !indices.isEmpty else { return sums }
        for i in indices {
            for influence in influences(of: i) { sums[Int(influence.bone)] += influence.weight }
        }
        return sums.map { $0 / CGFloat(indices.count) }
    }

    /// Rebuild every point from the live bones.
    public func evaluate(_ pose: SkinPose) -> [CGPoint] {
        let frames = pose.bones.map(\.frame)
        var out = [CGPoint](repeating: .zero, count: pointCount)
        for i in 0..<pointCount {
            var x: CGFloat = 0, y: CGFloat = 0
            for k in Int(offsets[i])..<Int(offsets[i + 1]) {
                let f = influences[k]
                let b = Int(f.bone)
                let bone = pose.bones[b]
                let (dir, normal) = frames[b]
                let s = pose.scales[b]
                let side = pose.mirror * f.across * s
                let px = bone.a.x + (bone.b.x - bone.a.x) * f.t + dir.x * f.along * s + normal.x * side
                let py = bone.a.y + (bone.b.y - bone.a.y) * f.t + dir.y * f.along * s + normal.y * side
                x += px * f.weight
                y += py * f.weight
            }
            out[i] = CGPoint(x: x, y: y)
        }
        return out
    }
}

/// The live bones for one frame.
public struct SkinPose: Sendable {
    public var bones: [BoneSegment]
    /// Per bone, the scale of `along` and `across` offsets.
    public var scales: [CGFloat]
    /// +1, or −1 when the live skeleton is the mirror image of the rest one.
    public var mirror: CGFloat

    public init(bones: [BoneSegment], scales: [CGFloat], mirror: CGFloat = 1) {
        self.bones = bones
        self.scales = scales
        self.mirror = mirror
    }

    public init(bones: [BoneSegment], scale: CGFloat, mirror: CGFloat = 1) {
        self.init(bones: bones, scales: [CGFloat](repeating: scale, count: bones.count), mirror: mirror)
    }
}

/// One shape bound to bones.
public struct SkinnedShape: @unchecked Sendable {
    public var flat: FlatPath
    public var style: SVGStyle
    public var binding: SkinBinding

    public init(flat: FlatPath, style: SVGStyle, binding: SkinBinding) {
        self.flat = flat
        self.style = style
        self.binding = binding
    }

    public func deform(_ pose: SkinPose, strokeScale: CGFloat = 1) -> DeformedShape {
        var style = style
        style.strokeWidth *= strokeScale
        return DeformedShape(path: flat.cgPath(points: binding.evaluate(pose)), style: style)
    }
}

/// A shape after skinning: ready to draw in stage space.
public struct DeformedShape: @unchecked Sendable {
    public var path: CGPath
    public var style: SVGStyle
    public init(path: CGPath, style: SVGStyle) { self.path = path; self.style = style }
}
