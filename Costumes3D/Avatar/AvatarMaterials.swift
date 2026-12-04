//
//  AvatarMaterials.swift
//  TrackOSC 3D Costumes (macOS)
//
//  A model file's materials as RealityKit's. An ordinary glTF material
//  becomes a lit one; one the file marks unlit becomes an unlit one; a
//  VRM toon material (MToon) cannot be reproduced, so it is drawn flat
//  with its base colour (how most VRM models are meant to look) or, by
//  choice, lit by the stage. Cut-outs, see-through parts and two-sided
//  parts are carried across.
//

import AppKit
import AvatarCore
import Metal
import RealityKit

@MainActor
enum AvatarMaterials {
    private enum Role: Hashable { case colour, normal, roughness, metallic }
    private struct Key: Hashable { var image: Int; var role: Role }

    static func make(scene: AvatarScene, pictures: [AvatarPicture?], warnings: inout [String]) async -> (flat: [any RealityKit.Material], shaded: [any RealityKit.Material]) {
        var resources: [Key: TextureResource] = [:]
        var failed: Set<Int> = []
        func resource(_ texture: AvatarScene.Texture?, _ role: Role) async -> MaterialParameters.Texture? {
            guard let texture else { return nil }
            let key = Key(image: texture.image, role: role)
            if resources[key] == nil {
                guard let picture = pictures[safe: texture.image] ?? nil else { failed.insert(texture.image); return nil }
                var image = picture.image
                // glTF packs roughness into green and metalness into blue; RealityKit wants each as a grey picture.
                if role == .roughness || role == .metallic {
                    guard let grey = channel(role == .roughness ? 1 : 2, of: image) else { return nil }
                    image = grey
                }
                let semantic: TextureResource.Semantic = role == .colour ? .color : (role == .normal ? .normal : .raw)
                guard let made = try? await TextureResource(image: image, withName: nil, options: .init(semantic: semantic)) else { failed.insert(texture.image); return nil }
                resources[key] = made
            }
            guard let made = resources[key] else { return nil }
            let descriptor = MTLSamplerDescriptor()
            func mode(_ wrap: AvatarScene.Wrap) -> MTLSamplerAddressMode { wrap == .clamp ? .clampToEdge : (wrap == .mirror ? .mirrorRepeat : .repeat) }
            descriptor.sAddressMode = mode(texture.wrapS)
            descriptor.tAddressMode = mode(texture.wrapT)
            descriptor.minFilter = .linear
            descriptor.magFilter = texture.isSmooth ? .linear : .nearest
            descriptor.mipFilter = .linear
            return MaterialParameters.Texture(made, sampler: .init(descriptor))
        }

        var flat: [any RealityKit.Material] = [], shaded: [any RealityKit.Material] = []
        var approximated = false
        for material in scene.materials {
            let colour = await resource(material.baseColourTexture, .colour)
            var alpha = material.alpha
            if material.cutsOutIfPictureIsTransparent, let texture = material.baseColourTexture, (pictures[safe: texture.image] ?? nil)?.hasTransparency == true { alpha = .mask(0.5) }
            let tint = linearColour(material.baseColour)

            var unlit = UnlitMaterial(applyPostProcessToneMap: false)
            unlit.color = .init(tint: tint, texture: colour)
            unlit.faceCulling = material.isDoubleSided ? .none : .back
            switch alpha {
            case .opaque: break
            case .mask(let threshold):
                unlit.blending = .transparent(opacity: 1.0)
                unlit.opacityThreshold = threshold
            case .blend:
                unlit.blending = .transparent(opacity: .init(scale: material.baseColour.w))
            }

            var lit = PhysicallyBasedMaterial()
            lit.baseColor = .init(tint: tint, texture: colour)
            lit.faceCulling = material.isDoubleSided ? .none : .back
            if material.isToon {
                // A toon material says nothing useful about shine: a soft, matt surface.
                lit.metallic = 0.0
                lit.roughness = 0.9
            } else {
                lit.metallic = .init(scale: material.metallic, texture: await resource(material.metallicRoughnessTexture, .metallic))
                lit.roughness = .init(scale: material.roughness, texture: await resource(material.metallicRoughnessTexture, .roughness))
                if let normal = await resource(material.normalTexture, .normal) { lit.normal = .init(texture: normal) }
                let emissiveTexture = await resource(material.emissiveTexture, .colour)
                if material.emissive != .zero || emissiveTexture != nil {
                    lit.emissiveColor = .init(color: linearColour(SIMD4<Float>(material.emissive, 1)), texture: emissiveTexture)
                    lit.emissiveIntensity = 1
                }
            }
            switch alpha {
            case .opaque: break
            case .mask(let threshold):
                lit.blending = .transparent(opacity: 1.0)
                lit.opacityThreshold = threshold
            case .blend:
                lit.blending = .transparent(opacity: .init(scale: material.baseColour.w))
            }

            if material.isToon { approximated = true }
            flat.append(material.isUnlit || material.isToon ? unlit : lit)
            shaded.append(material.isUnlit ? unlit : lit)
        }
        // For parts that name no material.
        var plain = PhysicallyBasedMaterial()
        plain.baseColor = .init(tint: NSColor(white: 0.8, alpha: 1))
        plain.roughness = 0.7
        plain.metallic = 0.0
        flat.append(plain)
        shaded.append(plain)

        if approximated { warnings.append("This model's toon materials (MToon) are drawn as flat colour: no outlines, shading ramps or rim light. Display has a choice to light them like other models.") }
        if !failed.isEmpty {
            let names = failed.sorted().map { scene.images[safe: $0]?.name ?? "picture \($0)" }
            warnings.append("\(failed.count == 1 ? "A picture" : "\(failed.count) pictures") could not be read (\(names.prefix(4).joined(separator: ", "))\(names.count > 4 ? "\u{2026}" : "")), so some parts are plain.")
        }
        return (flat, shaded)
    }

