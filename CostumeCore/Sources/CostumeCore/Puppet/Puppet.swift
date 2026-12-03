//
//  Puppet.swift
//  CostumeCore
//
//  Anything a tracked person can wear: a TrackOSC costume of named layers
//  or a Pose Animator character. The app loads one with `PuppetLoader`,
//  keeps a `PuppetRig` per person, and draws the items each solve returns.
//

import CoreGraphics
import Foundation
import simd

/// One thing to draw this frame, in stage space, in order.
public enum DrawItem: @unchecked Sendable {
    /// Shapes in document space under one transform (a rigid layer).
    case layer(shapes: [SVGShape], transform: CGAffineTransform, opacity: CGFloat)
    /// Shapes already bent into stage space.
    case paths([DeformedShape], opacity: CGFloat)
    /// A textured mesh in stage space (a drawn character). The app turns it into an `.image` once per frame.
    case mesh(MeshDrawItem)
    /// A picture filling a rectangle of the stage (a mesh after rasterising).
    case image(CGImage, rect: CGRect, opacity: CGFloat)
}

public struct MeshDrawItem: @unchecked Sendable {
    /// Identifies the texture, so a renderer can keep it on the GPU.
    public var textureID: UUID
    /// Premultiplied, transparent outside the character.
    public var texture: CGImage
    /// Stage space, y down.
    public var positions: [SIMD2<Float>]
    public var uvs: [SIMD2<Float>]
    /// Triangles, in drawing order.
    public var indices: [UInt32]
    public var opacity: CGFloat

    public init(textureID: UUID, texture: CGImage, positions: [SIMD2<Float>], uvs: [SIMD2<Float>], indices: [UInt32], opacity: CGFloat) {
        self.textureID = textureID; self.texture = texture; self.positions = positions; self.uvs = uvs; self.indices = indices; self.opacity = opacity
    }

    /// The box round every point.
    public var bounds: CGRect {
        guard var lo = positions.first else { return .null }
        var hi = lo
        for p in positions { lo = simd_min(lo, p); hi = simd_max(hi, p) }
        return CGRect(x: CGFloat(lo.x), y: CGFloat(lo.y), width: CGFloat(hi.x - lo.x), height: CGFloat(hi.y - lo.y))
    }
}

/// A row for the inspector: a layer of a costume or a bone group of a character.
public struct PuppetPart: Sendable, Identifiable {
    public var id: Int
    public var label: String
    public var detail: String
    public var hasPivot: Bool
}

public enum Puppet: @unchecked Sendable {
    case layered(Costume)
    case poseAnimator(PoseAnimatorPuppet)
    case drawn(DrawnCharacter)

    public var name: String {
        switch self {
        case .layered(let c): c.name
        case .poseAnimator(let p): p.name
        case .drawn(let d): d.name
        }
    }

    public var viewBox: CGRect {
        switch self {
        case .layered(let c): c.document.viewBox
        case .poseAnimator(let p): p.viewBox
        case .drawn(let d): CGRect(x: 0, y: 0, width: d.config.width, height: d.config.height)
        }
    }

    public var warnings: [String] {
        switch self {
        case .layered(let c): c.warnings
        case .poseAnimator(let p): p.warnings
        case .drawn(let d): d.warnings
        }
    }

    public var summary: String {
        switch self {
        case .layered(let c): c.summary
        case .poseAnimator(let p): p.summary
        case .drawn(let d): d.summary
        }
    }

    public var kindName: String {
        switch self {
        case .layered: "TrackOSC costume"
        case .poseAnimator: "Pose Animator character"
        case .drawn: "Animated Drawings character"
        }
    }

    public var guideCount: Int {
        if case .layered(let c) = self { return c.guides.count }
        return 0
    }

    /// Art drawn where it sits in the document, fitted to the stage, behind everyone.
    public var sceneryShapes: [SVGShape] {
        switch self {
        case .layered(let c): c.layers.filter { $0.name.role == .scenery }.flatMap(\.shapes)
        case .poseAnimator(let p): p.scenery
        case .drawn: []
        }
    }

    public var parts: [PuppetPart] {
        switch self {
        case .layered(let c):
            return c.layers.map { layer in
                var detail = Self.roleName(layer.name.role)
                if layer.name.flags.contains(.dangle) { detail += ", dangles" }
                if layer.name.flags.contains(.spring) { detail += ", springy" }
                if layer.name.flags.contains(.attach) { detail += ", attached" }
                if layer.name.flags.contains(.rain) { detail += ", rains" }
                return PuppetPart(id: layer.id, label: layer.label, detail: detail, hasPivot: layer.pivot != nil)
            }
        case .poseAnimator(let p):
            return PoseAnimatorSkeleton.Group.allCases.map { group in
                let count = p.shapes.filter { $0.group == group }.count
                return PuppetPart(id: group.rawValue, label: group.label, detail: "\(count) \(count == 1 ? "path" : "paths")", hasPivot: false)
            }
        case .drawn(let d):
            return BodyGroup.allCases.map { group in
                PuppetPart(id: group.rawValue, label: group.label, detail: "\(d.groupTriangles[group.rawValue]) triangles", hasPivot: false)
            }
        }
    }

