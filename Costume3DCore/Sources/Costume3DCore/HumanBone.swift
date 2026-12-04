//
//  HumanBone.swift
//  Costume3DCore
//
//  The bones of a humanoid, whatever a model calls its joints. The names
//  are VRM 1.0's humanoid bone names, so a VRM file's own bone map can be
//  handed over as plain strings.
//

import Foundation

public enum BodySide: String, Sendable, CaseIterable, Codable {
    case left, right
    public var other: BodySide { self == .left ? .right : .left }
}

public enum HumanBone: String, CaseIterable, Sendable, Codable {
    case hips, spine, chest, upperChest, neck, head, jaw, leftEye, rightEye
    case leftShoulder, leftUpperArm, leftLowerArm, leftHand
    case rightShoulder, rightUpperArm, rightLowerArm, rightHand
    case leftUpperLeg, leftLowerLeg, leftFoot, leftToes
    case rightUpperLeg, rightLowerLeg, rightFoot, rightToes
    case leftThumbMetacarpal, leftThumbProximal, leftThumbDistal
    case leftIndexProximal, leftIndexIntermediate, leftIndexDistal
    case leftMiddleProximal, leftMiddleIntermediate, leftMiddleDistal
    case leftRingProximal, leftRingIntermediate, leftRingDistal
    case leftLittleProximal, leftLittleIntermediate, leftLittleDistal
    case rightThumbMetacarpal, rightThumbProximal, rightThumbDistal
    case rightIndexProximal, rightIndexIntermediate, rightIndexDistal
    case rightMiddleProximal, rightMiddleIntermediate, rightMiddleDistal
    case rightRingProximal, rightRingIntermediate, rightRingDistal
    case rightLittleProximal, rightLittleIntermediate, rightLittleDistal

    /// What the 17-joint stream needs in order to move a model at all.
    public static let required: [HumanBone] = [.hips, .leftUpperArm, .leftLowerArm, .rightUpperArm, .rightLowerArm,
                                               .leftUpperLeg, .leftLowerLeg, .rightUpperLeg, .rightLowerLeg]

    public var side: BodySide? {
        if rawValue.hasPrefix("left") { return .left }
        if rawValue.hasPrefix("right") { return .right }
        return nil
    }

    /// The same bone on the other side (itself for the middle of the body).
    public var mirrored: HumanBone {
        guard let side else { return self }
        let rest = rawValue.dropFirst(side.rawValue.count)
        return HumanBone(rawValue: side.other.rawValue + rest) ?? self
    }

    /// "left" or "right" in front of a part name: `HumanBone(.left, "UpperArm")`.
    public init?(_ side: BodySide, _ part: String) { self.init(rawValue: side.rawValue + part) }

    public var isFinger: Bool { rawValue.contains("Thumb") || rawValue.contains("Index") || rawValue.contains("Middle") || rawValue.contains("Ring") || rawValue.contains("Little") }

    /// A name for people: "Left upper arm".
    public var label: String {
        var words: [String] = []
        var current = ""
        for character in rawValue {
            if character.isUppercase, !current.isEmpty { words.append(current); current = "" }
            current.append(character)
        }
        if !current.isEmpty { words.append(current) }
        let lowered = words.map { $0.lowercased() }
        return lowered.enumerated().map { $0.offset == 0 ? $0.element.prefix(1).uppercased() + $0.element.dropFirst() : $0.element }.joined(separator: " ")
    }

    /// VRM 0.x named the thumb's bones one further out: proximal, intermediate, distal.
    public static func fromVRM0(_ name: String) -> HumanBone? {
        var name = name
        for side in ["left", "right"] {
            if name == side + "ThumbProximal" { name = side + "ThumbMetacarpal" } else if name == side + "ThumbIntermediate" { name = side + "ThumbProximal" }
        }
        return HumanBone(rawValue: name)
    }
}
