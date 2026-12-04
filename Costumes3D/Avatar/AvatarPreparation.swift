//
//  AvatarPreparation.swift
//  TrackOSC 3D Costumes (macOS)
//
//  A glTF, GLB, VRM or Collada file made ready to wear: read and baked by
//  AvatarCore (Collada through SceneKit), its pictures decoded, and one
//  skinned RealityKit mesh built from it, all away from the main actor.
//  The result is shared by everyone wearing the model.
//

import AppKit
import AvatarCore
import Costume3DCore
import Foundation
import ImageIO
import RealityKit
import simd

/// What the Rig tab says about a model file: who made it and on what terms, and what is in it.
struct AvatarAbout: Equatable {
    var format = ""
    var name = ""
    var version = ""
    var authors: [String] = []
    var copyright = ""
    var contact = ""
    var references: [String] = []
    var licenceURL = ""
    var otherLicenceURL = ""
    var terms: [VRMModel.Term] = []
    var generator = ""
    var contents = ""
    var hasToonMaterials = false

    /// Whether the file says anything about itself worth a box of its own.
    var saysAnything: Bool {
        !(name.isEmpty && authors.isEmpty && copyright.isEmpty && contact.isEmpty && references.isEmpty && licenceURL.isEmpty && otherLicenceURL.isEmpty && terms.isEmpty && generator.isEmpty)
    }
}

/// A picture out of a model file, decoded.
struct AvatarPicture: @unchecked Sendable {
    var image: CGImage
    /// Some of it is see-through.
    var hasTransparency: Bool
}

/// A model file read, baked and decoded: everything but the RealityKit resources.
struct LoadedAvatar: Sendable {
    var scene: AvatarScene
    var statedBones: [String: Int]
    var about: AvatarAbout
    var pictures: [AvatarPicture?]
}

@MainActor
final class PreparedAvatar {
    let mesh: MeshResource
    /// One per material of the file and a plain one at the end, as drawn (toon materials flat) and as lit by the stage.
    let flatMaterials: [any RealityKit.Material]
    let shadedMaterials: [any RealityKit.Material]
    let rest: RestPose
    let statedBones: [String: Int]
    let about: AvatarAbout
    let warnings: [String]
    /// Head to toe at rest in the file's own units, for a model with no skeleton to find.
    let height: Float
    let lowest: Float
    let jointCount: Int
    let localTranslations: [SIMD3<Float>]

    init(mesh: MeshResource, flatMaterials: [any RealityKit.Material], shadedMaterials: [any RealityKit.Material], loaded: LoadedAvatar, warnings: [String]) {
        self.mesh = mesh
        self.flatMaterials = flatMaterials
        self.shadedMaterials = shadedMaterials
        let local = loaded.scene.localRest()
        rest = RestPose(paths: loaded.scene.jointPaths, parents: loaded.scene.joints.map(\.parent), localRotations: local.rotations, localTranslations: local.translations)
        localTranslations = local.translations
        statedBones = loaded.statedBones
        about = loaded.about
        self.warnings = warnings
        jointCount = loaded.scene.joints.count
        let bounds = loaded.scene.bounds
        height = max(1e-4, (bounds?.max.y ?? 1.7) - (bounds?.min.y ?? 0))
        lowest = bounds?.min.y ?? 0
    }

    /// The materials to wear: toon ones flat or lit, and with the hidden side swapped when the stage is mirrored.
    func materials(shaded: Bool, mirrored: Bool) -> [any RealityKit.Material] {
        let set = shaded ? shadedMaterials : flatMaterials
        return mirrored ? set.map(AvatarMaterials.insideOut) : set
    }

    enum PreparationError: LocalizedError {
        case tooManyJoints(Int)
        var errorDescription: String? {
            switch self {
            case .tooManyJoints(let count): "The model has \(count) joints, more than can be shown."
            }
        }
    }

    nonisolated static let avatarExtensions: Set<String> = ["vrm", "glb", "gltf", "dae"]
    /// Pictures larger than this on a side are made smaller as they are read.
    nonisolated static let largestPicture = 2048

    /// Read a file and make it ready. Throws what went wrong in words a person can use.
    static func prepare(url: URL) async throws -> PreparedAvatar {
        let loaded = try await Task.detached(priority: .userInitiated) { try load(url: url) }.value
        let mesh = try await buildMesh(loaded.scene)
        var warnings = loaded.scene.warnings
        let materials = await AvatarMaterials.make(scene: loaded.scene, pictures: loaded.pictures, warnings: &warnings)
        return PreparedAvatar(mesh: mesh, flatMaterials: materials.flat, shadedMaterials: materials.shaded, loaded: loaded, warnings: warnings)
    }

    // MARK: - Reading

