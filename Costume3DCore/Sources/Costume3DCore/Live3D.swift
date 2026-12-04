//
//  Live3D.swift
//  Costume3DCore
//
//  A tracked 3D body as it arrives: the 17 joints of /poses3d/arr.
//

import Foundation
import simd

/// The 17 joints of /poses3d/arr (JointOrder.body3D17), metres, camera space.
public enum Body3D {
    public static let root = 0, spine = 1, centerShoulder = 2, centerHead = 3, topHead = 4
    public static let leftShoulder = 5, leftElbow = 6, leftWrist = 7
    public static let rightShoulder = 8, rightElbow = 9, rightWrist = 10
    public static let leftHip = 11, leftKnee = 12, leftAnkle = 13
    public static let rightHip = 14, rightKnee = 15, rightAnkle = 16
    public static let edges: [(Int, Int)] = [(0, 1), (1, 2), (2, 3), (3, 4), (2, 5), (5, 6), (6, 7), (2, 8), (8, 9), (9, 10), (0, 11), (11, 12), (12, 13), (0, 14), (14, 15), (15, 16)]
}

/// One tracked 3D body: 17 joints in Body3D order.
public struct Live3D: Sendable {
    public var joints: [SIMD3<Float>]
    public var bodyHeight: Float
    public init(joints: [SIMD3<Float>], bodyHeight: Float) {
        self.joints = joints
        self.bodyHeight = bodyHeight
    }
}
