//
//  CharacterFolder.swift
//  CostumeCore
//
//  Reading and writing a character folder: `texture.png` (the drawing),
//  `mask.png` (white where the character is) and `char_cfg.yaml`.
//

import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// An 8-bit greyscale image, row by row from the top.
public struct GrayBitmap: Sendable, Equatable {
    public var width: Int
    public var height: Int
    public var pixels: [UInt8]

    public init(width: Int, height: Int, pixels: [UInt8]) {
        precondition(pixels.count == width * height)
        self.width = width; self.height = height; self.pixels = pixels
    }

    public init(width: Int, height: Int, fill: UInt8 = 0) {
        self.init(width: width, height: height, pixels: [UInt8](repeating: fill, count: width * height))
    }

    /// The image's brightness (transparent counts as black).
    public init?(_ image: CGImage, width: Int? = nil, height: Int? = nil) {
        let w = width ?? image.width, h = height ?? image.height
        guard w > 0, h > 0, let context = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w,
                                                    space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return nil }
        context.setFillColor(gray: 0, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: w, height: h))
        context.interpolationQuality = .none
        context.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        guard let data = context.data else { return nil }
        self.width = w
        self.height = h
        pixels = Array(UnsafeBufferPointer(start: data.bindMemory(to: UInt8.self, capacity: w * h), count: w * h))
    }

    @inline(__always) public func isInside(_ x: Int, _ y: Int) -> Bool {
        x >= 0 && y >= 0 && x < width && y < height && pixels[y * width + x] >= 128
    }

    public var cgImage: CGImage? {
        guard let provider = CGDataProvider(data: Data(pixels) as CFData) else { return nil }
        return CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 8, bytesPerRow: width, space: CGColorSpaceCreateDeviceGray(),
                       bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.none.rawValue), provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
    }

    /// The box round everything brighter than mid-grey, or nil if nothing is.
    public var insideBounds: (minX: Int, minY: Int, maxX: Int, maxY: Int)? {
        var minX = width, minY = height, maxX = -1, maxY = -1
        for y in 0..<height {
            for x in 0..<width where pixels[y * width + x] >= 128 {
                if x < minX { minX = x }
                if x > maxX { maxX = x }
                if y < minY { minY = y }
                if y > maxY { maxY = y }
            }
        }
        return maxX < 0 ? nil : (minX, minY, maxX, maxY)
    }
}

/// What a folder holds, before it is turned into something to wear.
public struct CharacterSource: @unchecked Sendable {
    public var config: ADCharacterConfig
    public var texture: CGImage
    public var mask: GrayBitmap
    public var warnings: [String]

    public init(config: ADCharacterConfig, texture: CGImage, mask: GrayBitmap, warnings: [String] = []) {
        self.config = config; self.texture = texture; self.mask = mask; self.warnings = warnings
    }
}

public enum CharacterFolder {
    public static let textureName = "texture.png"
    public static let maskName = "mask.png"
    public static let configName = "char_cfg.yaml"
    /// Textures longer than this on a side are scaled down when loaded.
    public static let maximumSide = 2048

    public static func isCharacter(_ directory: URL) -> Bool {
        let fm = FileManager.default
        return [textureName, maskName, configName].allSatisfy { fm.fileExists(atPath: directory.appendingPathComponent($0).path) }
    }

    public static func read(_ directory: URL) throws -> CharacterSource {
        func image(_ name: String) throws -> CGImage {
            let url = directory.appendingPathComponent(name)
            guard FileManager.default.fileExists(atPath: url.path) else { throw CharacterError.missingFile(name) }
            guard let source = CGImageSourceCreateWithURL(url as CFURL, nil), let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
                throw CharacterError.unreadable(name)
            }
            return image
        }
        let configURL = directory.appendingPathComponent(configName)
        guard FileManager.default.fileExists(atPath: configURL.path) else { throw CharacterError.missingFile(configName) }
        guard let yaml = try? String(contentsOf: configURL, encoding: .utf8) else { throw CharacterError.unreadable(configName) }
        var config = try ADCharacterConfig(yaml: yaml)
        var texture = try image(textureName)
        let maskImage = try image(maskName)
        var warnings: [String] = []

