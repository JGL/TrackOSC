//
//  GLTFSceneBuilder.swift
//  AvatarCore
//
//  A glTF document as a `SourceScene`: node transforms, skins, triangle
//  lists (strips and fans unrolled), the first four joint influences per
//  point (more are reduced to the strongest four), morph targets with
//  their names, materials and pictures.
//

import Foundation
import simd

extension GLTFAsset {
    static let unreadableExtensions: [String: String] = [
        "KHR_draco_mesh_compression": "Draco mesh compression",
        "EXT_meshopt_compression": "meshopt compression",
    ]

    public func sourceScene() throws -> SourceScene {
        for required in document.extensionsRequired ?? [] {
            if let what = Self.unreadableExtensions[required] { throw AvatarFileError.unsupported(what) }
        }
        var scene = SourceScene()
        let nodes = document.nodes ?? []

        // Nodes and who their parents are.
        var parents = [Int](repeating: -1, count: nodes.count)
        for (index, node) in nodes.enumerated() {
            for child in node.children ?? [] where child >= 0 && child < nodes.count && child != index && parents[child] < 0 { parents[child] = index }
        }
        for (index, node) in nodes.enumerated() {
            scene.nodes.append(SourceScene.Node(name: node.name ?? "", parent: parents[index], local: Self.localMatrix(node)))
        }
        // Only what the file's scene shows.
        var shown = [Bool](repeating: true, count: nodes.count)
        if let scenes = document.scenes, !scenes.isEmpty, let roots = scenes[safe: document.scene ?? 0]?.nodes ?? scenes[0].nodes {
            shown = [Bool](repeating: false, count: nodes.count)
            var stack = roots.filter { $0 >= 0 && $0 < nodes.count }
            while let next = stack.popLast() {
                guard !shown[next] else { continue }
                shown[next] = true
                stack.append(contentsOf: (nodes[next].children ?? []).filter { $0 >= 0 && $0 < nodes.count })
            }
        }

        for skin in document.skins ?? [] {
            var inverseBinds: [simd_float4x4] = []
            if let accessor = skin.inverseBindMatrices {
                do { inverseBinds = try matrices(accessor) } catch { scene.warnings.append("A skin's bind matrices could not be read, so its mesh may be out of place.") }
            }
            scene.skins.append(SourceScene.Skin(joints: skin.joints, inverseBinds: inverseBinds))
        }

        scene.images = (document.images ?? []).indices.map { index in
            do {
                let image = try image(index)
                return AvatarScene.Image(name: image.name ?? "image \(index)", mimeType: image.mimeType, data: image.data)
            } catch {
                scene.warnings.append("A picture could not be found: \((error as? AvatarFileError)?.errorDescription ?? error.localizedDescription)")
                return AvatarScene.Image(name: document.images?[index].name ?? "image \(index)", mimeType: document.images?[index].mimeType, data: nil)
            }
        }
        var approximations: Set<String> = []
        scene.materials = (document.materials ?? []).enumerated().map { material($1, index: $0, notes: &approximations) }
        scene.warnings.append(contentsOf: approximations.sorted())

        var converted: [Int: [SourceScene.Primitive]] = [:]
        var notes: Set<String> = []
        for (index, node) in nodes.enumerated() where shown[index] {
            guard let meshIndex = node.mesh, let mesh = document.meshes?[safe: meshIndex] else { continue }
            if converted[meshIndex] == nil { converted[meshIndex] = primitives(of: mesh, index: meshIndex, notes: &notes) }
            guard let primitives = converted[meshIndex], !primitives.isEmpty else { continue }
            let skin = node.skin.flatMap { scene.skins.indices.contains($0) ? $0 : nil }
            scene.meshes.append(SourceScene.Mesh(node: index, skin: skin, primitives: primitives, source: meshIndex))
        }
        scene.warnings.append(contentsOf: notes.sorted())
        return scene
    }

    static func localMatrix(_ node: GLTFDocument.Node) -> simd_float4x4 {
        if let m = node.matrix, m.count == 16 {
            return simd_float4x4(columns: (SIMD4<Float>(m[0], m[1], m[2], m[3]), SIMD4<Float>(m[4], m[5], m[6], m[7]), SIMD4<Float>(m[8], m[9], m[10], m[11]), SIMD4<Float>(m[12], m[13], m[14], m[15])))
        }
        var matrix = matrix_identity_float4x4
        if let r = node.rotation, r.count == 4 {
            let q = simd_quatf(ix: r[0], iy: r[1], iz: r[2], r: r[3])
            if simd_length(q) > 1e-6 { matrix = simd_float4x4(simd_normalize(q)) }
        }
        if let s = node.scale, s.count == 3 {
            matrix.columns.0 *= s[0]; matrix.columns.1 *= s[1]; matrix.columns.2 *= s[2]
        }
        if let t = node.translation, t.count == 3 { matrix.columns.3 = SIMD4<Float>(t[0], t[1], t[2], 1) }
        return matrix
    }

