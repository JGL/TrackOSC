//
//  MeshRasteriser.swift
//  CostumeCore
//
//  Draws a character's mesh with the GPU into a picture the stage can
//  blit: one small offscreen pass per wearer, once per frame. The stage
//  and the recorder stay plain Core Graphics, so SVG costumes and drawn
//  characters keep their order whoever wears what.
//
//  The shader is compiled from the source string below at first use, so
//  the package needs no Metal build step (and `swift test` works).
//

import CoreGraphics
import Foundation
import Metal
import simd

public final class MeshRasteriser {
    private static let shader = """
    #include <metal_stdlib>
    using namespace metal;

    struct MeshVertex {
        float2 position;
        float2 uv;
    };

    struct MeshUniforms {
        float2 origin;
        float2 size;
    };

    struct Fragment {
        float4 position [[position]];
        float2 uv;
    };

    vertex Fragment meshVertex(uint vid [[vertex_id]], const device MeshVertex *vertices [[buffer(0)]], constant MeshUniforms &uniforms [[buffer(1)]]) {
        MeshVertex v = vertices[vid];
        float2 unit = (v.position - uniforms.origin) / uniforms.size;
        Fragment out;
        out.position = float4(unit.x * 2.0 - 1.0, 1.0 - unit.y * 2.0, 0.0, 1.0);
        out.uv = v.uv;
        return out;
    }

    fragment float4 meshFragment(Fragment in [[stage_in]], texture2d<float> drawing [[texture(0)]], sampler smooth [[sampler(0)]]) {
        return drawing.sample(smooth, in.uv);
    }
    """

    private struct Vertex { var position: SIMD2<Float>; var uv: SIMD2<Float> }
    private struct Uniforms { var origin: SIMD2<Float>; var size: SIMD2<Float> }

    public let device: MTLDevice
    private let queue: MTLCommandQueue
    private let pipeline: MTLRenderPipelineState
    private let sampler: MTLSamplerState
    private var textures: [UUID: MTLTexture] = [:]
    private var textureOrder: [UUID] = []
    private var targets: [MTLTexture] = []

    /// The most pixels one picture may have; larger meshes are drawn at a lower scale.
    public var maximumPixels = 4_000_000
    /// Milliseconds the last `rasterise` took.
    public private(set) var lastMilliseconds: Double = 0

    public init?(device: MTLDevice? = MTLCreateSystemDefaultDevice()) {
        guard let device, let queue = device.makeCommandQueue(), let library = try? device.makeLibrary(source: Self.shader, options: nil),
              let vertex = library.makeFunction(name: "meshVertex"), let fragment = library.makeFunction(name: "meshFragment") else { return nil }
        let descriptor = MTLRenderPipelineDescriptor()
        descriptor.vertexFunction = vertex
        descriptor.fragmentFunction = fragment
        let attachment = descriptor.colorAttachments[0]!
        attachment.pixelFormat = .bgra8Unorm
        // Premultiplied "source over".
        attachment.isBlendingEnabled = true
        attachment.sourceRGBBlendFactor = .one
        attachment.sourceAlphaBlendFactor = .one
        attachment.destinationRGBBlendFactor = .oneMinusSourceAlpha
        attachment.destinationAlphaBlendFactor = .oneMinusSourceAlpha
        let samplerDescriptor = MTLSamplerDescriptor()
        samplerDescriptor.minFilter = .linear
        samplerDescriptor.magFilter = .linear
        samplerDescriptor.mipFilter = .linear
        samplerDescriptor.sAddressMode = .clampToEdge
        samplerDescriptor.tAddressMode = .clampToEdge
        guard let pipeline = try? device.makeRenderPipelineState(descriptor: descriptor),
              let sampler = device.makeSamplerState(descriptor: samplerDescriptor) else { return nil }
        self.device = device
        self.queue = queue
        self.pipeline = pipeline
        self.sampler = sampler
    }

