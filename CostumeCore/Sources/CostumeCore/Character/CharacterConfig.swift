//
//  CharacterConfig.swift
//  CostumeCore
//
//  The `char_cfg.yaml` of a Meta Animated Drawings character
//  (github.com/facebookresearch/AnimatedDrawings, MIT): the size of the
//  texture and mask, and a skeleton of sixteen named joints with their
//  parents and pixel positions (origin top-left). "left" and "right" are
//  the character's own, as drawn facing the viewer.
//

import CoreGraphics
import Foundation

public enum ADJoint: String, CaseIterable, Sendable {
    case root, hip, torso, neck
    case right_shoulder, right_elbow, right_hand
    case left_shoulder, left_elbow, left_hand
    case right_hip, right_knee, right_foot
    case left_hip, left_knee, left_foot

    public var parent: ADJoint? {
        switch self {
        case .root: nil
        case .hip: .root
        case .torso: .hip
        case .neck: .torso
        case .right_shoulder, .left_shoulder: .torso
        case .right_elbow: .right_shoulder
        case .right_hand: .right_elbow
        case .left_elbow: .left_shoulder
        case .left_hand: .left_elbow
        case .right_hip, .left_hip: .root
        case .right_knee: .right_hip
        case .right_foot: .right_knee
        case .left_knee: .left_hip
        case .left_foot: .left_knee
        }
    }

    /// A name for people ("Left elbow").
    public var label: String {
        let words = rawValue.split(separator: "_").map(String.init)
        return words.enumerated().map { $0.offset == 0 ? $0.element.capitalized : $0.element }.joined(separator: " ")
    }
}

public struct ADSkeletonJoint: Sendable, Equatable {
    public var name: String
    public var parent: String?
    public var loc: CGPoint
    public init(name: String, parent: String?, loc: CGPoint) { self.name = name; self.parent = parent; self.loc = loc }
}

public enum CharacterError: Error, LocalizedError, Equatable {
    case missingFile(String)
    case unreadable(String)
    case badConfig(String)
    case emptyMask

    public var errorDescription: String? {
        switch self {
        case .missingFile(let name): "The character folder has no \(name)."
        case .unreadable(let name): "\(name) could not be read."
        case .badConfig(let why): "char_cfg.yaml: \(why)"
        case .emptyMask: "The mask is empty: nothing in mask.png is brighter than mid-grey."
        }
    }
}

public struct ADCharacterConfig: Sendable, Equatable {
    public var width: Int
    public var height: Int
    public var skeleton: [ADSkeletonJoint]

    public init(width: Int, height: Int, skeleton: [ADSkeletonJoint]) {
        self.width = width; self.height = height; self.skeleton = skeleton
    }

    /// A config from the sixteen joints' positions, in Animated Drawings' own order.
    public init(width: Int, height: Int, joints: [ADJoint: CGPoint]) {
        self.width = width
        self.height = height
        skeleton = ADJoint.allCases.compactMap { joint in
            joints[joint].map { ADSkeletonJoint(name: joint.rawValue, parent: joint.parent?.rawValue, loc: $0) }
        }
    }

    public init(yaml: String) throws {
        let root: YAMLValue
        do { root = try MiniYAML.parse(yaml) } catch let error as YAMLError { throw CharacterError.badConfig(error.errorDescription ?? "unreadable") }
        guard let w = root["width"]?.number, let h = root["height"]?.number, w >= 1, h >= 1 else {
            throw CharacterError.badConfig("it needs a width and a height")
        }
        guard let entries = root["skeleton"]?.items, !entries.isEmpty else { throw CharacterError.badConfig("it needs a skeleton list") }
        var joints: [ADSkeletonJoint] = []
        for entry in entries {
            guard let name = entry["name"]?.text, let loc = entry["loc"]?.items, loc.count == 2, let x = loc[0].number, let y = loc[1].number else {
                throw CharacterError.badConfig("every joint needs a name and a loc of two numbers")
            }
            joints.append(ADSkeletonJoint(name: name, parent: entry["parent"]?.text, loc: CGPoint(x: x, y: y)))
        }
        for joint in joints {
            if let parent = joint.parent, !joints.contains(where: { $0.name == parent }) {
                throw CharacterError.badConfig("\u{201C}\(joint.name)\u{201D} names a parent, \u{201C}\(parent)\u{201D}, that is not in the skeleton")
            }
        }
        width = Int(w)
        height = Int(h)
        skeleton = joints
    }

    public func location(_ joint: ADJoint) -> CGPoint? { skeleton.first { $0.name == joint.rawValue }?.loc }

    /// The file as PyYAML writes it (block style, keys sorted), which is what Meta's tools read and write.
    public func yamlString() -> String {
        func number(_ v: CGFloat) -> String { v == v.rounded() ? String(Int(v)) : String(Double((v * 100).rounded() / 100)) }
        var out = "height: \(height)\nskeleton:\n"
        for joint in skeleton {
            out += "- loc:\n  - \(number(joint.loc.x))\n  - \(number(joint.loc.y))\n  name: \(joint.name)\n  parent: \(joint.parent ?? "null")\n"
        }
        out += "width: \(width)\n"
        return out
    }
}
