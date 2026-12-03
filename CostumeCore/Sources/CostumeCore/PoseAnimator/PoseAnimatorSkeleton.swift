//
//  PoseAnimatorSkeleton.swift
//  CostumeCore
//
//  The skeleton Google's Pose Animator (github.com/yemount/pose-animator,
//  Apache-2.0) expects in a character SVG: named joints drawn as circles
//  in a `skeleton` group, and bones defined between them in its code
//  (illustrationGen/skeleton.js). Reproduced here so unmodified Pose
//  Animator characters load: 12 body joints, 73 face points, 12 body
//  bones, 68 face bones, and the six bone groups paths are bound within.
//

import Foundation

public enum PoseAnimatorSkeleton {
    public static let bodyJoints = [
        "leftShoulder", "rightShoulder", "leftElbow", "rightElbow", "leftWrist", "rightWrist",
        "leftHip", "rightHip", "leftKnee", "rightKnee", "leftAnkle", "rightAnkle",
    ]

    /// Index into the 17 PoseNet-order joints for each body joint above.
    public static let bodyJointIndices = [5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16]

    public static let facePoints: [String] = {
        var names: [String] = []
        for side in ["right", "left"] {
            names += (0...4).map { "\(side)Brow\($0)" }
            names += (0...5).map { "\(side)Eye\($0)" }
            names += ["\(side)Nose0", "\(side)Nose1", "\(side)MouthCorner",
                      "\(side)UpperLipTop0", "\(side)UpperLipTop1", "\(side)UpperLipBottom1",
                      "\(side)LowerLipTop0", "\(side)LowerLipBottom0", "\(side)LowerLipBottom1", "\(side)MiddleLip"]
            names += (0...7).map { "\(side)Jaw\($0)" }
            names += ["\(side)Top0", "\(side)Top1"]
        }
        names += (0...4).map { "nose\($0)" }
        names += ["upperLipTopMid", "upperLipBottomMid", "lowerLipTopMid", "lowerLipBottomMid", "jawMid", "topMid"]
        return names
    }()

    /// Every keypoint name, body first.
    public static let allPoints = bodyJoints + facePoints
    public static let indexByName: [String: Int] = Dictionary(uniqueKeysWithValues: allPoints.enumerated().map { ($1, $0) })

    /// The known name a label starts with (labels may carry Illustrator's copy suffixes), longest first.
    public static func pointName(for label: String) -> String? {
        if indexByName[label] != nil { return label }
        return sortedByLength.first { label.hasPrefix($0) }
    }
    private static let sortedByLength = allPoints.sorted { $0.count > $1.count }

    public enum Group: Int, CaseIterable, Sendable {
        case torso, leftLeg, rightLeg, leftArm, rightArm, face
        public var label: String {
            switch self {
            case .torso: "Torso"
            case .leftLeg: "Left leg"
            case .rightLeg: "Right leg"
            case .leftArm: "Left arm"
            case .rightArm: "Right arm"
            case .face: "Face"
            }
        }
    }

    public struct BoneDefinition: Sendable {
        public let a: String
        public let b: String
        public let group: Group
        public var isFace: Bool { group == .face }
    }

    public static let bones: [BoneDefinition] = {
        func b(_ a: String, _ c: String, _ g: Group) -> BoneDefinition { BoneDefinition(a: a, b: c, group: g) }
        var list: [BoneDefinition] = [
            b("leftShoulder", "rightShoulder", .torso), b("rightShoulder", "rightHip", .torso),
            b("leftHip", "rightHip", .torso), b("leftShoulder", "leftHip", .torso),
            b("leftShoulder", "leftElbow", .leftArm), b("leftElbow", "leftWrist", .leftArm),
            b("rightShoulder", "rightElbow", .rightArm), b("rightElbow", "rightWrist", .rightArm),
            b("leftHip", "leftKnee", .leftLeg), b("leftKnee", "leftAnkle", .leftLeg),
            b("rightHip", "rightKnee", .rightLeg), b("rightKnee", "rightAnkle", .rightLeg),
        ]
        func f(_ a: String, _ c: String) { list.append(b(a, c, .face)) }
        // Outline.
        f("topMid", "rightTop0"); f("topMid", "leftTop0")
        for side in ["left", "right"] {
            f("\(side)Top0", "\(side)Top1"); f("\(side)Top1", "\(side)Jaw2")
            for i in 2...6 { f("\(side)Jaw\(i)", "\(side)Jaw\(i + 1)") }
            f("\(side)Jaw7", "jawMid")
        }
        // Eyes (closed loops) and brows.
        for side in ["left", "right"] {
            for i in 0...5 { f("\(side)Eye\(i)", "\(side)Eye\((i + 1) % 6)") }
        }
        for side in ["left", "right"] {
            for i in 0...3 { f("\(side)Brow\(i)", "\(side)Brow\(i + 1)") }
        }
        // Nose.
        for i in 0...3 { f("nose\(i)", "nose\(i + 1)") }
        for side in ["left", "right"] { f("\(side)Nose0", "\(side)Nose1"); f("\(side)Nose1", "nose4") }
        // Mouth: from each corner along the four lip lines to their middles.
        for side in ["right", "left"] {
            f("\(side)MouthCorner", "\(side)UpperLipTop0"); f("\(side)UpperLipTop0", "\(side)UpperLipTop1"); f("\(side)UpperLipTop1", "upperLipTopMid")
            f("\(side)MouthCorner", "\(side)MiddleLip"); f("\(side)MiddleLip", "\(side)UpperLipBottom1"); f("\(side)UpperLipBottom1", "upperLipBottomMid")
            f("\(side)MiddleLip", "\(side)LowerLipTop0"); f("\(side)LowerLipTop0", "lowerLipTopMid")
            f("\(side)MouthCorner", "\(side)LowerLipBottom0"); f("\(side)LowerLipBottom0", "\(side)LowerLipBottom1"); f("\(side)LowerLipBottom1", "lowerLipBottomMid")
        }
        return list
    }()
}
