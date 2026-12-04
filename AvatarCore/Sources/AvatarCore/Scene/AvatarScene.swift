//
//  AvatarScene.swift
//  AvatarCore
//
//  A rigged figure in plain terms, whatever file it came from: one
//  skeleton, meshes whose points are already where they stand at rest,
//  materials, and pictures still in their encoded form. Nothing here
//  knows about RealityKit, so it can be built and tested headless.
//
//  The skeleton is rigid: each joint has a rest rotation and position in
//  the figure's own space and no scale. Whatever scaling the file's nodes
//  had is already in the points. So one array of joint rotations poses
//  everything, with ordinary skinning.
//

import Foundation
import simd

public struct AvatarScene: Sendable {
    public struct Joint: Sendable, Equatable {
        public var name: String
        /// Index of the parent joint, −1 for a root. Parents come before children.
        public var parent: Int
        /// The joint at rest in the figure's space.
        public var restRotation: simd_quatf
        public var restPosition: SIMD3<Float>
        /// The node of the file this joint stands for (what a VRM's bone map refers to).
        public var node: Int
    }

    public struct MorphTarget: Sendable {
        public var name: String
        /// How far each point moves at full weight, in the figure's space.
        public var offsets: [SIMD3<Float>]
    }

    public struct Primitive: Sendable {
        public var name: String
        public var positions: [SIMD3<Float>]
        public var normals: [SIMD3<Float>]
        public var uvs: [SIMD2<Float>]?
        public var indices: [UInt32]
        /// Four joints per point (indices into `joints`) and how much each one carries it; the weights add up to one.
        public var jointIndices: [SIMD4<UInt16>]
        public var jointWeights: [SIMD4<Float>]
        public var targets: [MorphTarget]
        public var material: Int?
        /// The file's mesh this came from (what a VRM's expressions refer to).
        public var mesh: Int
    }

    public enum AlphaMode: Sendable, Equatable {
        case opaque
        /// Cut out where the alpha is under the threshold.
        case mask(Float)
        case blend
    }

    public enum Wrap: Sendable, Equatable { case `repeat`, clamp, mirror }

    public struct Texture: Sendable, Equatable {
        /// Index into `images`.
        public var image: Int
        public var wrapS = Wrap.repeat
        public var wrapT = Wrap.repeat
        public var isSmooth = true
        public init(image: Int, wrapS: Wrap = .repeat, wrapT: Wrap = .repeat, isSmooth: Bool = true) {
            self.image = image; self.wrapS = wrapS; self.wrapT = wrapT; self.isSmooth = isSmooth
        }
    }

    public struct Material: Sendable {
        public var name = ""
        public var baseColour = SIMD4<Float>(1, 1, 1, 1)
        public var baseColourTexture: Texture?
        public var normalTexture: Texture?
        public var emissive = SIMD3<Float>(0, 0, 0)
        public var emissiveTexture: Texture?
        public var metallic: Float = 1
        public var roughness: Float = 1
        public var metallicRoughnessTexture: Texture?
        public var alpha = AlphaMode.opaque
        public var isDoubleSided = false
        /// The file asks for no lighting at all (KHR_materials_unlit).
        public var isUnlit = false
        /// A VRM toon material (MToon), which can only be approximated.
        public var isToon = false
        /// The file does not say whether the picture's transparency counts (Collada): cut out where it has any.
        public var cutsOutIfPictureIsTransparent = false
        public init() {}
    }

    public struct Image: Sendable {
        public var name: String
        public var mimeType: String?
        /// PNG, JPEG … bytes as they are in the file; nil if they could not be found.
        public var data: Data?
        public init(name: String, mimeType: String?, data: Data?) {
            self.name = name; self.mimeType = mimeType; self.data = data
        }
    }

