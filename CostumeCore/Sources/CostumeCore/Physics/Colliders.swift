//
//  Colliders.swift
//  CostumeCore
//
//  The body as things to bounce off: a capsule for each upper arm,
//  forearm, thigh and shin, a fat capsule for the torso, circles for the
//  head and hands. Each remembers how fast its ends are moving, so a
//  swinging arm pushes what it hits.
//

import CoreGraphics
import Foundation

public struct Collider: Sendable, Equatable {
    public enum Part: Sendable, Equatable {
        case head, torso
        case upperArm(Side), forearm(Side), hand(Side), thigh(Side), shin(Side)
    }

    public var a: CGPoint
    public var b: CGPoint
    public var radius: CGFloat
    /// Pixels per second at each end.
    public var velocityA: CGPoint = .zero
    public var velocityB: CGPoint = .zero
    public var part: Part

    public init(a: CGPoint, b: CGPoint, radius: CGFloat, part: Part, velocityA: CGPoint = .zero, velocityB: CGPoint = .zero) {
        self.a = a; self.b = b; self.radius = radius; self.part = part
        self.velocityA = velocityA; self.velocityB = velocityB
    }

    public struct Contact: Sendable {
        /// From the collider out towards the point.
        public var normal: CGPoint
        public var penetration: CGFloat
        /// The collider's velocity where it is touched.
        public var surfaceVelocity: CGPoint
    }

    /// The contact with a circle at `p`, if they overlap.
    public func contact(point p: CGPoint, radius pr: CGFloat) -> Contact? {
        let (c, t) = BoneSegment(a, b).closest(to: p)
        var dx = p.x - c.x, dy = p.y - c.y
        var d = hypot(dx, dy)
        let reach = radius + pr
        guard d < reach else { return nil }
        if d < 1e-6 {
            // Dead centre: push out sideways from the capsule's axis (or straight up from a circle).
            let ax = b.x - a.x, ay = b.y - a.y
            let l = hypot(ax, ay)
            if l > 1e-6 { dx = -ay / l; dy = ax / l } else { dx = 0; dy = -1 }
            d = 1
        }
        let velocity = CGPoint(x: velocityA.x + (velocityB.x - velocityA.x) * t, y: velocityA.y + (velocityB.y - velocityA.y) * t)
        return Contact(normal: CGPoint(x: dx / d, y: dy / d), penetration: reach - hypot(p.x - c.x, p.y - c.y), surfaceVelocity: velocity)
    }

    /// The collider a layer of this role sits on (and so should not collide with).
    public static func parts(for role: LayerRole) -> [Part] {
        switch role {
        case .head, .face: return [.head]
        case .bone(let bone, let side):
            let s = side ?? .left
            switch bone {
            case .torso, .shoulders, .hips: return [.torso]
            case .neck: return [.torso, .head]
            case .upperArm: return [.upperArm(s), .torso]
            case .forearm: return [.forearm(s)]
            case .hand: return [.hand(s), .forearm(s)]
            case .thigh: return [.thigh(s), .torso]
            case .shin, .foot: return [.shin(s)]
            }
        case .hand(_, _, let side):
            switch side {
            case .left: return [.hand(.left), .forearm(.left)]
            case .right: return [.hand(.right), .forearm(.right)]
            case .any: return [.hand(.left), .hand(.right), .forearm(.left), .forearm(.right)]
            }
        case .limb(let limb, let side):
            return limb == .arm ? [.upperArm(side), .forearm(side), .hand(side)] : [.thigh(side), .shin(side)]
        default: return []
        }
    }
}

/// Builds one person's colliders each frame, with velocities from the frame before.
public struct BodyColliders: Sendable {
    private var last: [CGPoint?] = [CGPoint?](repeating: nil, count: 17)
    private var smoothedTorso: CGFloat?

    public init() {}

    /// Live torso length (shoulder midpoint to hip midpoint), smoothed; nil until seen.
    public var torsoLength: CGFloat? { smoothedTorso }

    /// Pixels per metre for this person, taking a torso as half a metre.
    public var pixelsPerMetre: CGFloat? { smoothedTorso.map { $0 / 0.5 } }

