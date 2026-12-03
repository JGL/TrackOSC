//
//  MaskTools.swift
//  CostumeCore
//
//  Working on masks: finding the pieces, keeping the largest, cutting a
//  drawing out with one, and making one from a drawing on paper (the
//  recipe Meta's Animated Drawings uses: what differs from the paper
//  around it, closed up, with everything the outside cannot reach filled).
//

import CoreGraphics
import Foundation
import simd

public enum MaskTools {
    /// Label 4-connected pieces: (labels with 0 outside, the size of each piece from label 1).
    public static func components(_ mask: GrayBitmap) -> [Int] {
        labelled(mask).sizes
    }

    static func labelled(_ mask: GrayBitmap) -> (labels: [Int32], sizes: [Int]) {
        let w = mask.width, h = mask.height
        var labels = [Int32](repeating: 0, count: w * h)
        var sizes: [Int] = []
        var stack: [Int] = []
        for start in 0..<(w * h) where mask.pixels[start] >= 128 && labels[start] == 0 {
            let label = Int32(sizes.count + 1)
            var size = 0
            stack.append(start)
            labels[start] = label
            while let current = stack.popLast() {
                size += 1
                let x = current % w, y = current / w
                if x > 0, mask.pixels[current - 1] >= 128, labels[current - 1] == 0 { labels[current - 1] = label; stack.append(current - 1) }
                if x < w - 1, mask.pixels[current + 1] >= 128, labels[current + 1] == 0 { labels[current + 1] = label; stack.append(current + 1) }
                if y > 0, mask.pixels[current - w] >= 128, labels[current - w] == 0 { labels[current - w] = label; stack.append(current - w) }
                if y < h - 1, mask.pixels[current + w] >= 128, labels[current + w] == 0 { labels[current + w] = label; stack.append(current + w) }
            }
            sizes.append(size)
        }
        return (labels, sizes)
    }

    public static func largestComponent(_ mask: GrayBitmap) -> GrayBitmap {
        let (labels, sizes) = labelled(mask)
        guard let best = sizes.indices.max(by: { sizes[$0] < sizes[$1] }) else { return mask }
        let keep = Int32(best + 1)
        return GrayBitmap(width: mask.width, height: mask.height, pixels: labels.map { $0 == keep ? 255 : 0 })
    }

    /// Fill every hole: whatever the image's border cannot reach through the outside becomes inside.
    public static func fillHoles(_ mask: GrayBitmap) -> GrayBitmap {
        let w = mask.width, h = mask.height
        var reached = [Bool](repeating: false, count: w * h)
        var stack: [Int] = []
        func seed(_ i: Int) { if mask.pixels[i] < 128, !reached[i] { reached[i] = true; stack.append(i) } }
        for x in 0..<w { seed(x); seed((h - 1) * w + x) }
        for y in 0..<h { seed(y * w); seed(y * w + w - 1) }
        while let current = stack.popLast() {
            let x = current % w, y = current / w
            if x > 0 { seed(current - 1) }
            if x < w - 1 { seed(current + 1) }
            if y > 0 { seed(current - w) }
            if y < h - 1 { seed(current + w) }
        }
        return GrayBitmap(width: w, height: h, pixels: reached.map { $0 ? 0 : 255 })
    }

    /// Grow (radius > 0) or shrink (radius < 0) the inside by a square of that radius.
    public static func dilate(_ mask: GrayBitmap, radius: Int) -> GrayBitmap {
        guard radius != 0 else { return mask }
        let w = mask.width, h = mask.height
        let grow = radius > 0, r = abs(radius)
        // Separable: rows then columns, with a running count.
        func pass(_ source: [UInt8], horizontal: Bool) -> [UInt8] {
            var out = [UInt8](repeating: 0, count: w * h)
            let outer = horizontal ? h : w, inner = horizontal ? w : h
            for o in 0..<outer {
                var count = 0
                func value(_ i: Int) -> Bool { (source[horizontal ? o * w + i : i * w + o] >= 128) == grow }
                for i in 0..<min(r, inner) where value(i) { count += 1 }
                for i in 0..<inner {
                    if i + r < inner, value(i + r) { count += 1 }
                    if i - r - 1 >= 0, value(i - r - 1) { count -= 1 }
                    let hit = count > 0
                    out[horizontal ? o * w + i : i * w + o] = (hit == grow) ? 255 : 0
                }
            }
            return out
        }
        return GrayBitmap(width: w, height: h, pixels: pass(pass(mask.pixels, horizontal: true), horizontal: false))
    }