    // MARK: - Meshes

    private func primitives(of mesh: GLTFDocument.Mesh, index meshIndex: Int, notes: inout Set<String>) -> [SourceScene.Primitive] {
        var out: [SourceScene.Primitive] = []
        let meshNames = mesh.extras?["targetNames"]?.array?.compactMap(\.string)
        for (k, primitive) in mesh.primitives.enumerated() {
            if primitive.extensions?["KHR_draco_mesh_compression"] != nil {
                notes.insert("Some meshes use Draco compression, which cannot be read, and are missing.")
                continue
            }
            let mode = primitive.mode ?? 4
            guard mode >= 4, mode <= 6 else {
                notes.insert("Points and lines in the file are not shown.")
                continue
            }
            guard let positionAccessor = primitive.attributes["POSITION"] else { continue }
            do {
                var result = SourceScene.Primitive()
                result.name = (mesh.name ?? "mesh \(meshIndex)") + (mesh.primitives.count > 1 ? " \(k)" : "")
                result.positions = try vectors3(positionAccessor)
                let count = result.positions.count
                guard count > 0 else { continue }
                var list: [UInt32]
                if let indexAccessor = primitive.indices { list = try integers(indexAccessor).values } else { list = (0..<UInt32(count)).map { $0 } }
                switch mode {
                case 5:   // strip: each new point makes a triangle with the two before, winding turn about
                    var triangles: [UInt32] = []
                    if list.count >= 3 { for i in 2..<list.count { triangles += i % 2 == 0 ? [list[i - 2], list[i - 1], list[i]] : [list[i - 1], list[i - 2], list[i]] } }
                    list = triangles
                case 6:   // fan: every triangle shares the first point
                    var triangles: [UInt32] = []
                    if list.count >= 3 { for i in 2..<list.count { triangles += [list[0], list[i - 1], list[i]] } }
                    list = triangles
                default: break
                }
                result.indices = list
                if let accessor = primitive.attributes["NORMAL"], let normals = try? vectors3(accessor), normals.count == count { result.normals = normals }
                let material = primitive.material.flatMap { document.materials?[safe: $0] }
                let set = material?.pbrMetallicRoughness?.baseColorTexture?.texCoord ?? 0
                if let accessor = primitive.attributes["TEXCOORD_\(set)"] ?? primitive.attributes["TEXCOORD_0"], let uvs = try? vectors2(accessor), uvs.count == count { result.uvs = uvs }
                if let jointAccessor = primitive.attributes["JOINTS_0"], let weightAccessor = primitive.attributes["WEIGHTS_0"] {
                    let joints = try integers(jointAccessor), weights = try numbers(weightAccessor)
                    if joints.components == 4, weights.components == 4, joints.values.count == count * 4, weights.values.count == count * 4 {
                        var extraJoints: [UInt32]?, extraWeights: [Float]?
                        if let j1 = primitive.attributes["JOINTS_1"], let w1 = primitive.attributes["WEIGHTS_1"], let j = try? integers(j1), let w = try? numbers(w1),
                           j.components == 4, w.components == 4, j.values.count == count * 4, w.values.count == count * 4 {
                            extraJoints = j.values; extraWeights = w.values
                            if w.values.contains(where: { $0 > 0.001 }) { notes.insert("Some points are carried by more than four joints; the strongest four are kept.") }
                        }
                        var outJoints: [SIMD4<UInt16>] = [], outWeights: [SIMD4<Float>] = []
                        outJoints.reserveCapacity(count); outWeights.reserveCapacity(count)
                        for v in 0..<count {
                            let o = v * 4
                            if let extraJoints, let extraWeights {
                                var all: [(joint: UInt32, weight: Float)] = (0..<4).map { (joints.values[o + $0], weights.values[o + $0]) } + (0..<4).map { (extraJoints[o + $0], extraWeights[o + $0]) }
                                all.sort { $0.weight > $1.weight }
                                outJoints.append(SIMD4<UInt16>(UInt16(clamping: all[0].joint), UInt16(clamping: all[1].joint), UInt16(clamping: all[2].joint), UInt16(clamping: all[3].joint)))
                                outWeights.append(SIMD4<Float>(all[0].weight, all[1].weight, all[2].weight, all[3].weight))
                            } else {
                                outJoints.append(SIMD4<UInt16>(UInt16(clamping: joints.values[o]), UInt16(clamping: joints.values[o + 1]), UInt16(clamping: joints.values[o + 2]), UInt16(clamping: joints.values[o + 3])))
                                outWeights.append(SIMD4<Float>(weights.values[o], weights.values[o + 1], weights.values[o + 2], weights.values[o + 3]))
                            }
                        }
                        result.joints = outJoints
                        result.weights = outWeights
                    }
                }
                let names = primitive.extras?["targetNames"]?.array?.compactMap(\.string) ?? meshNames
                for (t, target) in (primitive.targets ?? []).enumerated() {
                    let name = names?[safe: t] ?? "target \(t)"
                    if let accessor = target["POSITION"], let offsets = try? vectors3(accessor), offsets.count == count {
                        result.targets.append(SourceScene.Target(name: name, offsets: offsets))
                    } else {
                        // Keep the numbering: expressions refer to targets by position.
                        result.targets.append(SourceScene.Target(name: name, offsets: [SIMD3<Float>](repeating: .zero, count: count)))
                    }
                }
                result.material = primitive.material
                out.append(result)
            } catch {
                notes.insert("Part of a mesh could not be read and is missing (\((error as? AvatarFileError)?.errorDescription ?? error.localizedDescription))")
            }
        }
        return out
    }

