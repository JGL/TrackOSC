//
//  DangleChain.swift
//  CostumeCore
//
//  A chain of points pinned at one end: hair, a tail, a scarf. The first
//  point is held where the costume puts it; the rest fall under gravity,
//  trail behind movement, are pulled back towards their drawn shape
//  (strongly near the root, hardly at all at the tip) and keep their
//  distances from each other. Points are pushed out of the body's
//  colliders. Verlet integration at a fixed step.
//

import CoreGraphics
import Foundation

public struct DangleChain: Sendable {
    private var x: [CGPoint] = []          // current
    private var p: [CGPoint] = []          // previous step (velocity = x − p)
    private var lastTargets: [CGPoint] = []
    private var clock = StepClock()

    public init() {}

    public var isSeeded: Bool { !x.isEmpty }

    /// Put the chain back on its drawn shape, at rest.
    public mutating func reset() {
        x.removeAll(); p.removeAll(); lastTargets.removeAll()
        clock = StepClock()
    }

    /// Advance to this frame and return the points to draw.
    /// - Parameters:
    ///   - targets: where each point would be if the chain were rigid (the costume's placement of the drawn chain); the first is the pin.
    ///   - lengths: the distance to keep between consecutive points, already at the stage's scale.
    ///   - nodeRadius: each point's size for collisions.
    ///   - jumpLimit: a pin that moves further than this in one frame (a resize, a mirror flip) re-seats the chain.
    public mutating func step(targets: [CGPoint], lengths: [CGFloat], nodeRadius: CGFloat, deltaTime: CGFloat,
                              settings: PhysicsSettings, tuning: LayerTuning = LayerTuning(), pixelsPerMetre: CGFloat,
                              colliders: [Collider] = [], jumpLimit: CGFloat = .greatestFiniteMagnitude) -> [CGPoint] {
        let n = targets.count
        guard n >= 2, lengths.count == n - 1 else { return targets }
        let jumped = !lastTargets.isEmpty && hypot(targets[0].x - lastTargets[0].x, targets[0].y - lastTargets[0].y) > jumpLimit
        if x.count != n || jumped || x.contains(where: { !$0.x.isFinite || !$0.y.isFinite }) {
            x = targets; p = targets; lastTargets = targets
            clock = StepClock()
        }
        let steps = clock.advance(deltaTime)
        let h = PhysicsSettings.subStep
        let gravity = PhysicsSettings.realGravity * pixelsPerMetre * settings.gravity * tuning.gravity
        let stiffness = min(max(settings.stiffness * tuning.stiffness, 0), 4)
        let dampingAmount = min(max(settings.damping * tuning.damping, 0), 4)
        let keep = exp(-(0.3 + 5 * dampingAmount) * h)
        let total = lengths.reduce(0, +)

        for s in 0..<steps {
            // The rigid shape moves from last frame's place to this frame's over the frame's steps.
            let f = CGFloat(s + 1) / CGFloat(steps)
            func target(_ i: Int) -> CGPoint {
                CGPoint(x: lastTargets[i].x + (targets[i].x - lastTargets[i].x) * f, y: lastTargets[i].y + (targets[i].y - lastTargets[i].y) * f)
            }
            x[0] = target(0); p[0] = x[0]
            for i in 1..<n {
                let vx = (x[i].x - p[i].x) * keep, vy = (x[i].y - p[i].y) * keep
                p[i] = x[i]
                x[i].x += vx
                x[i].y += vy + gravity * h * h
                // Pull towards the drawn shape: firm at the root, loose at the tip.
                let along = 1 - CGFloat(i) / CGFloat(n)
                let pull = min(1, h * 40 * stiffness * along * along)
                let t = target(i)
                x[i].x += (t.x - x[i].x) * pull
                x[i].y += (t.y - x[i].y) * pull
            }
            for _ in 0..<4 {
                for i in 1..<n {
                    let dx = x[i].x - x[i - 1].x, dy = x[i].y - x[i - 1].y
                    let d = hypot(dx, dy)
                    guard d > 1e-9 else { continue }
                    let excess = (d - lengths[i - 1]) / d
                    // The pin does not move; otherwise the two ends share the correction.
                    let childShare: CGFloat = i == 1 ? 1 : 0.5
                    x[i].x -= dx * excess * childShare
                    x[i].y -= dy * excess * childShare
                    if i > 1 {
                        x[i - 1].x += dx * excess * 0.5
                        x[i - 1].y += dy * excess * 0.5
                    }
                }
            }
            // Never further from the pin than the chain is long.
            for i in 1..<n {
                let dx = x[i].x - x[0].x, dy = x[i].y - x[0].y
                let d = hypot(dx, dy)
                if d > total, d > 1e-9 { x[i].x = x[0].x + dx / d * total; x[i].y = x[0].y + dy / d * total }
            }
            if settings.collideWithBodies, !colliders.isEmpty {
                for i in 1..<n {
                    for collider in colliders {
                        guard let contact = collider.contact(point: x[i], radius: nodeRadius) else { continue }
                        x[i].x += contact.normal.x * contact.penetration
                        x[i].y += contact.normal.y * contact.penetration
                        // Relative to the surface: stop moving into it, and lose some sideways speed.
                        let rx = x[i].x - p[i].x - contact.surfaceVelocity.x * h
                        let ry = x[i].y - p[i].y - contact.surfaceVelocity.y * h
                        let normalPart = rx * contact.normal.x + ry * contact.normal.y
                        let tx = rx - normalPart * contact.normal.x, ty = ry - normalPart * contact.normal.y
                        p[i].x += normalPart * contact.normal.x + tx * 0.3
                        p[i].y += normalPart * contact.normal.y + ty * 0.3
                    }
                }
            }
        }
        lastTargets = targets
        return x
    }

    /// Resample a drawn line to `count` evenly spaced points.
    public static func resample(_ line: [CGPoint], count: Int) -> [CGPoint] {
        guard line.count >= 2, count >= 2 else { return line }
        return (0..<count).map { VisionFaceMap.sample(line, at: CGFloat($0) / CGFloat(count - 1)) }
    }
}
