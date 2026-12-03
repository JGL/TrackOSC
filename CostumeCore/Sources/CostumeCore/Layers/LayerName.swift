//
//  LayerName.swift
//  CostumeCore
//
//  The layer naming grammar: `prefix:part[:side][.flag...]`, resolved from
//  inkscape:label → data-name → serif:id → id. Case-insensitive; spaces,
//  hyphens and underscores in parts are ignored ("upper arm" = "upperArm").
//
//    bone:torso | bone:shoulders | bone:hips | bone:neck
//    bone:upperArm:left | bone:forearm:right | bone:hand:left
//    bone:thigh:left | bone:shin:right | bone:foot:left
//    bone:arm:left | bone:leg:right     (one piece that bends; pivot = 3 points)
//    head
//    face:leftEye | face:rightEye | face:leftBrow | face:rightBrow
//    face:nose | face:mouth | face:jaw | face:face
//    hand:palm[:left|right|any] | hand:thumb | hand:index | hand:middle
//    hand:ring | hand:pinky, with an optional phalanx 1–3: hand:index:2:left
//    guide:torso | guide:shoulders | guide:head   (never drawn)
//    pivot                                        (a two-point path inside a layer)
//    prop:<name>                                  (a loose object: falls and bounces)
//    flags: .stretch .fixed .noflip .front .back
//    physics: .attach .dangle .spring on a role ride on that role's main layer;
//             .nocollide, .behind, .rain; tuning .stiff30 .damp150 .gravity50
//             .bounce80 (per cent of the sliders), .nodes8, .count20
//

import CoreGraphics
import Foundation

public enum Side: String, Sendable, Codable, CaseIterable { case left, right }

public enum BodyBone: String, Sendable, Codable, CaseIterable {
    case torso, shoulders, hips, neck, upperArm, forearm, hand, thigh, shin, foot
    /// Whether the part comes in a left and right.
    public var isSided: Bool {
        switch self {
        case .torso, .shoulders, .hips, .neck: false
        default: true
        }
    }
    /// The art axis when no pivot is drawn: vertical (top→bottom) or horizontal (left→right).
    public var defaultAxisIsHorizontal: Bool { self == .shoulders || self == .hips }
}

/// A whole limb drawn as one piece that bends at its middle joint.
public enum Limb: String, Sendable, Codable, CaseIterable {
    case arm, leg
}

public enum FacePart: String, Sendable, Codable, CaseIterable {
    case leftEye, rightEye, leftBrow, rightBrow, nose, mouth, jaw, face
}

public enum HandPart: String, Sendable, Codable, CaseIterable {
    case palm, thumb, index, middle, ring, pinky
}

public enum HandSide: String, Sendable, Codable, CaseIterable { case left, right, any }

public enum LayerRole: Sendable, Equatable {
    case bone(BodyBone, Side?)
    /// `bone:arm:left`, `bone:leg:right`: shoulder → elbow → wrist or hip → knee → ankle, bending.
    case limb(Limb, Side)
    case head
    case face(FacePart)
    case hand(HandPart, phalanx: Int?, HandSide)
    case guide(String)
    /// `prop:ball`: a loose object that falls, bounces off bodies and the stage edges.
    case prop(String)
    case pivot
    /// Drawn where it sits in the document, fitted to the stage.
    case scenery
}

public struct LayerFlags: OptionSet, Sendable, Codable {
    public let rawValue: Int
    public init(rawValue: Int) { self.rawValue = rawValue }
    /// Scale along the bone only; width follows the figure's overall scale.
    public static let stretch = LayerFlags(rawValue: 1 << 0)
    /// Never scale with the bone; only the figure's overall scale.
    public static let fixed = LayerFlags(rawValue: 1 << 1)
    /// Do not mirror when the person faces away.
    public static let noflip = LayerFlags(rawValue: 1 << 2)
    /// Only shown when facing the camera.
    public static let front = LayerFlags(rawValue: 1 << 3)
    /// Only shown when facing away.
    public static let back = LayerFlags(rawValue: 1 << 4)
    /// Rides on the main layer of the same role, drawn where it sits on that art (no physics).
    public static let attach = LayerFlags(rawValue: 1 << 5)
    /// An attachment that hangs from its first pivot point and swings (hair, tails, scarves).
    public static let dangle = LayerFlags(rawValue: 1 << 6)
    /// An attachment that stays put but lags, overshoots and settles (hats, bellies, antennae).
    public static let spring = LayerFlags(rawValue: 1 << 7)
    /// Dangles and props: pass through bodies.
    public static let nocollide = LayerFlags(rawValue: 1 << 8)
    /// Props: drawn behind the people.
    public static let behind = LayerFlags(rawValue: 1 << 9)
    /// Props: fall from the top again and again.
    public static let rain = LayerFlags(rawValue: 1 << 10)

    /// Any of the three ways of riding on another layer.
    public static let attachments: LayerFlags = [.attach, .dangle, .spring]
}

/// Per-layer physics tuning written into the name as whole numbers:
/// `.stiff30`, `.damp150`, `.gravity50`, `.bounce80` are percentages of
/// the app's sliders (100 leaves them as they are); `.nodes8` sets a
/// chain's length in links, `.count20` how many of a raining prop.
public struct LayerTuning: Sendable, Equatable {
    public var stiffness: CGFloat = 1
    public var damping: CGFloat = 1
    public var gravity: CGFloat = 1
    public var bounce: CGFloat = 1
    public var nodes: Int?
    public var count: Int?
    public init() {}
}

public struct LayerName: Sendable, Equatable {
    public var role: LayerRole
    public var flags: LayerFlags
    public var original: String
    public var tuning = LayerTuning()

