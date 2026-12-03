//
//  CostumeRenderer.swift
//  CostumeCore
//
//  Draws placed layers into a CGContext: each layer's shapes under its
//  transform, fill then stroke, with the fade opacity.
//

import CoreGraphics
import Foundation

public enum CostumeRenderer {
    /// `base` maps document space to the stage for scenery (a fit of the viewBox); rig layers ignore it.
    /// With `includeScenery` false the scenery is left for `drawScenery`, so several people in one costume share it.
    public static func draw(costume: Costume, placements: [LayerPlacement], base: CGAffineTransform, includeScenery: Bool = true, in context: CGContext) {
        let byID = Dictionary(uniqueKeysWithValues: costume.layers.map { ($0.id, $0) })
        for placement in placements where placement.isVisible {
            guard let layer = byID[placement.layerID] else { continue }
            let isScenery = layer.name.role == .scenery
            if isScenery && !includeScenery { continue }
            context.saveGState()
            context.setAlpha(placement.opacity)
            context.beginTransparencyLayer(auxiliaryInfo: nil)
            if let deformed = placement.deformed {
                for shape in deformed { draw(shape, in: context) }
            } else {
                context.concatenate(isScenery ? base : placement.transform)
                for shape in layer.shapes { draw(shape, in: context) }
            }
            context.endTransparencyLayer()
            context.restoreGState()
        }
    }

    /// The costume's scenery layers alone, fitted to the stage.
    public static func drawScenery(costume: Costume, base: CGAffineTransform, in context: CGContext) {
        for layer in costume.layers where layer.name.role == .scenery {
            context.saveGState()
            context.concatenate(base)
            for shape in layer.shapes { draw(shape, in: context) }
            context.restoreGState()
        }
    }

    /// Draw a frame's items in order: rigid layers under their transforms, skinned paths as they are.
    public static func draw(_ items: [DrawItem], in context: CGContext) {
        for item in items {
            switch item {
            case .layer(let shapes, let transform, let opacity):
                guard opacity > 0.005 else { continue }
                context.saveGState()
                context.setAlpha(opacity)
                context.beginTransparencyLayer(auxiliaryInfo: nil)
                context.concatenate(transform)
                for shape in shapes { draw(shape, in: context) }
                context.endTransparencyLayer()
                context.restoreGState()
            case .paths(let shapes, let opacity):
                guard opacity > 0.005 else { continue }
                context.saveGState()
                context.setAlpha(opacity)
                context.beginTransparencyLayer(auxiliaryInfo: nil)
                for shape in shapes { draw(shape, in: context) }
                context.endTransparencyLayer()
                context.restoreGState()
            case .image(let image, let rect, let opacity):
                guard opacity > 0.005 else { continue }
                drawTopDown(image, in: rect, opacity: opacity, context: context)
            case .mesh(let mesh):
                guard mesh.opacity > 0.005 else { continue }
                drawSlowly(mesh, in: context)
            }
        }
    }

    /// An image whose first row is its top, into a context whose y runs down the stage.
    static func drawTopDown(_ image: CGImage, in rect: CGRect, opacity: CGFloat, context: CGContext) {
        context.saveGState()
        context.setAlpha(opacity)
        context.translateBy(x: rect.minX, y: rect.maxY)
        context.scaleBy(x: 1, y: -1)
        context.draw(image, in: CGRect(origin: .zero, size: rect.size))
        context.restoreGState()
    }

