//
//  ColladaLoader.swift
//  TrackOSC 3D Costumes (macOS)
//
//  Collada (.dae), as Mixamo's downloads are, read through SceneKit and
//  handed on in AvatarCore's terms. SceneKit is used for nothing else and
//  nowhere else: the file is read as bytes, its nodes, skins, meshes and
//  materials are copied out as plain numbers, and the SceneKit scene is
//  dropped. Units and the up axis are left as the file has them; the
//  solver does not mind either.
//

import AppKit
import AvatarCore
import Foundation
import SceneKit
import simd

enum ColladaLoader {
    enum ColladaError: LocalizedError {
        case unreadable(String)
        var errorDescription: String? {
            switch self {
            case .unreadable(let why): "The Collada file could not be read: \(why)"
            }
        }
    }

    static func load(url: URL) throws -> AvatarFile {
        let data = try Data(contentsOf: url)
        guard let source = SCNSceneSource(data: data, options: nil) else { throw ColladaError.unreadable("it is not a scene SceneKit knows.") }
        let scene: SCNScene
        do {
            scene = try source.scene(options: [.animationImportPolicy: SCNSceneSource.AnimationImportPolicy.doNotPlay])
        } catch {
            throw ColladaError.unreadable(error.localizedDescription)
        }
        var out = SourceScene()
        let folder = url.deletingLastPathComponent()

        // Nodes, parents first.
        var indexOf: [ObjectIdentifier: Int] = [:]
        var nodes: [SCNNode] = []
        func walk(_ node: SCNNode, parent: Int) {
            let index = nodes.count
            indexOf[ObjectIdentifier(node)] = index
            nodes.append(node)
            out.nodes.append(.init(name: node.name ?? "", parent: parent, local: node.simdTransform))
            for child in node.childNodes { walk(child, parent: index) }
        }
        walk(scene.rootNode, parent: -1)

        // Materials, one per SceneKit material; pictures are looked for beside the file.
        var materialOf: [ObjectIdentifier: Int] = [:]
        var imageOf: [String: Int] = [:]
        var missing: Set<String> = []
        func image(_ contents: Any?) -> AvatarScene.Texture? {
            var name: String?
            var bytes: Data?
            if let url = contents as? URL { name = url.path } else if let path = contents as? String { name = path } else if let picture = contents as? NSImage {
                bytes = picture.tiffRepresentation
                name = "embedded \(imageOf.count)"
            }
            guard let name else { return nil }
            if let known = imageOf[name] { return AvatarScene.Texture(image: known) }
            if bytes == nil {
                bytes = Self.picture(named: name, beside: folder, modelName: url.deletingPathExtension().lastPathComponent)
                if bytes == nil { missing.insert(Self.lastComponent(name)) }
            }
            imageOf[name] = out.images.count
            out.images.append(AvatarScene.Image(name: Self.lastComponent(name), mimeType: nil, data: bytes))
            return AvatarScene.Texture(image: out.images.count - 1)
        }
        func material(_ source: SCNMaterial) -> Int {
            if let known = materialOf[ObjectIdentifier(source)] { return known }
            var made = AvatarScene.Material()
            made.name = source.name ?? "material \(out.materials.count)"
            made.metallic = 0
            made.roughness = 0.75
            // Collada files seldom say which parts are two-sided, and hair and lashes made of flat cards usually are: show both sides of everything.
            made.isDoubleSided = true
            if let colour = (source.diffuse.contents as? NSColor)?.usingColorSpace(.sRGB) {
                func linear(_ c: CGFloat) -> Float { let c = Float(c); return c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4) }
                made.baseColour = SIMD4<Float>(linear(colour.redComponent), linear(colour.greenComponent), linear(colour.blueComponent), 1)
            } else if let texture = image(source.diffuse.contents) {
                made.baseColourTexture = texture
                // Collada's own transparency settings are unreliable from tool to tool: go by the picture.
                made.cutsOutIfPictureIsTransparent = true
            }
            made.normalTexture = image(source.normal.contents)
            materialOf[ObjectIdentifier(source)] = out.materials.count
            out.materials.append(made)
            return out.materials.count - 1
        }

