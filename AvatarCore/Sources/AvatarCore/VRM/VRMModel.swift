//
//  VRMModel.swift
//  AvatarCore
//
//  What a VRM file adds to its glTF, read from either version of the
//  format into one shape (VRM 1.0's names and conventions): which node is
//  which bone, the expressions, the spring bones for hair and clothes
//  with their colliders, and who made the model and on what terms.
//

import Foundation
import simd

public struct VRMModel: Sendable {
    public enum Version: String, Sendable { case v0 = "0.x", v1 = "1.0" }

    public struct Meta: Sendable, Equatable {
        public var name = ""
        public var version = ""
        public var authors: [String] = []
        public var contact = ""
        public var copyright = ""
        public var references: [String] = []
        /// The licence the model is under, as a link (VRM 1.0's licence page, or the model's own).
        public var licenceURL = ""
        public var otherLicenceURL = ""
        /// The model's terms of use in the file's own order, as label and value, for showing to a person.
        public var terms: [Term] = []
        /// The picture of the model, as an image index.
        public var thumbnailImage: Int?
        public init() {}
    }

    public struct Term: Sendable, Equatable, Identifiable {
        public var label: String
        public var value: String
        public var id: String { label }
        public init(_ label: String, _ value: String) { self.label = label; self.value = value }
    }

    public struct MorphBind: Sendable, Equatable {
        /// The file's mesh number and the morph target's position in it.
        public var mesh: Int
        public var target: Int
        /// 0 to 1.
        public var weight: Float
    }

    public struct Expression: Sendable, Equatable {
        /// VRM 1.0's name for a preset ("aa", "blink", "happy" …), or the model's own name for a custom one.
        public var name: String
        public var isPreset: Bool
        public var binds: [MorphBind]
        /// Either fully on or off.
        public var isBinary = false
    }

    public struct SpringJoint: Sendable, Equatable {
        public var node: Int
        public var hitRadius: Float
        public var stiffness: Float
        public var gravityPower: Float
        public var gravityDirection: SIMD3<Float>
        public var drag: Float
    }

    /// One chain, root first; each joint swings towards the next.
    public struct Spring: Sendable, Equatable {
        public var name: String
        public var joints: [SpringJoint]
        public var colliderGroups: [Int]
        /// A node whose movement the chain ignores (so walking does not blow the hair back); nil for the world.
        public var centre: Int?
    }

    public enum ColliderShape: Sendable, Equatable {
        case sphere(offset: SIMD3<Float>, radius: Float)
        case capsule(offset: SIMD3<Float>, radius: Float, tail: SIMD3<Float>)
    }

    public struct Collider: Sendable, Equatable {
        public var node: Int
        public var shape: ColliderShape
    }

    public struct ColliderGroup: Sendable, Equatable {
        public var name: String
        /// Indices into `colliders`.
        public var colliders: [Int]
    }

    public var version: Version
    public var specVersion = ""
    public var meta = Meta()
    /// VRM 1.0 bone name → node.
    public var humanoid: [String: Int] = [:]
    public var expressions: [Expression] = []
    public var springs: [Spring] = []
    public var colliders: [Collider] = []
    public var colliderGroups: [ColliderGroup] = []
    /// "bone" or "expression": how the eyes are meant to be turned.
    public var lookAtKind = ""
    public var hasNodeConstraints = false
    public var warnings: [String] = []

    public init(version: Version) { self.version = version }

    public func expression(_ name: String) -> Expression? { expressions.first { $0.name == name } }

    /// Every node the model refers to (so each can be given a joint).
    public var referencedNodes: Set<Int> {
        var nodes = Set(humanoid.values)
        for spring in springs {
            nodes.formUnion(spring.joints.map(\.node))
            if let centre = spring.centre { nodes.insert(centre) }
        }
        nodes.formUnion(colliders.map(\.node))
        return nodes
    }

    /// Read whichever VRM extension the document carries; nil if it is not a VRM.
    public static func read(_ document: GLTFDocument) -> VRMModel? {
        if let one = document.extensions?["VRMC_vrm"] { return VRM1Parser.parse(one, springBone: document.extensions?["VRMC_springBone"], document: document) }
        if let zero = document.extensions?["VRM"] { return VRM0Parser.parse(zero, document: document) }
        return nil
    }

    /// The required bones a model must state (the specification's list); those missing are worth a warning.
    static let requiredBones = ["hips", "spine", "head", "leftUpperArm", "leftLowerArm", "leftHand", "rightUpperArm", "rightLowerArm", "rightHand",
                                "leftUpperLeg", "leftLowerLeg", "leftFoot", "rightUpperLeg", "rightLowerLeg", "rightFoot"]

    mutating func checkBones(nodeCount: Int) {
        humanoid = humanoid.filter { $0.value >= 0 && $0.value < nodeCount }
        let missing = Self.requiredBones.filter { humanoid[$0] == nil }
        if !missing.isEmpty { warnings.append("The model's own bone list leaves out: " + missing.joined(separator: ", ") + ".") }
    }
}
