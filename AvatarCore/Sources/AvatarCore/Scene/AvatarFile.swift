//
//  AvatarFile.swift
//  AvatarCore
//
//  One call from a file to a figure: read a .glb, .vrm or .gltf, bake it,
//  and say what the file itself states about its bones.
//

import Foundation

public struct AvatarFile: Sendable {
    public var scene: AvatarScene
    public var vrm: VRMModel?
    /// The tool that wrote the file, as the file says.
    public var generator: String?

    public init(scene: AvatarScene, vrm: VRMModel? = nil, generator: String? = nil) {
        self.scene = scene
        self.vrm = vrm
        self.generator = generator
    }

    public init(contentsOf url: URL) throws {
        try self.init(asset: try GLTFAsset(contentsOf: url))
    }

    public init(glb data: Data) throws {
        try self.init(asset: try GLTFAsset(glb: data))
    }

    public init(asset: GLTFAsset) throws {
        let vrm = VRMModel.read(asset.document)
        var source = try asset.sourceScene()
        if let vrm { source.keptNodes = vrm.referencedNodes }
        var scene = source.bake()
        guard !scene.primitives.isEmpty else { throw AvatarFileError.nothingToShow }
        if let vrm {
            scene.warnings.append(contentsOf: vrm.warnings)
            if vrm.hasNodeConstraints { scene.warnings.append("The model has helper bones meant to follow others (node constraints); they keep their rest pose.") }
        }
        self.init(scene: scene, vrm: vrm, generator: asset.document.asset?.generator)
    }

    /// The bones the file itself names (a VRM's list), as bone name → joint of the scene.
    public var statedBones: [String: Int] {
        guard let vrm else { return [:] }
        var out: [String: Int] = [:]
        for (bone, node) in vrm.humanoid { if let joint = scene.jointOfNode[node] { out[bone] = joint } }
        return out
    }
}