        var skipped = 0
        for (nodeIndex, node) in nodes.enumerated() {
            guard let shown = node.geometry else { continue }
            let skinner = node.skinner
            let geometry = skinner?.baseGeometry ?? shown
            guard let positionSource = geometry.sources(for: .vertex).first else { continue }
            let positions = Self.vectors3(positionSource)
            guard !positions.isEmpty else { continue }
            let normals = geometry.sources(for: .normal).first.map(Self.vectors3)
            let uvs = geometry.sources(for: .texcoord).first.map(Self.vectors2)

            var skinIndex: Int?
            var joints: [SIMD4<UInt16>]?, weights: [SIMD4<Float>]?
            if let skinner {
                let bones = skinner.bones.compactMap { indexOf[ObjectIdentifier($0)] }
                if bones.count == skinner.bones.count, !bones.isEmpty {
                    let inverseBinds = (skinner.boneInverseBindTransforms ?? []).map { simd_float4x4($0.scnMatrix4Value) }
                    let perPoint = skinner.boneWeights.componentsPerVector
                    let rawWeights = Self.numbers(skinner.boneWeights), rawJoints = Self.numbers(skinner.boneIndices).map { Int($0) }
                    if perPoint > 0, skinner.boneIndices.componentsPerVector == perPoint, rawWeights.count == positions.count * perPoint, rawJoints.count == rawWeights.count {
                        let four = SourceScene.strongestFour(joints: rawJoints, weights: rawWeights, perPoint: perPoint)
                        joints = four.joints
                        weights = four.weights
                        skinIndex = out.skins.count
                        out.skins.append(.init(joints: bones, inverseBinds: inverseBinds, bindShape: simd_float4x4(skinner.baseGeometryBindTransform)))
                    }
                }
            }

            var primitives: [SourceScene.Primitive] = []
            let materials = shown.materials
            for (elementIndex, element) in geometry.elements.enumerated() {
                guard let triangles = Self.triangles(element) else { skipped += 1; continue }
                // Each element takes only the points it uses.
                var remap: [UInt32: UInt32] = [:]
                var primitive = SourceScene.Primitive()
                primitive.name = (node.name ?? "mesh") + (geometry.elements.count > 1 ? " \(elementIndex)" : "")
                if normals?.count == positions.count { primitive.normals = [] }
                if uvs?.count == positions.count { primitive.uvs = [] }
                if joints != nil { primitive.joints = []; primitive.weights = [] }
                for old in triangles {
                    guard Int(old) < positions.count else { primitive.indices.append(UInt32.max); continue }
                    if let new = remap[old] { primitive.indices.append(new); continue }
                    let new = UInt32(primitive.positions.count)
                    remap[old] = new
                    primitive.positions.append(positions[Int(old)])
                    if primitive.normals != nil, let normals { primitive.normals?.append(normals[Int(old)]) }
                    if primitive.uvs != nil, let uvs { primitive.uvs?.append(uvs[Int(old)]) }
                    if let joints, let weights { primitive.joints?.append(joints[Int(old)]); primitive.weights?.append(weights[Int(old)]) }
                    primitive.indices.append(new)
                }
                if !materials.isEmpty { primitive.material = material(materials[min(elementIndex, materials.count - 1)]) }
                primitives.append(primitive)
            }
            if !primitives.isEmpty { out.meshes.append(.init(node: nodeIndex, skin: skinIndex, primitives: primitives, source: out.meshes.count)) }
        }
        if skipped > 0 { out.warnings.append("\(skipped) part\(skipped == 1 ? "" : "s") of the model are drawn as lines or points and are left out.") }
        if !missing.isEmpty {
            out.warnings.append("Pictures the file names were not found beside it: " + missing.sorted().prefix(5).joined(separator: ", ") + (missing.count > 5 ? "\u{2026}" : "")
                + ". Keep the pictures (or the textures folder) in the same folder as the .dae file.")
        }
        let baked = out.bake()
        guard !baked.primitives.isEmpty else { throw AvatarFileError.nothingToShow }
        return AvatarFile(scene: baked, vrm: nil, generator: nil)
    }

    // MARK: - Pictures

    static func lastComponent(_ path: String) -> String {
        String(path.split(whereSeparator: { $0 == "/" || $0 == "\\" }).last ?? Substring(path))
    }

    /// A picture the file names, looked for only in the file's own folder: as named, by its bare name, and in the folders tools usually put pictures in.
    static func picture(named name: String, beside folder: URL, modelName: String) -> Data? {
        let last = lastComponent(name.removingPercentEncoding ?? name)
        guard !last.isEmpty, last != "..", last != "." else { return nil }
        var candidates: [URL] = []
        // The part of the path below the folder, when the file gave a relative one (SceneKit reports it against a made-up base).
        let parts = (name.removingPercentEncoding ?? name).split(whereSeparator: { $0 == "/" || $0 == "\\" }).map(String.init)
        if parts.count >= 2, !parts.contains(".."), let tail = parts.suffix(2).first, tail != "dev" { candidates.append(folder.appendingPathComponent(tail).appendingPathComponent(last)) }
        candidates.append(folder.appendingPathComponent(last))
        for sub in ["textures", "Textures", "tex", "images", modelName + ".fbm"] { candidates.append(folder.appendingPathComponent(sub).appendingPathComponent(last)) }
        for candidate in candidates { if let data = try? Data(contentsOf: candidate) { return data } }
        return nil
    }

    // MARK: - Geometry sources

    /// Every component of a source as a number.
    static func numbers(_ source: SCNGeometrySource) -> [Float] {
        let count = source.vectorCount, components = source.componentsPerVector, size = source.bytesPerComponent
        let stride = max(source.dataStride, components * size), offset = source.dataOffset
        let data = source.data
        guard count > 0, components > 0, offset + (count - 1) * stride + components * size <= data.count else { return [] }
        var out = [Float](repeating: 0, count: count * components)
        data.withUnsafeBytes { buffer in
            for v in 0..<count {
                for c in 0..<components {
                    let at = offset + v * stride + c * size
                    let value: Float
                    if source.usesFloatComponents {
                        value = size == 8 ? Float(buffer.loadUnaligned(fromByteOffset: at, as: Double.self)) : buffer.loadUnaligned(fromByteOffset: at, as: Float.self)
                    } else {
                        switch size {
                        case 1: value = Float(buffer[at])
                        case 2: value = Float(buffer.loadUnaligned(fromByteOffset: at, as: UInt16.self))
                        default: value = Float(buffer.loadUnaligned(fromByteOffset: at, as: UInt32.self))
                        }
                    }
                    out[v * components + c] = value
                }
            }
        }
        return out
    }

    static func vectors3(_ source: SCNGeometrySource) -> [SIMD3<Float>] {
        let values = numbers(source), components = source.componentsPerVector
        guard components >= 3 else { return [] }
        return stride(from: 0, to: values.count, by: components).map { SIMD3<Float>(values[$0], values[$0 + 1], values[$0 + 2]) }
    }

    static func vectors2(_ source: SCNGeometrySource) -> [SIMD2<Float>] {
        let values = numbers(source), components = source.componentsPerVector
        guard components >= 2 else { return [] }
        return stride(from: 0, to: values.count, by: components).map { SIMD2<Float>(values[$0], values[$0 + 1]) }
    }

    /// An element's triangles as point indices; nil for lines and points.
    static func triangles(_ element: SCNGeometryElement) -> [UInt32]? {
        let size = element.bytesPerIndex
        let data = element.data
        func index(_ k: Int) -> UInt32 {
            guard (k + 1) * size <= data.count else { return UInt32.max }
            return data.withUnsafeBytes { buffer in
                switch size {
                case 1: UInt32(buffer[k])
                case 2: UInt32(buffer.loadUnaligned(fromByteOffset: k * 2, as: UInt16.self))
                default: buffer.loadUnaligned(fromByteOffset: k * 4, as: UInt32.self)
                }
            }
        }
        let total = size > 0 ? data.count / size : 0
        switch element.primitiveType {
        case .triangles:
            return (0..<min(element.primitiveCount * 3, total)).map(index)
        case .triangleStrip:
            var out: [UInt32] = []
            let count = min(element.primitiveCount + 2, total)
            if count >= 3 { for i in 2..<count { out += i % 2 == 0 ? [index(i - 2), index(i - 1), index(i)] : [index(i - 1), index(i - 2), index(i)] } }
            return out
        case .polygon:
            // First how many corners each polygon has, then the corners: each polygon as a fan.
            var out: [UInt32] = []
            var at = element.primitiveCount
            for polygon in 0..<element.primitiveCount {
                let corners = Int(index(polygon))
                guard corners >= 3, corners < 100_000, at + corners <= total else { break }
                for i in 2..<corners { out += [index(at), index(at + i - 1), index(at + i)] }
                at += corners
            }
            return out
        default:
            return nil
        }
    }
}