    nonisolated static func load(url: URL) throws -> LoadedAvatar {
        let kind = url.pathExtension.lowercased()
        let file: AvatarFile
        var about = AvatarAbout()
        if kind == "dae" {
            file = try ColladaLoader.load(url: url)
            about.format = "Collada"
        } else {
            file = try AvatarFile(contentsOf: url)
            about.format = file.vrm.map { "VRM \($0.version.rawValue)" } ?? (kind == "gltf" ? "glTF" : "GLB")
        }
        if let vrm = file.vrm {
            about.name = vrm.meta.name
            about.version = vrm.meta.version
            about.authors = vrm.meta.authors
            about.copyright = vrm.meta.copyright
            about.contact = vrm.meta.contact
            about.references = vrm.meta.references
            about.licenceURL = vrm.meta.licenceURL
            about.otherLicenceURL = vrm.meta.otherLicenceURL
            about.terms = vrm.meta.terms
        }
        about.generator = file.generator ?? ""
        let scene = file.scene
        var parts = ["\(scene.joints.count) joint\(scene.joints.count == 1 ? "" : "s")", "\(scene.triangleCount.formatted()) triangles", "\(scene.materials.count) material\(scene.materials.count == 1 ? "" : "s")"]
        if let vrm = file.vrm {
            if !vrm.expressions.isEmpty { parts.append("\(vrm.expressions.count) expressions") }
            if !vrm.springs.isEmpty { parts.append("\(vrm.springs.count) spring chain\(vrm.springs.count == 1 ? "" : "s")") }
        }
        about.contents = parts.joined(separator: ", ")
        about.hasToonMaterials = scene.materials.contains { $0.isToon }

        // Only the pictures a material uses are decoded.
        var used: Set<Int> = []
        for material in scene.materials {
            for texture in [material.baseColourTexture, material.normalTexture, material.emissiveTexture, material.metallicRoughnessTexture] { if let texture { used.insert(texture.image) } }
        }
        let pictures: [AvatarPicture?] = scene.images.indices.map { index in
            guard used.contains(index), let data = scene.images[index].data else { return nil }
            return decode(data)
        }
        var light = scene
        // The encoded pictures are not needed again.
        for index in light.images.indices { light.images[index].data = nil }
        return LoadedAvatar(scene: light, statedBones: file.statedBones, about: about, pictures: pictures)
    }

    nonisolated static func decode(_ data: Data) -> AvatarPicture? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
        let width = properties?[kCGImagePropertyPixelWidth] as? Int ?? 0, height = properties?[kCGImagePropertyPixelHeight] as? Int ?? 0
        var image: CGImage?
        if max(width, height) > largestPicture {
            let options: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: largestPicture, kCGImageSourceShouldCacheImmediately: true]
            image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
        }
        if image == nil { image = CGImageSourceCreateImageAtIndex(source, 0, [kCGImageSourceShouldCacheImmediately: true] as CFDictionary) }
        guard let image else { return nil }
        return AvatarPicture(image: image, hasTransparency: hasTransparency(image))
    }

    /// Whether any of a picture is noticeably see-through, judged on a small copy.
    nonisolated static func hasTransparency(_ image: CGImage) -> Bool {
        switch image.alphaInfo {
        case .none, .noneSkipFirst, .noneSkipLast: return false
        default: break
        }
        let side = 64
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        let found: Bool = pixels.withUnsafeMutableBytes { buffer in
            guard let context = CGContext(data: buffer.baseAddress, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4, space: CGColorSpaceCreateDeviceRGB(),
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            context.interpolationQuality = .low
            context.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
            var index = 3
            while index < buffer.count { if buffer[index] < 245 { return true }; index += 4 }
            return false
        }
        return found
    }

    // MARK: - The mesh

    /// One mesh resource: a part per primitive, all on one skeleton.
    nonisolated static func buildMesh(_ scene: AvatarScene) async throws -> MeshResource {
        guard scene.joints.count <= 65_000 else { throw PreparationError.tooManyJoints(scene.joints.count) }
        let local = scene.localRest()
        var joints: [MeshResource.Skeleton.Joint] = []
        joints.reserveCapacity(scene.joints.count)
        for (index, joint) in scene.joints.enumerated() {
            let world = Transform(scale: SIMD3<Float>(repeating: 1), rotation: joint.restRotation, translation: joint.restPosition).matrix
            joints.append(.init(name: "j\(index)", parentIndex: joint.parent >= 0 ? joint.parent : nil, inverseBindPoseMatrix: world.inverse,
                                restPoseTransform: Transform(scale: SIMD3<Float>(repeating: 1), rotation: local.rotations[index], translation: local.translations[index])))
        }
        let skeleton = MeshResource.Skeleton(id: "skeleton", joints: joints)
        let plain = scene.materials.count   // the material for parts that name none
        var parts: [MeshResource.Part] = []
        for (index, primitive) in scene.primitives.enumerated() {
            var part = MeshResource.Part(id: "part-\(index)", materialIndex: primitive.material ?? plain)
            part.positions = MeshBuffers.Positions(primitive.positions)
            part.normals = MeshBuffers.Normals(primitive.normals)
            // RealityKit counts a picture's rows from the bottom; glTF and SceneKit from the top.
            if let uvs = primitive.uvs { part.textureCoordinates = MeshBuffers.TextureCoordinates(uvs.map { SIMD2<Float>($0.x, 1 - $0.y) }) }
            part.triangleIndices = MeshBuffers.TriangleIndices(primitive.indices)
            var influences: [MeshJointInfluence] = []
            influences.reserveCapacity(primitive.positions.count * 4)
            for v in primitive.positions.indices {
                let j = primitive.jointIndices[v], w = primitive.jointWeights[v]
                for k in 0..<4 { influences.append(MeshJointInfluence(jointIndex: Int(j[k]), weight: w[k])) }
            }
            part.skeletonID = skeleton.id
            part.jointInfluences = MeshResource.JointInfluences(influences: MeshBuffers.JointInfluences(influences), influencesPerVertex: 4)
            parts.append(part)
        }
        var contents = MeshResource.Contents()
        contents.skeletons = MeshSkeletonCollection([skeleton])
        contents.models = MeshModelCollection([MeshResource.Model(id: "model", parts: parts)])
        contents.instances = MeshInstanceCollection([MeshResource.Instance(id: "instance", model: "model")])
        return try await MeshResource(from: contents)
    }
}