    /// A drawing on paper: work out the paper's colour all over the sheet, mark what differs from it,
    /// close small gaps in the lines, fill everything the sheet's edge cannot reach, keep the largest piece.
    /// - Parameters:
    ///   - rgba: RGBA bytes, row by row from the top.
    ///   - sensitivity: the colour difference (0…255) that counts as ink; lower catches fainter lines.
    public static func fromDrawingOnPaper(rgba: [UInt8], width w: Int, height h: Int, sensitivity: Int = 24) -> GrayBitmap {
        precondition(rgba.count == w * h * 4)
        // The paper is the brightest thing in any neighbourhood (a shadow across the sheet changes it slowly):
        // for each block, the mean colour of the brightest sixth of the pixels round about it.
        let block = max(8, max(w, h) / 16)
        let bx = (w + block - 1) / block, by = (h + block - 1) / block
        var luminance = [UInt8](repeating: 0, count: w * h)
        for i in 0..<(w * h) {
            luminance[i] = UInt8((Int(rgba[i * 4]) * 54 + Int(rgba[i * 4 + 1]) * 183 + Int(rgba[i * 4 + 2]) * 19) >> 8)
        }
        var paper = [SIMD3<Float>](repeating: .zero, count: bx * by)
        for j in 0..<by {
            for i in 0..<bx {
                let x0 = max(0, (i - 1) * block), x1 = min(w, (i + 2) * block), y0 = max(0, (j - 1) * block), y1 = min(h, (j + 2) * block)
                var histogram = [Int](repeating: 0, count: 256)
                for y in y0..<y1 { for x in x0..<x1 { histogram[Int(luminance[y * w + x])] += 1 } }
                let wanted = max(1, (x1 - x0) * (y1 - y0) / 6)
                var level = 255, seen = 0
                while level > 0, seen + histogram[level] < wanted { seen += histogram[level]; level -= 1 }
                var sum = SIMD3<Float>.zero
                var n: Float = 0
                for y in y0..<y1 {
                    for x in x0..<x1 where Int(luminance[y * w + x]) >= level {
                        let k = (y * w + x) * 4
                        sum += SIMD3(Float(rgba[k]), Float(rgba[k + 1]), Float(rgba[k + 2]))
                        n += 1
                    }
                }
                paper[j * bx + i] = n > 0 ? sum / n : SIMD3(repeating: 255)
            }
        }
        var ink = [UInt8](repeating: 0, count: w * h)
        let limit = Float(sensitivity)
        for y in 0..<h {
            // Between block centres, the paper's colour is blended.
            let fy = min(max((Float(y) + 0.5) / Float(block) - 0.5, 0), Float(by - 1))
            let j0 = Int(fy), j1 = min(j0 + 1, by - 1), ty = fy - Float(j0)
            for x in 0..<w {
                let fx = min(max((Float(x) + 0.5) / Float(block) - 0.5, 0), Float(bx - 1))
                let i0 = Int(fx), i1 = min(i0 + 1, bx - 1), tx = fx - Float(i0)
                let top = paper[j0 * bx + i0] * (1 - tx) + paper[j0 * bx + i1] * tx
                let bottom = paper[j1 * bx + i0] * (1 - tx) + paper[j1 * bx + i1] * tx
                let expected = top * (1 - ty) + bottom * ty
                let k = (y * w + x) * 4
                let difference = abs(SIMD3(Float(rgba[k]), Float(rgba[k + 1]), Float(rgba[k + 2])) - expected)
                if difference.max() > limit { ink[y * w + x] = 255 }
            }
        }
        var mask = GrayBitmap(width: w, height: h, pixels: ink)
        let close = max(2, max(w, h) / 200)
        mask = dilate(dilate(mask, radius: close), radius: -close)
        mask = fillHoles(mask)
        // Lose specks and stray marks thinner than the lines, then keep the character.
        mask = dilate(dilate(mask, radius: -1), radius: 1)
        return largestComponent(mask)
    }

    /// The image's own transparency as a mask, if it has any to speak of.
    public static func fromTransparency(rgba: [UInt8], width w: Int, height h: Int) -> GrayBitmap? {
        var clear = 0
        var pixels = [UInt8](repeating: 0, count: w * h)
        for i in 0..<(w * h) {
            if rgba[i * 4 + 3] < 128 { clear += 1 } else { pixels[i] = 255 }
        }
        return clear * 50 > w * h ? GrayBitmap(width: w, height: h, pixels: pixels) : nil
    }

    /// RGBA bytes of an image (premultiplied alpha last), row by row from the top.
    public static func rgbaBytes(_ image: CGImage, width: Int? = nil, height: Int? = nil) -> [UInt8]? {
        let w = width ?? image.width, h = height ?? image.height
        guard w > 0, h > 0, let context = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpaceCreateDeviceRGB(),
                                                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        guard let data = context.data else { return nil }
        return Array(UnsafeBufferPointer(start: data.bindMemory(to: UInt8.self, capacity: w * h * 4), count: w * h * 4))
    }

    /// The drawing with everything outside the mask made transparent (premultiplied). The edge is drawn in
    /// by a pixel and softened, so the rim of paper that a mask always catches does not show as a halo.
    public static func cutOut(_ image: CGImage, mask outer: GrayBitmap) -> CGImage? {
        let w = outer.width, h = outer.height
        guard var bytes = rgbaBytes(image, width: w, height: h) else { return nil }
        let mask = dilate(outer, radius: -1)
        for y in 0..<h {
            for x in 0..<w {
                let i = (y * w + x) * 4
                guard mask.pixels[y * w + x] >= 128 else {
                    bytes[i] = 0; bytes[i + 1] = 0; bytes[i + 2] = 0; bytes[i + 3] = 0
                    continue
                }
                // A 3 × 3 average of the mask, so the edge is not a staircase (softened inwards only).
                var total = 0, n = 0
                for dy in -1...1 {
                    for dx in -1...1 {
                        let xx = x + dx, yy = y + dy
                        guard xx >= 0, yy >= 0, xx < w, yy < h else { continue }
                        total += mask.pixels[yy * w + xx] >= 128 ? 255 : 0
                        n += 1
                    }
                }
                let cover = total / max(n, 1)
                if cover < 255 {
                    bytes[i] = UInt8(Int(bytes[i]) * cover / 255)
                    bytes[i + 1] = UInt8(Int(bytes[i + 1]) * cover / 255)
                    bytes[i + 2] = UInt8(Int(bytes[i + 2]) * cover / 255)
                    bytes[i + 3] = UInt8(Int(bytes[i + 3]) * cover / 255)
                }
            }
        }
        guard let provider = CGDataProvider(data: Data(bytes) as CFData) else { return nil }
        return CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: w * 4, space: CGColorSpaceCreateDeviceRGB(),
                       bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue), provider: provider, decode: nil,
                       shouldInterpolate: true, intent: .defaultIntent)
    }
}
