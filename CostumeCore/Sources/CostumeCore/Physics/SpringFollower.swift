//
//  SpringFollower.swift
//  CostumeCore
//
//  Follow-through: a point that chases where the costume puts it on a
//  damped spring, so the part it carries lags behind, overshoots and
//  settles (a hat's bobble, a belly, an antenna).
//

import CoreGraphics
import Foundation

public struct SpringFollower: Sendable {
    private var x = CGPoint.zero
    private var v = CGPoint.zero
    private var lastTarget: CGPoint?
    private var clock = StepClock()

    public init() {}

    public mutating func reset() { lastTarget = nil; v = .zero; clock = StepClock() }

    /// Advance to this frame and return where the point is.
    /// Natural frequency 1…8 Hz with stiffness, damping ratio 0.1…1 with damping.
    public mutating func step(target: CGPoint, deltaTime: CGFloat, settings: PhysicsSettings, tuning: LayerTuning = LayerTuning(),
                              jumpLimit: CGFloat = .greatestFiniteMagnitude) -> CGPoint {
        guard let previous = lastTarget, hypot(target.x - previous.x, target.y - previous.y) <= jumpLimit, x.x.isFinite, x.y.isFinite else {
            x = target; v = .zero; lastTarget = target; clock = StepClock()
            return target
        }
        let steps = clock.advance(deltaTime)
        let h = PhysicsSettings.subStep
        let stiffness = min(max(settings.stiffness * tuning.stiffness, 0), 1)
        let damping = min(max(settings.damping * tuning.damping, 0), 1)
        let omega = 2 * CGFloat.pi * (1 + 7 * stiffness)
        let zeta = 0.1 + 0.9 * damping
        for s in 0..<steps {
            let f = CGFloat(s + 1) / CGFloat(steps)
            let t = CGPoint(x: previous.x + (target.x - previous.x) * f, y: previous.y + (target.y - previous.y) * f)
            v.x += h * (-omega * omega * (x.x - t.x) - 2 * zeta * omega * v.x)
            v.y += h * (-omega * omega * (x.y - t.y) - 2 * zeta * omega * v.y)
            x.x += h * v.x
            x.y += h * v.y
        }
        lastTarget = target
        return x
    }
}