    static func roleName(_ role: LayerRole) -> String {
        switch role {
        case .bone(let bone, let side): "\(bone.rawValue)\(side.map { " \($0.rawValue)" } ?? "")"
        case .limb(let limb, let side): "whole \(limb.rawValue) \(side.rawValue), bends"
        case .head: "head"
        case .face(let part): "face \(part.rawValue)"
        case .hand(let part, let phalanx, let side): "hand \(part.rawValue)\(phalanx.map { " \($0)" } ?? "")\(side == .any ? "" : " \(side.rawValue)")"
        case .guide(let g): "guide \(g)"
        case .prop(let name): name.isEmpty ? "prop" : "prop \(name)"
        case .pivot: "pivot"
        case .scenery: "scenery"
        }
    }
}

public enum PuppetLoader {
    /// Parse an SVG and work out what kind of puppet it is.
    public static func load(name: String, data: Data) throws -> Puppet {
        let document = try SVGParser.parse(data: data)
        if let character = PoseAnimatorPuppet(name: name, document: document) { return .poseAnimator(character) }
        return .layered(Costume(name: name, document: document))
    }

    /// An `.svg` file, or a folder holding an Animated Drawings character.
    public static func load(name: String, contentsOf url: URL) throws -> Puppet {
        var isDirectory: ObjCBool = false
        if FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory), isDirectory.boolValue {
            return .drawn(try DrawnCharacter.load(name: name, folder: url))
        }
        return try load(name: name, data: Data(contentsOf: url))
    }
}

/// What one person's puppet looks like this frame.
public struct PuppetFrame: @unchecked Sendable {
    public var items: [DrawItem] = []
    /// Ids of the parts drawn this frame (see `Puppet.parts`).
    public var liveParts: Set<Int> = []
    /// Layered costumes: the wearer has their back to the camera. Characters: drawn mirrored.
    public var isFlipped = false
    public var debugPoints: [DebugPoint] = []
    /// The wearer's body as collision shapes (for props and the debug overlay).
    public var colliders: [Collider] = []
    /// Pixels per metre for this wearer (a torso taken as half a metre), once seen.
    public var pixelsPerMetre: CGFloat?
    /// Chain points of dangling parts (for the debug overlay).
    public var chainNodes: [[CGPoint]] = []
}

/// Per-person solver state for whichever kind of puppet they wear.
public struct PuppetRig {
    public var fadeSeconds: CGFloat = 0.3 { didSet { rig.fadeSeconds = fadeSeconds; character.fadeSeconds = fadeSeconds; drawn.fadeSeconds = fadeSeconds } }
    /// Drawn characters: keep the drawing's limb lengths, or take the wearer's.
    public var proportions = CharacterProportions.character { didSet { drawn.proportions = proportions } }
    public var mirrored = false { didSet { rig.mirrored = mirrored } }
    public var physics = PhysicsSettings() { didSet { rig.physics = physics } }

    private var rig = Rig()
    private var character = PoseAnimatorRig()
    private var drawn = CharacterRig()
    private var body = BodyColliders()

    public init() {}

    public mutating func reset() {
        rig.reset()
        character.reset()
        drawn.reset()
    }

    public mutating func solve(_ puppet: Puppet, input: RigInput, deltaTime: CGFloat) -> PuppetFrame {
        var frame = PuppetFrame()
        frame.colliders = body.build(input: input, deltaTime: deltaTime)
        frame.pixelsPerMetre = body.pixelsPerMetre
        switch puppet {
        case .layered(let costume):
            let placements = rig.solve(costume: costume, input: input, deltaTime: deltaTime,
                                       colliders: frame.colliders, pixelsPerMetre: body.pixelsPerMetre)
            frame.chainNodes = rig.chainNodes
            let byID = Dictionary(uniqueKeysWithValues: costume.layers.map { ($0.id, $0) })
            for placement in placements where placement.isVisible {
                guard let layer = byID[placement.layerID], layer.name.role != .scenery else { continue }
                frame.liveParts.insert(layer.id)
                if let deformed = placement.deformed {
                    frame.items.append(.paths(deformed, opacity: placement.opacity))
                } else {
                    frame.items.append(.layer(shapes: layer.shapes, transform: placement.transform, opacity: placement.opacity))
                }
            }
            frame.isFlipped = rig.isFacingAway
        case .poseAnimator(let p):
            let solved = character.solve(puppet: p, input: input, deltaTime: deltaTime)
            frame.items = solved.items
            frame.liveParts = solved.liveGroups
            frame.debugPoints = solved.debug
            frame.isFlipped = character.isMirrored
        case .drawn(let d):
            frame.items = drawn.solve(character: d, input: input, deltaTime: deltaTime)
            if !frame.items.isEmpty { frame.liveParts = Set(BodyGroup.allCases.map(\.rawValue)) }
            frame.isFlipped = drawn.sidesSwapped
        }
        return frame
    }
}
