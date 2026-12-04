//
//  JointNameParser.swift
//  Costume3DCore
//
//  Reads a joint's name the way a person would: drops the path, the
//  namespace and the rigging tool's prefixes, splits it into words, finds
//  which side it is on, and says what part of the body the words name.
//  Works across Mixamo ("mixamorig:LeftForeArm"), Unreal ("lowerarm_l"),
//  Blender's Rigify ("DEF-forearm.L"), VRoid ("J_Bip_L_LowerArm"), Apple
//  ("left_forearm_joint") and plain names ("Left Elbow").
//

import Foundation

public struct ParsedJointName: Sendable, Equatable {
    public enum Part: Sendable, Equatable {
        case hips, trunk, neck, head, jaw, eye
        case shoulder, upperArm, lowerArm, arm, hand
        case upperLeg, lowerLeg, leg, foot, toes
        case finger(Finger)
    }
    public enum Finger: String, Sendable, CaseIterable { case thumb, index, middle, ring, little }

    /// The name without its path and namespace.
    public var leaf: String
    public var words: [String]
    public var numbers: [Int]
    public var side: BodySide?
    /// A joint that helps the rig rather than being a bone of the body: twist, IK, an end marker, hair.
    public var isHelper: Bool
    public var part: Part?
    /// The tool the name's prefix gives away, if any.
    public var schemeHint: String?
}

public enum JointNameParser {
    static let helperWords: Set<String> = ["twist", "roll", "ik", "pole", "ctrl", "control", "helper", "end", "nub", "tip", "target", "offset", "corrective",
                                           "metacarpal", "palm", "sec", "spring", "hair", "skirt", "bust", "tail", "ear", "wing", "prop", "attach", "socket", "top",
                                           "lid", "eyeball", "upperlid", "lowerlid", "nose", "chin", "tongue", "teeth", "brow"]