    public mutating func build(input: RigInput, deltaTime: CGFloat) -> [Collider] {
        func joint(_ i: Int) -> CGPoint? { input.bodyVisible.indices.contains(i) && input.bodyVisible[i] ? input.body[i] : nil }
        func mid(_ p: CGPoint, _ q: CGPoint) -> CGPoint { CGPoint(x: (p.x + q.x) / 2, y: (p.y + q.y) / 2) }
        let dt = max(deltaTime, 1e-3)

        var torso: CGFloat?
        let ls = joint(BodyJoint.leftShoulder), rs = joint(BodyJoint.rightShoulder)
        let lh = joint(BodyJoint.leftHip), rh = joint(BodyJoint.rightHip)
        if let ls, let rs, let lh, let rh {
            let s = mid(ls, rs), h = mid(lh, rh)
            torso = hypot(s.x - h.x, s.y - h.y)
        } else if let ls, let rs {
            torso = hypot(ls.x - rs.x, ls.y - rs.y) * 1.3
        }
        if let torso, torso > 1 {
            smoothedTorso = smoothedTorso.map { $0 + (torso - $0) * min(1, deltaTime * 8) } ?? torso
        }
        guard let t = smoothedTorso else {
            for i in 0..<17 { last[i] = joint(i) }
            return []
        }
        // Nothing moves faster than 6 m/s as far as collisions are concerned.
        let speedLimit = 6 * t / 0.5
        func velocity(_ i: Int) -> CGPoint {
            guard let now = joint(i), let before = last[i] else { return .zero }
            var v = CGPoint(x: (now.x - before.x) / dt, y: (now.y - before.y) / dt)
            let speed = hypot(v.x, v.y)
            if speed > speedLimit { v.x *= speedLimit / speed; v.y *= speedLimit / speed }
            return v
        }
        func average(_ u: CGPoint, _ v: CGPoint) -> CGPoint { CGPoint(x: (u.x + v.x) / 2, y: (u.y + v.y) / 2) }

        var out: [Collider] = []
        func capsule(_ i: Int, _ j: Int, _ radius: CGFloat, _ part: Collider.Part) {
            guard let p = joint(i), let q = joint(j) else { return }
            out.append(Collider(a: p, b: q, radius: radius * t, part: part, velocityA: velocity(i), velocityB: velocity(j)))
        }
        if let ls, let rs, let lh, let rh {
            let width = min(hypot(ls.x - rs.x, ls.y - rs.y), max(hypot(lh.x - rh.x, lh.y - rh.y) * 1.4, 0.3 * t))
            let vs = average(velocity(BodyJoint.leftShoulder), velocity(BodyJoint.rightShoulder))
            let vh = average(velocity(BodyJoint.leftHip), velocity(BodyJoint.rightHip))
            out.append(Collider(a: mid(ls, rs), b: mid(lh, rh), radius: max(0.18 * t, width * 0.45), part: .torso, velocityA: vs, velocityB: vh))
        }
        if let le = joint(BodyJoint.leftEar), let re = joint(BodyJoint.rightEar) {
            let v = average(velocity(BodyJoint.leftEar), velocity(BodyJoint.rightEar))
            out.append(Collider(a: mid(le, re), b: mid(le, re), radius: max(0.6 * hypot(le.x - re.x, le.y - re.y), 0.15 * t), part: .head, velocityA: v, velocityB: v))
        } else if let nose = joint(BodyJoint.nose) {
            out.append(Collider(a: nose, b: nose, radius: 0.2 * t, part: .head, velocityA: velocity(BodyJoint.nose), velocityB: velocity(BodyJoint.nose)))
        }
        capsule(BodyJoint.leftShoulder, BodyJoint.leftElbow, 0.10, .upperArm(.left))
        capsule(BodyJoint.rightShoulder, BodyJoint.rightElbow, 0.10, .upperArm(.right))
        capsule(BodyJoint.leftElbow, BodyJoint.leftWrist, 0.08, .forearm(.left))
        capsule(BodyJoint.rightElbow, BodyJoint.rightWrist, 0.08, .forearm(.right))
        capsule(BodyJoint.leftWrist, BodyJoint.leftWrist, 0.09, .hand(.left))
        capsule(BodyJoint.rightWrist, BodyJoint.rightWrist, 0.09, .hand(.right))
        capsule(BodyJoint.leftHip, BodyJoint.leftKnee, 0.15, .thigh(.left))
        capsule(BodyJoint.rightHip, BodyJoint.rightKnee, 0.15, .thigh(.right))
        capsule(BodyJoint.leftKnee, BodyJoint.leftAnkle, 0.11, .shin(.left))
        capsule(BodyJoint.rightKnee, BodyJoint.rightAnkle, 0.11, .shin(.right))

        for i in 0..<17 { last[i] = joint(i) }
        return out
    }
}