    /// A mesh without a GPU: the texture drawn once per triangle, clipped to it. Hundreds of clipped
    /// draws a frame and hairline seams, so the app rasterises with `MeshRasteriser` instead; this is
    /// the reference the tests compare against and the fallback where there is no Metal device.
    public static func drawSlowly(_ mesh: MeshDrawItem, in context: CGContext) {
        let w = CGFloat(mesh.texture.width), h = CGFloat(mesh.texture.height)
        context.saveGState()
        context.setAlpha(mesh.opacity)
        context.beginTransparencyLayer(auxiliaryInfo: nil)
        var t = 0
        while t + 2 < mesh.indices.count {
            defer { t += 3 }
            let i = (Int(mesh.indices[t]), Int(mesh.indices[t + 1]), Int(mesh.indices[t + 2]))
            func source(_ k: Int) -> CGPoint { CGPoint(x: CGFloat(mesh.uvs[k].x) * w, y: CGFloat(mesh.uvs[k].y) * h) }
            func target(_ k: Int) -> CGPoint { CGPoint(x: CGFloat(mesh.positions[k].x), y: CGFloat(mesh.positions[k].y)) }
            let s0 = source(i.0), s1 = source(i.1), s2 = source(i.2)
            let d0 = target(i.0), d1 = target(i.1), d2 = target(i.2)
            // The affine map taking the texture triangle to the stage triangle.
            let ux = s1.x - s0.x, uy = s1.y - s0.y, vx = s2.x - s0.x, vy = s2.y - s0.y
            let det = ux * vy - uy * vx
            guard abs(det) > 1e-9 else { continue }
            let px = d1.x - d0.x, py = d1.y - d0.y, qx = d2.x - d0.x, qy = d2.y - d0.y
            let a = (px * vy - qx * uy) / det, c = (qx * ux - px * vx) / det
            let b = (py * vy - qy * uy) / det, d = (qy * ux - py * vx) / det
            let map = CGAffineTransform(a: a, b: b, c: c, d: d, tx: d0.x - a * s0.x - c * s0.y, ty: d0.y - b * s0.x - d * s0.y)
            context.saveGState()
            context.beginPath()
            context.move(to: d0); context.addLine(to: d1); context.addLine(to: d2); context.closePath()
            context.clip()
            context.concatenate(map)
            context.translateBy(x: 0, y: h)
            context.scaleBy(x: 1, y: -1)
            context.draw(mesh.texture, in: CGRect(x: 0, y: 0, width: w, height: h))
            context.restoreGState()
        }
        context.endTransparencyLayer()
        context.restoreGState()
    }

    public static func draw(_ shape: SVGShape, in context: CGContext) {
        draw(path: shape.path, style: shape.style, in: context)
    }

    public static func draw(_ shape: DeformedShape, in context: CGContext) {
        draw(path: shape.path, style: shape.style, in: context)
    }

    public static func drawScenery(_ shapes: [SVGShape], base: CGAffineTransform, in context: CGContext) {
        guard !shapes.isEmpty else { return }
        context.saveGState()
        context.concatenate(base)
        for shape in shapes { draw(shape, in: context) }
        context.restoreGState()
    }

    static func draw(path: CGPath, style: SVGStyle, in context: CGContext) {
        if let fill = style.fill {
            context.setFillColor(fill.cgColor.copy(alpha: fill.alpha * style.fillOpacity * style.opacity) ?? fill.cgColor)
            context.addPath(path)
            if style.fillRule == .evenOdd { context.fillPath(using: .evenOdd) } else { context.fillPath() }
        }
        if let stroke = style.stroke, style.strokeWidth > 0 {
            context.setStrokeColor(stroke.cgColor.copy(alpha: stroke.alpha * style.strokeOpacity * style.opacity) ?? stroke.cgColor)
            context.setLineWidth(style.strokeWidth)
            context.setLineCap(style.lineCap)
            context.setLineJoin(style.lineJoin)
            context.addPath(path)
            context.strokePath()
        }
    }

    /// Fit the document's viewBox into a rect, keeping aspect, centred.
    public static func fit(viewBox: CGRect, into rect: CGRect) -> CGAffineTransform {
        guard viewBox.width > 0, viewBox.height > 0 else { return .identity }
        let scale = min(rect.width / viewBox.width, rect.height / viewBox.height)
        let w = viewBox.width * scale, h = viewBox.height * scale
        let ox = rect.minX + (rect.width - w) / 2, oy = rect.minY + (rect.height - h) / 2
        return CGAffineTransform(translationX: -viewBox.minX, y: -viewBox.minY)
            .concatenating(CGAffineTransform(scaleX: scale, y: scale))
            .concatenating(CGAffineTransform(translationX: ox, y: oy))
    }
}