    /// The same material hiding its front faces in place of its back ones: under a mirrored stage, where every
    /// triangle's winding is reversed, that is what keeps the outside showing.
    static func insideOut(_ material: any RealityKit.Material) -> any RealityKit.Material {
        if var unlit = material as? UnlitMaterial {
            if unlit.faceCulling == .back { unlit.faceCulling = .front }
            return unlit
        }
        if var lit = material as? PhysicallyBasedMaterial {
            if lit.faceCulling == .back { lit.faceCulling = .front }
            return lit
        }
        return material
    }

    /// glTF's colour factors are linear.
    static func linearColour(_ c: SIMD4<Float>) -> NSColor {
        guard let space = CGColorSpace(name: CGColorSpace.linearSRGB), let colour = CGColor(colorSpace: space, components: [CGFloat(c.x), CGFloat(c.y), CGFloat(c.z), CGFloat(c.w)]),
              let converted = NSColor(cgColor: colour) else { return NSColor(red: CGFloat(c.x), green: CGFloat(c.y), blue: CGFloat(c.z), alpha: CGFloat(c.w)) }
        return converted
    }

    /// One channel of a picture (0 red … 2 blue) as a grey picture of the same size.
    static func channel(_ index: Int, of image: CGImage) -> CGImage? {
        let width = image.width, height = image.height
        guard width > 0, height > 0, let space = CGColorSpace(name: CGColorSpace.linearSRGB) else { return nil }
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        var grey = [UInt8](repeating: 0, count: width * height)
        let drawn: Bool = pixels.withUnsafeMutableBytes { buffer in
            guard let context = CGContext(data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4, space: space,
                                          bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return false }
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        guard drawn else { return nil }
        for i in 0..<width * height { grey[i] = pixels[i * 4 + index] }
        guard let provider = CGDataProvider(data: Data(grey) as CFData) else { return nil }
        return CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 8, bytesPerRow: width, space: CGColorSpaceCreateDeviceGray(),
                       bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.none.rawValue), provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    }
}

extension Array {
    subscript(safe index: Int) -> Element? { indices.contains(index) ? self[index] : nil }
}
