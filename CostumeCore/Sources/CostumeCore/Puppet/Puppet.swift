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

/// One thing to draw this frame, in stage space, in order.
public enum DrawItem: @unchecked Sendable {
    /// Shapes in document space under one transform (a rigid layer).
    case layer(shapes: [SVGShape], transform: CGAffineTransform, opacity: CGFloat)
    /// Shapes already bent into stage space.
    case paths([DeformedShape], opacity: CGFloat)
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

    public var name: String {
        switch self {
        case .layered(let c): c.name
        case .poseAnimator(let p): p.name
        }
    }

    public var viewBox: CGRect {
        switch self {
        case .layered(let c): c.document.viewBox
        case .poseAnimator(let p): p.viewBox
        }
    }

    public var warnings: [String] {
        switch self {
        case .layered(let c): c.warnings
        case .poseAnimator(let p): p.warnings
        }
    }

    public var summary: String {
        switch self {
        case .layered(let c): c.summary
        case .poseAnimator(let p): p.summary
        }
    }

    public var kindName: String {
        switch self {
        case .layered: "TrackOSC costume"
        case .poseAnimator: "Pose Animator character"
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
        }
    }

    public var parts: [PuppetPart] {
        switch self {
        case .layered(let c):
            return c.layers.map { PuppetPart(id: $0.id, label: $0.label, detail: Self.roleName($0.name.role), hasPivot: $0.pivot != nil) }
        case .poseAnimator(let p):
            return PoseAnimatorSkeleton.Group.allCases.map { group in
                let count = p.shapes.filter { $0.group == group }.count
                return PuppetPart(id: group.rawValue, label: group.label, detail: "\(count) \(count == 1 ? "path" : "paths")", hasPivot: false)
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

    public static func load(name: String, contentsOf url: URL) throws -> Puppet {
        try load(name: name, data: Data(contentsOf: url))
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
}

/// Per-person solver state for whichever kind of puppet they wear.
public struct PuppetRig {
    public var fadeSeconds: CGFloat = 0.3 { didSet { rig.fadeSeconds = fadeSeconds; character.fadeSeconds = fadeSeconds } }
    public var mirrored = false { didSet { rig.mirrored = mirrored } }

    private var rig = Rig()
    private var character = PoseAnimatorRig()

    public init() {}

    public mutating func reset() {
        rig.reset()
        character.reset()
    }

    public mutating func solve(_ puppet: Puppet, input: RigInput, deltaTime: CGFloat) -> PuppetFrame {
        var frame = PuppetFrame()
        switch puppet {
        case .layered(let costume):
            let placements = rig.solve(costume: costume, input: input, deltaTime: deltaTime)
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
        }
        return frame
    }
}