    // MARK: - Materials

    private func texture(_ info: GLTFDocument.TextureInfo?, notes: inout Set<String>) -> AvatarScene.Texture? {
        guard let info, let texture = document.textures?[safe: info.index] else { return nil }
        if let transform = info.extensions?["KHR_texture_transform"] {
            let scale = transform["scale"]?.array?.compactMap(\.float) ?? [1, 1], offset = transform["offset"]?.array?.compactMap(\.float) ?? [0, 0]
            if scale != [1, 1] || offset != [0, 0] || (transform["rotation"]?.float ?? 0) != 0 { notes.insert("Some pictures are meant to be shifted or scaled on the surface, which is not done.") }
        }
        // WebP is read; Basis (KTX2) is not, but its picture is still named so the failure can be reported.
        let source = texture.source ?? texture.extensions?["EXT_texture_webp"]?["source"]?.int ?? texture.extensions?["KHR_texture_basisu"]?["source"]?.int
        guard let source, (document.images ?? []).indices.contains(source) else { return nil }
        var out = AvatarScene.Texture(image: source)
        if let sampler = texture.sampler.flatMap({ document.samplers?[safe: $0] }) {
            func wrap(_ value: Int?) -> AvatarScene.Wrap { value == 33071 ? .clamp : (value == 33648 ? .mirror : .repeat) }
            out.wrapS = wrap(sampler.wrapS)
            out.wrapT = wrap(sampler.wrapT)
            out.isSmooth = sampler.magFilter != 9728
        }
        return out
    }

    private func material(_ source: GLTFDocument.Material, index: Int, notes: inout Set<String>) -> AvatarScene.Material {
        var out = AvatarScene.Material()
        out.name = source.name ?? "material \(index)"
        if let pbr = source.pbrMetallicRoughness {
            if let c = pbr.baseColorFactor, c.count == 4 { out.baseColour = SIMD4<Float>(c[0], c[1], c[2], c[3]) }
            out.baseColourTexture = texture(pbr.baseColorTexture, notes: &notes)
            out.metallic = pbr.metallicFactor ?? 1
            out.roughness = pbr.roughnessFactor ?? 1
            out.metallicRoughnessTexture = texture(pbr.metallicRoughnessTexture, notes: &notes)
        }
        out.normalTexture = texture(source.normalTexture, notes: &notes)
        out.emissiveTexture = texture(source.emissiveTexture, notes: &notes)
        if let e = source.emissiveFactor, e.count == 3 { out.emissive = SIMD3<Float>(e[0], e[1], e[2]) }
        switch source.alphaMode {
        case "MASK": out.alpha = .mask(source.alphaCutoff ?? 0.5)
        case "BLEND": out.alpha = .blend
        default: out.alpha = .opaque
        }
        out.isDoubleSided = source.doubleSided ?? false
        out.isUnlit = source.extensions?["KHR_materials_unlit"] != nil
        // VRM's toon material: 1.0 marks the material itself, 0.x lists shaders by material at the top of the file.
        if source.extensions?["VRMC_materials_mtoon"] != nil { out.isToon = true }
        if let shader = document.extensions?["VRM"]?["materialProperties"]?[index]?["shader"]?.string, shader.contains("MToon") { out.isToon = true }
        return out
    }
}