        // Very large drawings are scaled down; the joints follow.
        let longest = max(texture.width, texture.height)
        if longest > maximumSide {
            let k = CGFloat(maximumSide) / CGFloat(longest)
            let w = max(1, Int(CGFloat(texture.width) * k)), h = max(1, Int(CGFloat(texture.height) * k))
            if let context = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpaceCreateDeviceRGB(),
                                       bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) {
                context.interpolationQuality = .high
                context.draw(texture, in: CGRect(x: 0, y: 0, width: w, height: h))
                if let smaller = context.makeImage() {
                    texture = smaller
                    warnings.append("The drawing is \(longest) pixels on its longest side; it was scaled down to \(maximumSide).")
                }
            }
        }
        // The joints are in the config's own pixel size; bring them to the texture's.
        if config.width != texture.width || config.height != texture.height {
            let kx = CGFloat(texture.width) / CGFloat(max(config.width, 1)), ky = CGFloat(texture.height) / CGFloat(max(config.height, 1))
            if longest <= maximumSide {
                warnings.append("char_cfg.yaml says \(config.width) \u{00D7} \(config.height) but texture.png is \(texture.width) \u{00D7} \(texture.height); the joints were scaled to fit.")
            }
            config.skeleton = config.skeleton.map { ADSkeletonJoint(name: $0.name, parent: $0.parent, loc: CGPoint(x: $0.loc.x * kx, y: $0.loc.y * ky)) }
            config.width = texture.width
            config.height = texture.height
        }
        if (maskImage.width != texture.width || maskImage.height != texture.height), longest <= maximumSide {
            warnings.append("mask.png is \(maskImage.width) \u{00D7} \(maskImage.height) but texture.png is \(texture.width) \u{00D7} \(texture.height); the mask was resized.")
        }
        guard let mask = GrayBitmap(maskImage, width: texture.width, height: texture.height) else { throw CharacterError.unreadable(maskName) }
        guard mask.insideBounds != nil else { throw CharacterError.emptyMask }
        return CharacterSource(config: config, texture: texture, mask: mask, warnings: warnings)
    }

    /// Write a standard folder: the drawing as RGBA, the mask as black and white, and the config.
    /// It is written beside its destination and moved into place, so nothing ever sees half a folder.
    public static func write(texture: CGImage, mask: GrayBitmap, config: ADCharacterConfig, to directory: URL) throws {
        let fm = FileManager.default
        let parent = directory.deletingLastPathComponent()
        try fm.createDirectory(at: parent, withIntermediateDirectories: true)
        let temporary = parent.appendingPathComponent(".\(directory.lastPathComponent).writing-\(UUID().uuidString.prefix(8))")
        try fm.createDirectory(at: temporary, withIntermediateDirectories: true)
        do {
            func png(_ image: CGImage, _ name: String) throws {
                guard let destination = CGImageDestinationCreateWithURL(temporary.appendingPathComponent(name) as CFURL, UTType.png.identifier as CFString, 1, nil) else {
                    throw CharacterError.unreadable(name)
                }
                CGImageDestinationAddImage(destination, image, nil)
                guard CGImageDestinationFinalize(destination) else { throw CharacterError.unreadable(name) }
            }
            try png(texture, textureName)
            let binary = GrayBitmap(width: mask.width, height: mask.height, pixels: mask.pixels.map { $0 >= 128 ? 255 : 0 })
            guard let maskImage = binary.cgImage else { throw CharacterError.unreadable(maskName) }
            try png(maskImage, maskName)
            try config.yamlString().write(to: temporary.appendingPathComponent(configName), atomically: true, encoding: .utf8)
            if fm.fileExists(atPath: directory.path) {
                _ = try fm.replaceItemAt(directory, withItemAt: temporary)
            } else {
                try fm.moveItem(at: temporary, to: directory)
            }
        } catch {
            try? fm.removeItem(at: temporary)
            throw error
        }
    }
}