    public init(role: LayerRole, flags: LayerFlags, original: String, tuning: LayerTuning = LayerTuning()) {
        self.role = role
        self.flags = flags
        self.original = original
        self.tuning = tuning
    }

    /// True for layers that ride on another layer of the same role.
    public var isAttachment: Bool { !flags.isDisjoint(with: .attachments) }

    /// nil when the label does not follow the grammar (the layer is scenery).
    public static func parse(_ label: String) -> LayerName? {
        var text = label.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        // Flags: everything after the first "." that is a known flag word.
        var flags = LayerFlags()
        var tuning = LayerTuning()
        let dotParts = text.split(separator: ".", omittingEmptySubsequences: false).map(String.init)
        if dotParts.count > 1 {
            text = dotParts[0]
            for flag in dotParts.dropFirst() {
                switch normalise(flag) {
                case "stretch": flags.insert(.stretch)
                case "fixed": flags.insert(.fixed)
                case "noflip": flags.insert(.noflip)
                case "front": flags.insert(.front)
                case "back": flags.insert(.back)
                case "attach": flags.insert(.attach)
                case "dangle": flags.insert(.dangle)
                case "spring": flags.insert(.spring)
                case "nocollide": flags.insert(.nocollide)
                case "behind": flags.insert(.behind)
                case "rain": flags.insert(.rain)
                case let word:
                    // A word and a whole number: stiff30, damp150, gravity50, bounce80, nodes8, count20.
                    let letters = String(word.prefix { $0.isLetter })
                    guard let number = Int(word.dropFirst(letters.count)), number >= 0 else { break }
                    switch letters {
                    case "stiff": tuning.stiffness = CGFloat(number) / 100
                    case "damp": tuning.damping = CGFloat(number) / 100
                    case "gravity": tuning.gravity = CGFloat(number) / 100
                    case "bounce": tuning.bounce = CGFloat(number) / 100
                    case "nodes": tuning.nodes = number
                    case "count": tuning.count = number
                    default: break
                    }
                }
            }
        }
        let parts = text.split(separator: ":", omittingEmptySubsequences: false).map { normalise(String($0)) }
        guard let prefix = parts.first else { return nil }
        let rest = Array(parts.dropFirst())

        func side(_ s: String?) -> Side? {
            switch s { case "left", "l": .left; case "right", "r": .right; default: nil }
        }

        switch prefix {
        case "bone", "body":
            guard let partName = rest.first else { return nil }
            if let limb = Self.limbNames[partName] {
                // A whole limb needs to know which side it is on.
                guard rest.count > 1, let s = side(rest[1]) else { return nil }
                return LayerName(role: .limb(limb, s), flags: flags, original: label, tuning: tuning)
            }
            guard let bone = BodyBone.allCases.first(where: { normalise($0.rawValue) == partName }) ?? Self.boneAliases[partName] else { return nil }
            let s = rest.count > 1 ? side(rest[1]) : nil
            return LayerName(role: .bone(bone, bone.isSided ? s : nil), flags: flags, original: label, tuning: tuning)
        case "head":
            return LayerName(role: .head, flags: flags, original: label, tuning: tuning)
        case "face":
            guard let partName = rest.first else { return LayerName(role: .face(.face), flags: flags, original: label, tuning: tuning) }
            guard let part = FacePart.allCases.first(where: { normalise($0.rawValue) == partName }) ?? Self.faceAliases[partName] else { return nil }
            return LayerName(role: .face(part), flags: flags, original: label, tuning: tuning)
        case "hand":
            guard let partName = rest.first else { return LayerName(role: .hand(.palm, phalanx: nil, .any), flags: flags, original: label, tuning: tuning) }
            guard let part = HandPart.allCases.first(where: { normalise($0.rawValue) == partName }) ?? Self.handAliases[partName] else { return nil }
            var phalanx: Int?
            var handSide = HandSide.any
            for extra in rest.dropFirst() {
                if let n = Int(extra), (1...3).contains(n) { phalanx = n }
                else if let s = side(extra) { handSide = s == .left ? .left : .right }
                else if extra == "any" { handSide = .any }
            }
            return LayerName(role: .hand(part, phalanx: part == .palm ? nil : phalanx, handSide), flags: flags, original: label, tuning: tuning)
        case "prop":
            return LayerName(role: .prop(rest.first ?? ""), flags: flags, original: label, tuning: tuning)
        case "guide":
            return LayerName(role: .guide(rest.first ?? ""), flags: flags, original: label, tuning: tuning)
        case "pivot":
            return LayerName(role: .pivot, flags: flags, original: label, tuning: tuning)
        default:
            return nil
        }
    }

    static func normalise(_ s: String) -> String {
        s.lowercased().filter { !" -_".contains($0) }
    }

    static let boneAliases: [String: BodyBone] = [
        "body": .torso, "chest": .torso, "spine": .torso, "pelvis": .hips, "upperarm": .upperArm,
        "lowerarm": .forearm, "upperleg": .thigh, "lowerleg": .shin, "calf": .shin, "shoulder": .shoulders, "hip": .hips,
    ]
    static let limbNames: [String: Limb] = [
        "arm": .arm, "wholearm": .arm, "fullarm": .arm, "leg": .leg, "wholeleg": .leg, "fullleg": .leg,
    ]
    static let faceAliases: [String: FacePart] = [
        "lefteyebrow": .leftBrow, "righteyebrow": .rightBrow, "lips": .mouth, "chin": .jaw, "contour": .jaw, "eyel": .leftEye, "eyer": .rightEye,
    ]
    static let handAliases: [String: HandPart] = ["little": .pinky, "pointer": .index]
}
