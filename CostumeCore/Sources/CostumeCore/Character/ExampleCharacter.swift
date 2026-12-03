//
//  ExampleCharacter.swift
//  CostumeCore
//
//  "Doodle": a small figure drawn here with Core Graphics, as a child
//  might draw one on paper, with its mask and joints known exactly. It is
//  the bundled example character (`swift run costume-examples` writes its
//  folder) and the fixture the tests use.
//

import CoreGraphics
import Foundation

public enum ExampleCharacter {
    public static let width = 480
    public static let height = 640

    /// Joint positions, "left" being the figure's own left (the viewer's right), as Animated Drawings has it.
    public static let joints: [ADJoint: CGPoint] = [
        .root: CGPoint(x: 240, y: 400), .hip: CGPoint(x: 240, y: 400), .torso: CGPoint(x: 240, y: 215), .neck: CGPoint(x: 240, y: 120),
        .right_shoulder: CGPoint(x: 180, y: 215), .right_elbow: CGPoint(x: 105, y: 262), .right_hand: CGPoint(x: 42, y: 300),
        .left_shoulder: CGPoint(x: 300, y: 215), .left_elbow: CGPoint(x: 375, y: 262), .left_hand: CGPoint(x: 438, y: 300),
        .right_hip: CGPoint(x: 208, y: 400), .right_knee: CGPoint(x: 192, y: 500), .right_foot: CGPoint(x: 184, y: 596),
        .left_hip: CGPoint(x: 272, y: 400), .left_knee: CGPoint(x: 288, y: 500), .left_foot: CGPoint(x: 296, y: 596),
    ]

    public static var config: ADCharacterConfig { ADCharacterConfig(width: width, height: height, joints: joints) }

    private static func context(gray: Bool) -> CGContext? {
        let space = gray ? CGColorSpaceCreateDeviceGray() : CGColorSpaceCreateDeviceRGB()
        let info = gray ? CGImageAlphaInfo.none.rawValue : CGImageAlphaInfo.noneSkipLast.rawValue
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: gray ? width : width * 4, space: space, bitmapInfo: info) else { return nil }
        // y down, as the joints are.
        context.translateBy(x: 0, y: CGFloat(height))
        context.scaleBy(x: 1, y: -1)
        return context
    }

    /// The figure's shapes. With `ink` nil everything is drawn solid white (the mask).
    private static func draw(in context: CGContext, mask: Bool) {
        func colour(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat) -> CGColor {
            mask ? CGColor(gray: 1, alpha: 1) : CGColor(srgbRed: r / 255, green: g / 255, blue: b / 255, alpha: 1)
        }
        let outline = colour(52, 46, 60)
        let skin = colour(255, 205, 160), jumper = colour(232, 84, 70), trousers = colour(66, 110, 200), shoe = colour(90, 70, 60), hair = colour(120, 78, 40)
        func j(_ joint: ADJoint) -> CGPoint { joints[joint]! }
        context.setLineCap(.round)
        context.setLineJoin(.round)
        func limb(_ points: [CGPoint], width: CGFloat, _ fill: CGColor) {
            for (line, tint) in [(width + 8, outline), (width, fill)] {
                context.setStrokeColor(tint)
                context.setLineWidth(line)
                context.beginPath()
                context.addLines(between: points)
                context.strokePath()
            }
        }
        func blob(_ rect: CGRect, _ fill: CGColor, corner: CGFloat? = nil) {
            let path = corner.map { CGPath(roundedRect: rect, cornerWidth: $0, cornerHeight: $0, transform: nil) } ?? CGPath(ellipseIn: rect, transform: nil)
            context.setFillColor(fill)
            context.addPath(path)
            context.fillPath()
            context.setStrokeColor(outline)
            context.setLineWidth(4)
            context.addPath(path)
            context.strokePath()
        }
        func circle(_ centre: CGPoint, _ radius: CGFloat) -> CGRect { CGRect(x: centre.x - radius, y: centre.y - radius, width: radius * 2, height: radius * 2) }

        // Legs and shoes.
        for side in [(ADJoint.right_hip, ADJoint.right_knee, ADJoint.right_foot, CGFloat(-1)), (.left_hip, .left_knee, .left_foot, 1)] {
            limb([j(side.0), j(side.1), j(side.2)], width: 30, trousers)
            let foot = j(side.2)
            blob(CGRect(x: foot.x - 24 + side.3 * 12, y: foot.y - 8, width: 48, height: 30), shoe)
        }
        // Arms and hands.
        for side in [(ADJoint.right_shoulder, ADJoint.right_elbow, ADJoint.right_hand), (.left_shoulder, .left_elbow, .left_hand)] {
            limb([j(side.0), j(side.1), j(side.2)], width: 26, jumper)
            blob(circle(j(side.2), 19), skin)
        }
        // Body, neck and head.
        blob(CGRect(x: 172, y: 188, width: 136, height: 232), jumper, corner: 34)
        limb([CGPoint(x: 240, y: 196), CGPoint(x: 240, y: 172)], width: 22, skin)
        blob(circle(j(.neck), 68), skin)
        guard !mask else { return }
        // The face and a scribble of hair: drawn on the texture only.
        context.setFillColor(outline)
        context.fillEllipse(in: circle(CGPoint(x: 216, y: 108), 7))
        context.fillEllipse(in: circle(CGPoint(x: 264, y: 108), 7))
        context.setStrokeColor(outline)
        context.setLineWidth(5)
        context.beginPath()
        context.move(to: CGPoint(x: 208, y: 138))
        context.addQuadCurve(to: CGPoint(x: 272, y: 138), control: CGPoint(x: 240, y: 172))
        context.strokePath()
        context.setStrokeColor(hair)
        context.setLineWidth(7)
        for k in 0..<9 {
            let x = 196 + CGFloat(k) * 11
            context.beginPath()
            context.move(to: CGPoint(x: x, y: 74 - abs(CGFloat(k) - 4) * -3))
            context.addQuadCurve(to: CGPoint(x: x + 8, y: 62), control: CGPoint(x: x - 6, y: 58))
            context.strokePath()
        }
        // Buttons.
        context.setFillColor(colour(250, 240, 200))
        for y in [250, 300, 350] { context.fillEllipse(in: circle(CGPoint(x: 240, y: CGFloat(y)), 7)) }
    }

    /// The drawing on off-white paper, as a photograph of a sheet would have it.
    public static func texture() -> CGImage? {
        guard let context = context(gray: false) else { return nil }
        context.setFillColor(CGColor(srgbRed: 0.98, green: 0.97, blue: 0.94, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        draw(in: context, mask: false)
        return context.makeImage()
    }

    public static func mask() -> GrayBitmap? {
        guard let context = context(gray: true) else { return nil }
        context.setFillColor(gray: 0, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        context.setShouldAntialias(false)
        draw(in: context, mask: true)
        guard let image = context.makeImage() else { return nil }
        return GrayBitmap(image)
    }

    public static func source() -> CharacterSource? {
        guard let texture = texture(), let mask = mask() else { return nil }
        return CharacterSource(config: config, texture: texture, mask: mask)
    }

    /// Write the example as a standard character folder.
    public static func write(to directory: URL) throws {
        guard let source = source() else { throw CharacterError.unreadable(CharacterFolder.textureName) }
        try CharacterFolder.write(texture: source.texture, mask: source.mask, config: source.config, to: directory)
    }
}
