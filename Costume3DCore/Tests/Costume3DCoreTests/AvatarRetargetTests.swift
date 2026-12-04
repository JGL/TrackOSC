//
//  AvatarRetargetTests.swift
//
//  Files read by AvatarCore, posed by this package: the two halves the
//  app joins. A VRM's own bone list, or names alone, must give a rig the
//  solver can pose, whichever way the file faces and whatever its nodes'
//  scale.
//

import AvatarCore
import Foundation
import simd
import Testing
@testable import Costume3DCore

/// The rest pose the app builds from a file that has been read.
func restPose(of scene: AvatarScene) -> RestPose {
    let local = scene.localRest()
    return RestPose(paths: scene.jointPaths, parents: scene.joints.map(\.parent), localRotations: local.rotations, localTranslations: local.translations)
}

@Suite("Avatars from glTF and VRM")
struct AvatarRetargetTests {
    static let variants: [ExampleAvatar] = [
        ExampleAvatar(format: .vrm1), ExampleAvatar(format: .vrm0), ExampleAvatar(format: .plain),
        ExampleAvatar(format: .vrm1, obscureNames: true), ExampleAvatar(format: .vrm0, obscureNames: true, scaledArmature: true), ExampleAvatar(format: .plain, scaledArmature: true),
    ]

    @Test(arguments: variants) func aFileIsPosedByTheLiveBody(_ avatar: ExampleAvatar) throws {
        let file = try AvatarFile(glb: avatar.glb())
        let rest = restPose(of: file.scene)
        let rig = try #require(HumanoidRig(rest: rest, stated: file.statedBones))
        #expect(rig.map.canAnimate, "\(rig.map.missingRequired)")
        #expect(rig.map.warnings.isEmpty, "\(rig.map.warnings)")
        // Every bone the figure has is found, and is the joint the figure says.
        for joint in avatar.joints {
            guard let name = joint.bone, let bone = HumanBone(rawValue: name) else { continue }
            let found = try #require(rig.map.bones[bone], "\(name)")
            #expect(file.scene.joints[found].name == joint.name, "\(name)")
            #expect(rig.map.sources[bone] == (avatar.format == .plain ? rig.map.sources[bone] : .stated))
        }
        if avatar.format == .plain { #expect(rig.map.scheme == "Mixamo") }
        #expect(rig.map.spineChain.count == 3)

        // The model is 1.52 m to its head joint, so about 1.64 m tall by the solver's reckoning.
        #expect(abs(rig.restHeight - 1.52 * 1.67 / 1.55) < 0.03)

        for (name, live) in livePoses() + [("turned", turned(livePoses()[1].live, degrees: 140))] {
            let result = solve(rig, live)
            let positions = solvedPositions(rest, result)
            func bone(_ a: HumanBone, _ b: HumanBone) -> SIMD3<Float> { simd_normalize(positions[rig.map.bones[b]!] - positions[rig.map.bones[a]!]) }
            func liveDirection(_ a: Int, _ b: Int) -> SIMD3<Float> { simd_normalize(live.joints[b] - live.joints[a]) }
            #expect(simd_dot(bone(.leftUpperArm, .leftLowerArm), liveDirection(Body3D.leftShoulder, Body3D.leftElbow)) > 0.999, "\(name) left upper arm")
            #expect(simd_dot(bone(.leftLowerArm, .leftHand), liveDirection(Body3D.leftElbow, Body3D.leftWrist)) > 0.999, "\(name) left forearm")
            #expect(simd_dot(bone(.rightUpperArm, .rightLowerArm), liveDirection(Body3D.rightShoulder, Body3D.rightElbow)) > 0.999, "\(name) right upper arm")
            #expect(simd_dot(bone(.rightLowerArm, .rightHand), liveDirection(Body3D.rightElbow, Body3D.rightWrist)) > 0.999, "\(name) right forearm")
            #expect(simd_dot(bone(.leftUpperLeg, .leftLowerLeg), liveDirection(Body3D.leftHip, Body3D.leftKnee)) > 0.999, "\(name) left thigh")
            #expect(simd_dot(bone(.rightLowerLeg, .rightFoot), liveDirection(Body3D.rightKnee, Body3D.rightAnkle)) > 0.999, "\(name) right shin")
            #expect(simd_dot(bone(.hips, .neck), liveDirection(Body3D.root, Body3D.centerShoulder)) > 0.999, "\(name) trunk")
            // The model faces the way the body faces, whichever way its file had it facing: toes point ahead of the heels.
            let across = liveDirection(Body3D.rightHip, Body3D.leftHip)
            let ahead = simd_cross(across, SIMD3<Float>(0, 1, 0))
            if name != "legs" { #expect(simd_dot(bone(.rightFoot, .rightToes), ahead) > 0.8, "\(name) facing") }
            #expect(simd_dot(positions[rig.map.bones[.leftUpperArm]!] - positions[rig.map.bones[.rightUpperArm]!], across) > 0.2, "\(name) left is left")
            #expect(abs(result.scale - live.bodyHeight / rig.restHeight) < 1e-4)
        }
    }

    @Test func posingMovesThePointsNotJustTheJoints() throws {
        // The left hand's block follows the left wrist: skin the mesh with the solver's rotations and look where it went.
        let avatar = ExampleAvatar(format: .vrm0)
        let file = try AvatarFile(glb: avatar.glb())
        let rest = restPose(of: file.scene)
        let rig = try #require(HumanoidRig(rest: rest, stated: file.statedBones))
        let live = livePoses()[1].live
        let result = solve(rig, live)
        let hand = try #require(rig.map.bones[.leftHand]), forearm = try #require(rig.map.bones[.leftLowerArm])
        let skin = try #require(file.scene.primitives.first { $0.name.hasPrefix("Body") && $0.jointIndices.contains { Int($0.x) == hand } })
        let posed = file.scene.skinned(skin, localRotations: result.localRotations)
        let joints = file.scene.worldTransforms(localRotations: result.localRotations).positions
        let handPoints = skin.positions.indices.filter { Int(skin.jointIndices[$0].x) == hand }.map { posed[$0] }
        #expect(!handPoints.isEmpty)
        let centre = handPoints.reduce(SIMD3<Float>.zero, +) / Float(handPoints.count)
        // The hand's block lies just beyond the wrist, along the forearm's live direction.
        let along = simd_normalize(live.joints[Body3D.leftWrist] - live.joints[Body3D.leftElbow])
        #expect(simd_dot(simd_normalize(centre - joints[hand]), along) > 0.99)
        #expect(abs(simd_length(centre - joints[hand]) - 0.045) < 0.005)
        #expect(simd_dot(simd_normalize(joints[hand] - joints[forearm]), along) > 0.999)
    }
}
