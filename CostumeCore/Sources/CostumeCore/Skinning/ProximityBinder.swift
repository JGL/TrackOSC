//
//  ProximityBinder.swift
//  CostumeCore
//
//  Binding by nearness, as Pose Animator does: every candidate bone pulls
//  on a point with weight 1/d², d being the distance to the closest point
//  on the bone. Curve handles are bound separately from their anchor,
//  except where the two handles of an anchor are in line, when they share
//  the anchor's weights so the curve stays smooth.
//

import CoreGraphics
import Foundation

public enum ProximityBinder {
    /// Normalised 1/d² weights over `candidates`; a point sitting on a bone belongs to it alone.
    /// Weights under `pruneBelow` are dropped (0 keeps them all, as Pose Animator does).
    public static func weights(for p: CGPoint, candidates: [Int], bones: [BoneSegment], pruneBelow: CGFloat = 0.002) -> [(bone: Int, weight: CGFloat)] {
        var raw: [(bone: Int, weight: CGFloat)] = []
        raw.reserveCapacity(candidates.count)
        for index in candidates {
            let d = bones[index].distance(to: p)
            if d < 1e-6 { return [(index, 1)] }
            raw.append((index, 1 / (d * d)))
        }
        let total = raw.reduce(0) { $0 + $1.weight }
        guard total > 0, total.isFinite else { return [] }
        var kept = raw.map { (bone: $0.bone, weight: $0.weight / total) }.filter { $0.weight >= pruneBelow }
        if kept.isEmpty, let best = raw.max(by: { $0.weight < $1.weight }) { kept = [(best.bone, 1)] }
        let keptTotal = kept.reduce(0) { $0 + $1.weight }
        return kept.map { ($0.bone, $0.weight / keptTotal) }
    }

    /// Bind every point of a path. `candidates(anchor)` picks the bones an anchor (and its handles) may use.
    public static func bind(_ flat: FlatPath, bones: [BoneSegment], pruneBelow: CGFloat = 0.002, candidates: (CGPoint) -> [Int]) -> SkinBinding {
        // For each anchor, its incoming and outgoing handles (if it has both).
        var handleIn: [Int: Int] = [:], handleOut: [Int: Int] = [:]
        var i = 0
        var currentAnchor = 0
        for verb in flat.verbs {
            switch verb {
            case .move, .line: currentAnchor = i; i += 1
            case .cubic:
                handleOut[currentAnchor] = i
                handleIn[i + 2] = i + 1
                currentAnchor = i + 2
                i += 3
            case .close: break
            }
        }
        func collinear(_ anchor: Int) -> Bool {
            guard let a = handleIn[anchor], let b = handleOut[anchor] else { return false }
            let p = flat.points[anchor]
            let v0 = CGPoint(x: flat.points[a].x - p.x, y: flat.points[a].y - p.y)
            let v1 = CGPoint(x: flat.points[b].x - p.x, y: flat.points[b].y - p.y)
            let l0 = hypot(v0.x, v0.y), l1 = hypot(v1.x, v1.y)
            guard l0 > 1e-9, l1 > 1e-9 else { return false }
            return abs((v0.x * v1.x + v0.y * v1.y) / (l0 * l1)) > 0.99
        }

        let anchorOf = flat.anchorIndices
        var anchorCandidates: [Int: [Int]] = [:]
        var anchorWeights: [Int: [(bone: Int, weight: CGFloat)]] = [:]
        var anchorCollinear: [Int: Bool] = [:]
        var binding = SkinBinding()
        for (index, p) in flat.points.enumerated() {
            let anchor = anchorOf[index]
            let pool = anchorCandidates[anchor] ?? candidates(flat.points[anchor])
            anchorCandidates[anchor] = pool
            let w: [(bone: Int, weight: CGFloat)]
            if index == anchor {
                w = weights(for: p, candidates: pool, bones: bones, pruneBelow: pruneBelow)
                anchorWeights[anchor] = w
            } else {
                let inLine = anchorCollinear[anchor] ?? collinear(anchor)
                anchorCollinear[anchor] = inLine
                if inLine {
                    w = anchorWeights[anchor] ?? weights(for: flat.points[anchor], candidates: pool, bones: bones, pruneBelow: pruneBelow)
                } else {
                    w = weights(for: p, candidates: pool, bones: bones, pruneBelow: pruneBelow)
                }
            }
            binding.append(w.map { BoneInfluence(point: p, bone: $0.bone, rest: bones[$0.bone], weight: $0.weight) })
        }
        return binding
    }
}

/// A point remembered relative to a segment, then replayed on another:
/// offsets along and across scale with the segment's length.
public struct RelativeMap: Sendable, Equatable {
    public var x: CGFloat
    public var y: CGFloat
    public var length: CGFloat

    public init(from p0: CGPoint, to p1: CGPoint, point p: CGPoint) {
        let bone = BoneSegment(p0, p1)
        let (dir, normal) = bone.frame
        x = (p.x - p0.x) * dir.x + (p.y - p0.y) * dir.y
        y = (p.x - p0.x) * normal.x + (p.y - p0.y) * normal.y
        length = bone.length
    }

    public func apply(from p0: CGPoint, to p1: CGPoint, mirror: CGFloat = 1) -> CGPoint {
        let bone = BoneSegment(p0, p1)
        let (dir, normal) = bone.frame
        let k = length > 1e-9 ? bone.length / length : 1
        return CGPoint(x: p0.x + (dir.x * x + normal.x * y * mirror) * k, y: p0.y + (dir.y * x + normal.y * y * mirror) * k)
    }
}