    public var joints: [Joint] = []
    public var primitives: [Primitive] = []
    public var materials: [Material] = []
    public var images: [Image] = []
    /// What could not be read, was reduced or is only approximated.
    public var warnings: [String] = []
    /// File node → joint, for the nodes that became joints.
    public var jointOfNode: [Int: Int] = [:]

    public init() {}

    public var vertexCount: Int { primitives.reduce(0) { $0 + $1.positions.count } }
    public var triangleCount: Int { primitives.reduce(0) { $0 + $1.indices.count / 3 } }

    /// A path per joint ("Root/Hips/Spine"), unique, parents first: what the bone finder and the Rig tab read.
    public var jointPaths: [String] {
        var paths: [String] = []
        var taken: Set<String> = []
        for (index, joint) in joints.enumerated() {
            var name = joint.name.replacingOccurrences(of: "/", with: "_")
            if name.isEmpty { name = "node\(joint.node)" }
            var path = joint.parent >= 0 ? paths[joint.parent] + "/" + name : name
            if taken.contains(path) { path += "~\(index)" }
            taken.insert(path)
            paths.append(path)
        }
        return paths
    }

    /// Each joint's rest rotation and translation relative to its parent.
    public func localRest() -> (rotations: [simd_quatf], translations: [SIMD3<Float>]) {
        var rotations: [simd_quatf] = [], translations: [SIMD3<Float>] = []
        for joint in joints {
            if joint.parent < 0 {
                rotations.append(joint.restRotation)
                translations.append(joint.restPosition)
            } else {
                let parent = joints[joint.parent]
                rotations.append(simd_normalize(parent.restRotation.inverse * joint.restRotation))
                translations.append(parent.restRotation.inverse.act(joint.restPosition - parent.restPosition))
            }
        }
        return (rotations, translations)
    }

    /// Where every joint is when given these local rotations (the rest ones where nil).
    public func worldTransforms(localRotations: [simd_quatf]? = nil) -> (rotations: [simd_quatf], positions: [SIMD3<Float>]) {
        let rest = localRest()
        let local = localRotations ?? rest.rotations
        var rotations: [simd_quatf] = [], positions: [SIMD3<Float>] = []
        for (index, joint) in joints.enumerated() {
            if joint.parent < 0 {
                rotations.append(local[index])
                positions.append(rest.translations[index])
            } else {
                rotations.append(rotations[joint.parent] * local[index])
                positions.append(positions[joint.parent] + rotations[joint.parent].act(rest.translations[index]))
            }
        }
        return (rotations, positions)
    }

    /// A primitive's points under a pose, by ordinary linear blend skinning (what the renderer does; here for checking).
    public func skinned(_ primitive: Primitive, localRotations: [simd_quatf]? = nil, targetWeights: [Float] = []) -> [SIMD3<Float>] {
        let posed = worldTransforms(localRotations: localRotations)
        var out: [SIMD3<Float>] = []
        out.reserveCapacity(primitive.positions.count)
        for (v, rest) in primitive.positions.enumerated() {
            var point = rest
            for (t, weight) in targetWeights.enumerated() where t < primitive.targets.count && weight != 0 { point += primitive.targets[t].offsets[v] * weight }
            var sum = SIMD3<Float>.zero
            for k in 0..<4 {
                let weight = primitive.jointWeights[v][k]
                guard weight > 0 else { continue }
                let j = Int(primitive.jointIndices[v][k])
                let local = joints[j].restRotation.inverse.act(point - joints[j].restPosition)
                sum += (posed.positions[j] + posed.rotations[j].act(local)) * weight
            }
            out.append(sum)
        }
        return out
    }

    /// The box round every point at rest.
    public var bounds: (min: SIMD3<Float>, max: SIMD3<Float>)? {
        var low = SIMD3<Float>(repeating: .infinity), high = SIMD3<Float>(repeating: -.infinity)
        for primitive in primitives { for point in primitive.positions { low = simd_min(low, point); high = simd_max(high, point) } }
        return low.x.isFinite ? (low, high) : nil
    }
}