    private func texture(for item: MeshDrawItem) -> MTLTexture? {
        if let cached = textures[item.textureID] { return cached }
        let w = item.texture.width, h = item.texture.height
        guard let bytes = MaskTools.rgbaBytes(item.texture) else { return nil }
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm, width: w, height: h, mipmapped: true)
        descriptor.usage = [.shaderRead, .renderTarget]   // render target so mipmaps can be generated
        guard let texture = device.makeTexture(descriptor: descriptor) else { return nil }
        bytes.withUnsafeBytes { texture.replace(region: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0, withBytes: $0.baseAddress!, bytesPerRow: w * 4) }
        if let buffer = queue.makeCommandBuffer(), let blit = buffer.makeBlitCommandEncoder() {
            blit.generateMipmaps(for: texture)
            blit.endEncoding()
            buffer.commit()
        }
        textures[item.textureID] = texture
        textureOrder.append(item.textureID)
        // A handful of characters at most are on stage; forget the oldest beyond that.
        while textureOrder.count > 12 { textures[textureOrder.removeFirst()] = nil }
        return texture
    }

    private func target(width: Int, height: Int) -> MTLTexture? {
        if let index = targets.firstIndex(where: { $0.width == width && $0.height == height }) { return targets[index] }
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: width, height: height, mipmapped: false)
        descriptor.usage = [.renderTarget, .shaderRead]
        descriptor.storageMode = device.hasUnifiedMemory ? .shared : .managed
        guard let texture = device.makeTexture(descriptor: descriptor) else { return nil }
        targets.append(texture)
        if targets.count > 6 { targets.removeFirst() }
        return texture
    }

    /// Forget a texture (its character was reloaded or closed).
    public func forget(_ id: UUID) {
        textures[id] = nil
        textureOrder.removeAll { $0 == id }
    }

    /// Draw the mesh; the picture covers `rect` of the stage (the mesh's box, clipped to `clip`).
    /// - Parameter scale: pixels per stage unit (2 on a Retina display).
    public func rasterise(_ item: MeshDrawItem, clip: CGRect? = nil, scale: CGFloat = 2) -> (image: CGImage, rect: CGRect)? {
        let start = DispatchTime.now().uptimeNanoseconds
        var rect = item.bounds.insetBy(dx: -1, dy: -1)
        if let clip { rect = rect.intersection(clip) }
        guard !rect.isNull, rect.width >= 1, rect.height >= 1, !item.indices.isEmpty, let drawing = texture(for: item) else { return nil }
        rect = rect.integral
        var scale = max(0.25, scale)
        let wanted = rect.width * rect.height * scale * scale
        if wanted > CGFloat(maximumPixels) { scale *= (CGFloat(maximumPixels) / wanted).squareRoot() }
        // Round the size up to a multiple of 64 so a moving figure reuses the same few targets.
        let pixelsWide = min(8192, (Int((rect.width * scale).rounded(.up)) + 63) / 64 * 64)
        let pixelsHigh = min(8192, (Int((rect.height * scale).rounded(.up)) + 63) / 64 * 64)
        rect.size = CGSize(width: CGFloat(pixelsWide) / scale, height: CGFloat(pixelsHigh) / scale)
        guard let target = target(width: pixelsWide, height: pixelsHigh) else { return nil }

        var vertices = [Vertex]()
        vertices.reserveCapacity(item.indices.count)
        for index in item.indices {
            let i = Int(index)
            guard i < item.positions.count, i < item.uvs.count else { return nil }
            vertices.append(Vertex(position: item.positions[i], uv: item.uvs[i]))
        }
        var uniforms = Uniforms(origin: SIMD2(Float(rect.minX), Float(rect.minY)), size: SIMD2(Float(rect.width), Float(rect.height)))
        guard let vertexBuffer = device.makeBuffer(bytes: vertices, length: MemoryLayout<Vertex>.stride * vertices.count, options: .storageModeShared),
              let buffer = queue.makeCommandBuffer() else { return nil }
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = target
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].clearColor = MTLClearColorMake(0, 0, 0, 0)
        pass.colorAttachments[0].storeAction = .store
        guard let encoder = buffer.makeRenderCommandEncoder(descriptor: pass) else { return nil }
        encoder.setRenderPipelineState(pipeline)
        encoder.setCullMode(.none)
        encoder.setVertexBuffer(vertexBuffer, offset: 0, index: 0)
        encoder.setVertexBytes(&uniforms, length: MemoryLayout<Uniforms>.stride, index: 1)
        encoder.setFragmentTexture(drawing, index: 0)
        encoder.setFragmentSamplerState(sampler, index: 0)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: vertices.count)
        encoder.endEncoding()
        if target.storageMode == .managed, let blit = buffer.makeBlitCommandEncoder() {
            blit.synchronize(resource: target)
            blit.endEncoding()
        }
        buffer.commit()
        buffer.waitUntilCompleted()
        guard buffer.status == .completed else { return nil }

        let bytesPerRow = pixelsWide * 4
        let length = bytesPerRow * pixelsHigh
        let memory = UnsafeMutableRawPointer.allocate(byteCount: length, alignment: 16)
        target.getBytes(memory, bytesPerRow: bytesPerRow, from: MTLRegionMake2D(0, 0, pixelsWide, pixelsHigh), mipmapLevel: 0)
        guard let provider = CGDataProvider(dataInfo: nil, data: memory, size: length, releaseData: { _, data, _ in data.deallocate() }) else {
            memory.deallocate()
            return nil
        }
        let info = CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
        guard let image = CGImage(width: pixelsWide, height: pixelsHigh, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: bytesPerRow,
                                  space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: info, provider: provider, decode: nil,
                                  shouldInterpolate: true, intent: .defaultIntent) else { return nil }
        lastMilliseconds = Double(DispatchTime.now().uptimeNanoseconds - start) / 1_000_000
        return (image, rect)
    }

    /// Turn every mesh in a list of items into a picture, leaving the rest as they are.
    public func rasterise(_ items: [DrawItem], clip: CGRect? = nil, scale: CGFloat = 2) -> [DrawItem] {
        items.map { item in
            guard case .mesh(let mesh) = item, let (image, rect) = rasterise(mesh, clip: clip, scale: scale) else { return item }
            return .image(image, rect: rect, opacity: mesh.opacity)
        }
    }
}