    public static func parse(_ name: String) -> ParsedJointName {
        var leaf = name
        if let slash = leaf.lastIndex(where: { $0 == "/" || $0 == "|" }) { leaf = String(leaf[leaf.index(after: slash)...]) }
        var hint: String?
        if let colon = leaf.lastIndex(of: ":") {
            if leaf[..<colon].lowercased().hasPrefix("mixamorig") { hint = "Mixamo" }
            leaf = String(leaf[leaf.index(after: colon)...])
        }
        var helper = false
        var stem = leaf
        func strip(_ pattern: String, _ scheme: String?, helperIfMatched: Bool = false) {
            guard let range = stem.range(of: pattern, options: [.regularExpression, .caseInsensitive]), range.lowerBound == stem.startIndex else { return }
            stem = String(stem[range.upperBound...])
            if let scheme { hint = scheme }
            if helperIfMatched { helper = true }
        }
        strip("^mixamorig[0-9]*[_:]?", "Mixamo")
        strip("^(ORG|MCH)[-_]", "Rigify", helperIfMatched: true)
        strip("^DEF[-_]", "Rigify")
        strip("^J_Sec_", "VRoid", helperIfMatched: true)
        strip("^J_Adj_", "VRoid")
        strip("^J_Bip_", "VRoid")
        strip("^Bip[0-9]*[ _]", nil)
        strip("^(bn|jnt|joint|b)_", nil)
        for suffix in ["_joint", "_jnt", "_bone"] where stem.lowercased().hasSuffix(suffix) {
            stem = String(stem.dropLast(suffix.count))
            if suffix == "_joint", hint == nil, stem.contains("_") || stem == "hips" || stem == "head" { hint = "Apple" }
        }

        // Words: split on punctuation, on case changes and between letters and digits.
        var words: [String] = [], numbers: [Int] = []
        var current = ""
        func flush() {
            guard !current.isEmpty else { return }
            if let number = Int(current) { numbers.append(number) } else { words.append(current.lowercased()) }
            current = ""
        }
        var previous: Character?
        let characters = Array(stem)
        for (i, character) in characters.enumerated() {
            if !(character.isLetter || character.isNumber) { flush(); previous = nil; continue }
            if let previous {
                let next = i + 1 < characters.count ? characters[i + 1] : nil
                let boundary = (previous.isLowercase && character.isUppercase)
                    || (previous.isLetter != character.isLetter)
                    || (previous.isUppercase && character.isUppercase && (next?.isLowercase ?? false) && current.count > 1)
                if boundary { flush() }
            }
            current.append(character)
            previous = character
        }
        flush()

        // The side: a whole word anywhere, or a single letter at either end.
        var side: BodySide?
        if let index = words.firstIndex(where: { $0 == "left" || $0 == "right" }) {
            side = words[index] == "left" ? .left : .right
            words.remove(at: index)
        } else if words.count > 1, let last = words.last, last == "l" || last == "r" {
            side = last == "l" ? .left : .right
            words.removeLast()
        } else if words.count > 1, let first = words.first, first == "l" || first == "r" {
            side = first == "l" ? .left : .right
            words.removeFirst()
        } else if let first = words.first, first.count > 2, let range = first.range(of: "^[lr](?=(shldr|thigh|shin|foot|hand|toe|collar|forearm|arm|leg))", options: .regularExpression) {
            // DAZ-style "lShldr", "rThigh" once lowercased and unsplit.
            side = first.hasPrefix("l") ? .left : .right
            words[0] = String(first[range.upperBound...])
        }
        words.removeAll { $0 == "c" || $0 == "center" || $0 == "centre" || $0 == "m" }
        if hint == nil, side != nil, leaf.range(of: "_[lr]$", options: .regularExpression) != nil, leaf == leaf.lowercased(), numbers.allSatisfy({ $0 < 10 }) { hint = "Unreal" }
        if words.contains(where: helperWords.contains) { helper = true }

        var parsed = ParsedJointName(leaf: leaf, words: words, numbers: numbers, side: side, isHelper: helper, part: nil, schemeHint: hint)
        // A helper's own words ("twist", "end", "ik") are not part of the body's name.
        parsed.part = part(words: words.filter { !helperWords.contains($0) }, side: side)
        return parsed
    }

    static func part(words: [String], side: BodySide?) -> ParsedJointName.Part? {
        var words = words
        // Fingers first: "hand" or "f" in front of a finger's name is only a prefix.
        let fingers: [String: ParsedJointName.Finger] = ["thumb": .thumb, "index": .index, "middle": .middle, "mid": .middle, "ring": .ring, "pinky": .little, "pinkie": .little, "little": .little]
        if let word = words.first(where: { fingers[$0] != nil }), let finger = fingers[word] { return .finger(finger) }
        words.removeAll { $0 == "f" || $0 == "base" || $0 == "start" }
        let core = words.joined()
        switch core {
        case "hips", "pelvis": return .hips
        case "hip": return side == nil ? .hips : .upperLeg
        case "spine", "chest", "upperchest", "abdomen", "torso", "ribcage", "waist", "lowerspine", "upperspine", "spinelower", "spineupper": return .trunk
        case "neck": return .neck
        case "head": return .head
        case "jaw": return .jaw
        case "eye", "faceeye": return .eye
        case "shoulder", "clavicle", "collar": return .shoulder
        case "upperarm", "uparm", "armupper", "shldr": return .upperArm
        case "forearm", "lowerarm", "armlower", "elbow": return .lowerArm
        case "arm": return .arm
        case "hand", "wrist": return .hand
        case "upleg", "upperleg", "thigh", "legupper": return .upperLeg
        case "lowerleg", "calf", "shin", "knee", "leglower": return .lowerLeg
        case "leg": return .leg
        case "foot", "ankle": return .foot
        case "toe", "toes", "ball": return .toes
        default: return nil
        }
    }
}
