//
//  PhysicsSettings.swift
//  CostumeCore
//
//  The sliders every physical part shares, and the fixed time step all of
//  them advance by. Physics here is deterministic: no clocks, no random
//  numbers that are not seeded, the same inputs always give the same
//  motion, at whatever rate the stage happens to be drawn.
//

import CoreGraphics
import Foundation

public struct PhysicsSettings: Sendable, Equatable {
    public var isEnabled = true
    /// Multiples of real gravity (9.81 m/s², with a torso taken as half a metre).
    public var gravity: CGFloat = 0.6
    /// 0 = rope, 1 = keeps its drawn shape firmly.
    public var stiffness: CGFloat = 0.3
    /// 0 = swings for a long time, 1 = settles at once.
    public var damping: CGFloat = 0.3
    /// How much speed a prop keeps when it bounces (0…1).
    public var bounce: CGFloat = 0.6
    public var collideWithBodies = true
    public var stageEdges = true

    public init() {}

    public static let subStep: CGFloat = 1.0 / 120
    public static let maxSubSteps = 8
    public static let realGravity: CGFloat = 9.81
}

/// Turns frame times of any length into whole fixed steps plus a remainder.
public struct StepClock: Sendable {
    private var accumulator: CGFloat = 0
    public init() {}

    /// The number of fixed steps to take for this frame, and (afterwards)
    /// how far between the last two steps the frame's moment falls.
    public mutating func advance(_ deltaTime: CGFloat) -> Int {
        accumulator += min(max(deltaTime, 0), 0.1)
        var steps = 0
        while accumulator >= PhysicsSettings.subStep - 1e-9, steps < PhysicsSettings.maxSubSteps {
            accumulator -= PhysicsSettings.subStep
            steps += 1
        }
        if steps == PhysicsSettings.maxSubSteps { accumulator = min(accumulator, PhysicsSettings.subStep) }
        return steps
    }

    /// 0…1: the fraction of a step left over (for blending the last two states when drawing).
    public var alpha: CGFloat { min(max(accumulator / PhysicsSettings.subStep, 0), 1) }
}

/// A small seeded generator (SplitMix64) so anything random is repeatable.
public struct SeededRandom: Sendable {
    private var state: UInt64
    public init(seed: UInt64) { state = seed &+ 0x9E37_79B9_7F4A_7C15 }

    public mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }

    /// Uniform in 0 ..< 1.
    public mutating func unit() -> CGFloat { CGFloat(next() >> 11) / CGFloat(1 << 53) }
}
