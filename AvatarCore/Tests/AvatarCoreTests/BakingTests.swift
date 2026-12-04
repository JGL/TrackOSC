@testable import AvatarCore
import Foundation
import simd
import Testing

func translation(_ x: Float, _ y: Float, _ z: Float) -> simd_float4x4 {
    var m = matrix_identity_float4x4
    m.columns.3 = SIMD4<Float>(x, y, z, 1)
    return m
}

func turn(_ degrees: Float, _ axis: SIMD3<Float>) -> simd_float4x4 { simd_float4x4(simd_quatf(angle: degrees * .pi / 180, axis: simd_normalize(axis))) }

func scaling(_ s: Float) -> simd_float4x4 { simd_float4x4(diagonal: SIMD4<Float>(s, s, s, 1)) }

func apply(_ m: simd_float4x4, _ p: SIMD3<Float>) -> SIMD3<Float> { let r = m * SIMD4<Float>(p, 1); return SIMD3<Float>(r.x, r.y, r.z) }

/// Skinning as glTF defines it, on the file's own nodes: the reference the baked figure must agree with.
func referenceSkinning(_ scene: SourceScene, mesh: SourceScene.Mesh, primitive: SourceScene.Primitive, locals: [simd_float4x4]? = nil) -> [SIMD3<Float>] {
    var world: [simd_float4x4] = []
    for (i, node) in scene.nodes.enumerated() {
        let local = locals?[i] ?? node.local
        world.append(node.parent >= 0 ? world[node.parent] * local : local)
    }
    guard let skinIndex = mesh.skin, let joints = primitive.joints, let weights = primitive.weights else {
        return primitive.positions.map { apply(world[mesh.node], $0) }
    }
    let skin = scene.skins[skinIndex]
    return primitive.positions.indices.map { v in
        var sum = SIMD3<Float>.zero
        for k in 0..<4 where weights[v][k] > 0 {
            let j = Int(joints[v][k])
            sum += apply(world[skin.joints[j]] * skin.inverseBinds[j] * skin.bindShape, primitive.positions[v]) * weights[v][k]
        }
        return sum
    }
}

/// A strip along +Y, two metres long, carried by two joints: A below one metre, B above, half each at the middle.
func stripPrimitive() -> SourceScene.Primitive {
    var primitive = SourceScene.Primitive()
    for step in 0...4 {
        let y = Float(step) * 0.5
        for x in [Float(-0.1), 0.1] {
            primitive.positions.append(SIMD3<Float>(x, y, 0))
            let weightB: Float = y < 1 ? 0 : (y == 1 ? 0.5 : 1)
            primitive.joints = (primitive.joints ?? []) + [SIMD4<UInt16>(0, 1, 0, 0)]
            primitive.weights = (primitive.weights ?? []) + [SIMD4<Float>(1 - weightB, weightB, 0, 0)]
        }
    }
    for step in 0..<4 {
        let a = UInt32(step * 2)
        primitive.indices += [a, a + 1, a + 3, a, a + 3, a + 2]
    }
    return primitive
}

/// The strip under an armature in centimetres with Z up, bound with B straight but resting with B bent 30°.
func stripScene() -> SourceScene {
    var scene = SourceScene()
    let armature = turn(-90, SIMD3<Float>(1, 0, 0)) * scaling(0.01)
    scene.nodes = [
        .init(name: "Armature", parent: -1, local: armature),
        .init(name: "A", parent: 0, local: matrix_identity_float4x4),
        .init(name: "B", parent: 1, local: translation(0, 0, 100) * turn(30, SIMD3<Float>(1, 0, 0))),
        .init(name: "Mesh", parent: -1, local: translation(5, 5, 5)),   // a skinned mesh's own node does not move it
    ]
    let bindA = armature, bindB = armature * translation(0, 0, 100)
    scene.skins = [.init(joints: [1, 2], inverseBinds: [simd_inverse(bindA), simd_inverse(bindB)])]
    scene.meshes = [.init(node: 3, skin: 0, primitives: [stripPrimitive()], source: 0)]
    return scene
}

@Suite struct BakingTests {
    @Test func aScaledTurnedSkeletonWithABentRestPoseBakesToWhereItStands() {
        let source = stripScene()
        let scene = source.bake()
        #expect(scene.primitives.count == 1)
        let expected = referenceSkinning(source, mesh: source.meshes[0], primitive: source.meshes[0].primitives[0])
        for (got, want) in zip(scene.primitives[0].positions, expected) { #expect(close(got, want), "\(got) should be \(want)") }
        // The top of the strip leans 30° from the middle.
        #expect(close(scene.primitives[0].positions[8], SIMD3<Float>(-0.1, 1 + cos(.pi / 6), sin(.pi / 6))))
        // Joints: the armature, A and B, and the mesh's own node; rigid, in metres, where the file's nodes are.
        #expect(scene.joints.map(\.name) == ["Armature", "A", "B", "Mesh"])
        #expect(scene.joints.map(\.parent) == [-1, 0, 1, -1])
        #expect(close(scene.joints[2].restPosition, SIMD3<Float>(0, 1, 0)))
        #expect(scene.jointOfNode == [0: 0, 1: 1, 2: 2, 3: 3])
        // With nothing posed, ordinary skinning gives the baked points back.
        for (got, want) in zip(scene.skinned(scene.primitives[0]), scene.primitives[0].positions) { #expect(close(got, want)) }
    }

    @Test func posingTheBakedFigureMatchesPosingTheFile() {
        let source = stripScene()
        let scene = source.bake()
        let extra = simd_quatf(angle: 0.7, axis: simd_normalize(SIMD3<Float>(0.3, 1, -0.5)))
        // In the file: B's local transform gains the extra turn.
        var locals = source.nodes.map(\.local)
        locals[2] = locals[2] * simd_float4x4(extra)
        let expected = referenceSkinning(source, mesh: source.meshes[0], primitive: source.meshes[0].primitives[0], locals: locals)
        // In the baked figure: the same extra turn on joint B's rest rotation.
        var rotations = scene.localRest().rotations
        rotations[2] = rotations[2] * extra
        let got = scene.skinned(scene.primitives[0], localRotations: rotations)
        for (g, w) in zip(got, expected) { #expect(close(g, w, 2e-4), "\(g) should be \(w)") }
        // And it did move.
        #expect(!close(got[9], scene.primitives[0].positions[9], 0.05))
    }

    @Test func twoSkinsThatBindOneJointDifferentlyBothComeOutRight() {
        var source = SourceScene()
        source.nodes = [.init(name: "Root", parent: -1, local: matrix_identity_float4x4), .init(name: "Bone", parent: 0, local: translation(0, 1, 0))]
        // The second mesh was modelled at half size and a different place; its inverse bind makes up for it.
        source.skins = [.init(joints: [1], inverseBinds: [simd_inverse(translation(0, 1, 0))]),
                        .init(joints: [1], inverseBinds: [simd_inverse(translation(0, 1, 0)) * scaling(2) * translation(3, 0, 0)])]
        var first = SourceScene.Primitive()
        first.positions = [SIMD3<Float>(0, 1, 0), SIMD3<Float>(1, 1, 0), SIMD3<Float>(0, 2, 0)]
        first.indices = [0, 1, 2]
        first.joints = [.zero, .zero, .zero]
        first.weights = [SIMD4<Float>(1, 0, 0, 0), SIMD4<Float>(1, 0, 0, 0), SIMD4<Float>(1, 0, 0, 0)]
        var second = first
        second.positions = first.positions.map { $0 / 2 - SIMD3<Float>(3, 0, 0) }
        source.meshes = [.init(node: 0, skin: 0, primitives: [first], source: 0), .init(node: 0, skin: 1, primitives: [second], source: 1)]
        let scene = source.bake()
        #expect(scene.primitives.count == 2)
        for (a, b) in zip(scene.primitives[0].positions, scene.primitives[1].positions) { #expect(close(a, b)) }
        #expect(scene.primitives[0].jointIndices[0].x == scene.primitives[1].jointIndices[0].x)
        #expect(scene.primitives.map(\.mesh) == [0, 1])
        // Turning the one joint carries both the same way.
        var rotations = scene.localRest().rotations
        rotations[1] = simd_quatf(angle: 1, axis: SIMD3<Float>(0, 0, 1))
        for (a, b) in zip(scene.skinned(scene.primitives[0], localRotations: rotations), scene.skinned(scene.primitives[1], localRotations: rotations)) { #expect(close(a, b)) }
    }

    @Test func aMeshWithNoSkinRidesOnItsNode() {
        var source = SourceScene()
        source.nodes = [.init(name: "Head", parent: -1, local: translation(0, 1.5, 0)),
                        .init(name: "Hat", parent: 0, local: translation(0, 0.2, 0) * turn(90, SIMD3<Float>(0, 1, 0)) * scaling(2))]
        var box = SourceScene.Primitive()
        box.positions = [SIMD3<Float>(0, 0, 0), SIMD3<Float>(0.1, 0, 0), SIMD3<Float>(0, 0.1, 0)]
        box.normals = [SIMD3<Float>(0, 0, 1), SIMD3<Float>(0, 0, 1), SIMD3<Float>(0, 0, 1)]
        box.indices = [0, 1, 2]
        source.meshes = [.init(node: 1, skin: nil, primitives: [box], source: 0)]
        let scene = source.bake()
        let hat = scene.jointOfNode[1]!
        #expect(scene.joints[hat].name == "Hat")
        #expect(close(scene.primitives[0].positions[1], SIMD3<Float>(0, 1.7, -0.2)))   // x turned to −z, doubled
        #expect(close(scene.primitives[0].positions[2], SIMD3<Float>(0, 1.9, 0)))
        #expect(close(scene.primitives[0].normals[0], SIMD3<Float>(1, 0, 0)))
        #expect(scene.primitives[0].jointIndices.allSatisfy { $0.x == UInt16(hat) })
        #expect(scene.primitives[0].jointWeights.allSatisfy { $0 == SIMD4<Float>(1, 0, 0, 0) })
        // The joint is rigid: the node's scale is in the points, not in the joint.
        #expect(abs(simd_length(scene.joints[hat].restRotation.act(SIMD3<Float>(1, 0, 0))) - 1) < 1e-5)
        // Turning the head carries the hat.
        var rotations = scene.localRest().rotations
        rotations[0] = simd_quatf(angle: .pi / 2, axis: SIMD3<Float>(0, 0, 1))
        #expect(close(scene.skinned(scene.primitives[0], localRotations: rotations)[2], SIMD3<Float>(-0.4, 1.5, 0)))
    }

    @Test func aMirroredNodeKeepsItsFacesOutward() {
        var source = SourceScene()
        var mirror = matrix_identity_float4x4
        mirror.columns.0.x = -1
        source.nodes = [.init(name: "Mirrored", parent: -1, local: mirror)]
        var triangle = SourceScene.Primitive()
        triangle.positions = [SIMD3<Float>(0, 0, 0), SIMD3<Float>(1, 0, 0), SIMD3<Float>(0, 1, 0)]
        triangle.normals = [SIMD3<Float>(0, 0, 1), SIMD3<Float>(0, 0, 1), SIMD3<Float>(0, 0, 1)]
        triangle.indices = [0, 1, 2]
        source.meshes = [.init(node: 0, skin: nil, primitives: [triangle], source: 0)]
        let primitive = source.bake().primitives[0]
        let p = primitive.positions, i = primitive.indices.map(Int.init)
        let facing = simd_normalize(simd_cross(p[i[1]] - p[i[0]], p[i[2]] - p[i[0]]))
        #expect(close(facing, SIMD3<Float>(0, 0, 1)))
        #expect(close(primitive.normals[0], SIMD3<Float>(0, 0, 1)))
    }

    @Test func missingNormalsAreWorkedOutAndBadTrianglesLeftOut() {
        var source = SourceScene()
        source.nodes = [.init(name: "Node", parent: -1, local: matrix_identity_float4x4)]
        var quad = SourceScene.Primitive()
        quad.positions = [SIMD3<Float>(0, 0, 0), SIMD3<Float>(1, 0, 0), SIMD3<Float>(1, 0, -1), SIMD3<Float>(0, 0, -1)]
        quad.indices = [0, 1, 2, 0, 2, 3, 0, 1, 99]
        source.meshes = [.init(node: 0, skin: nil, primitives: [quad], source: 0)]
        let scene = source.bake()
        #expect(scene.primitives[0].indices == [0, 1, 2, 0, 2, 3])
        #expect(scene.primitives[0].normals.allSatisfy { close($0, SIMD3<Float>(0, 1, 0)) })
        #expect(scene.warnings.contains { $0.contains("1 triangles") })
        #expect(scene.warnings.contains { $0.contains("normals") })
    }

    @Test func weightsAreTidiedAndStrayPointsStayPut() {
        var source = stripScene()
        var primitive = stripPrimitive()
        primitive.weights![0] = SIMD4<Float>(2, 2, 0, 0)            // not summing to one
        primitive.weights![1] = SIMD4<Float>(0, 0, 0, 0)            // nothing claims it
        primitive.weights![2] = SIMD4<Float>(.nan, 1, -3, 0)        // rubbish
        primitive.joints![3] = SIMD4<UInt16>(7, 0, 0, 0)            // a joint the skin does not have
        primitive.weights![3] = SIMD4<Float>(0.5, 0.5, 0, 0)
        source.meshes[0].primitives = [primitive]
        let scene = source.bake()
        let w = scene.primitives[0].jointWeights
        #expect(w[0] == SIMD4<Float>(0.5, 0.5, 0, 0))
        #expect(w[1] == SIMD4<Float>(1, 0, 0, 0))
        #expect(w[2] == SIMD4<Float>(0, 1, 0, 0))
        #expect(w[3] == SIMD4<Float>(0, 1, 0, 0))
        #expect(w.allSatisfy { abs($0.x + $0.y + $0.z + $0.w - 1) < 1e-6 })
        #expect(scene.warnings.contains { $0.contains("joints their skin does not have") })
        #expect(scene.primitives[0].positions.allSatisfy { $0.x.isFinite && $0.y.isFinite && $0.z.isFinite })
    }

    @Test func morphTargetsTurnWithTheirPoints() {
        var source = SourceScene()
        source.nodes = [.init(name: "Node", parent: -1, local: turn(90, SIMD3<Float>(0, 0, 1)) * scaling(2))]
        var triangle = SourceScene.Primitive()
        triangle.positions = [SIMD3<Float>(0, 0, 0), SIMD3<Float>(1, 0, 0), SIMD3<Float>(0, 1, 0)]
        triangle.indices = [0, 1, 2]
        triangle.targets = [.init(name: "up", offsets: [SIMD3<Float>(1, 0, 0), .zero, .zero]), .init(name: "wrong", offsets: [.zero])]
        source.meshes = [.init(node: 0, skin: nil, primitives: [triangle], source: 0)]
        let primitive = source.bake().primitives[0]
        #expect(primitive.targets.map(\.name) == ["up"])   // a target of the wrong length is dropped
        #expect(close(primitive.targets[0].offsets[0], SIMD3<Float>(0, 2, 0)))
        let scene = source.bake()
        #expect(close(scene.skinned(primitive, targetWeights: [0.5])[0], SIMD3<Float>(0, 1, 0)))
    }

    @Test func loopsAndStrayParentsDoNotHang() {
        var source = SourceScene()
        source.nodes = [.init(name: "a", parent: 1, local: matrix_identity_float4x4), .init(name: "b", parent: 0, local: matrix_identity_float4x4),
                        .init(name: "c", parent: 77, local: translation(1, 0, 0)), .init(name: "self", parent: 3, local: matrix_identity_float4x4)]
        var triangle = SourceScene.Primitive()
        triangle.positions = [SIMD3<Float>(0, 0, 0), SIMD3<Float>(1, 0, 0), SIMD3<Float>(0, 1, 0)]
        triangle.indices = [0, 1, 2]
        source.meshes = [.init(node: 2, skin: nil, primitives: [triangle], source: 0), .init(node: 0, skin: nil, primitives: [triangle], source: 1)]
        let scene = source.bake()
        // The mesh on a sound node is shown; the one inside the loop is not.
        #expect(scene.primitives.count == 1)
        #expect(close(scene.primitives[0].positions[0], SIMD3<Float>(1, 0, 0)))
    }

    @Test func jointPathsAreUniqueEvenWhenNamesRepeat() {
        var scene = AvatarScene()
        let identity = simd_quatf(angle: 0, axis: SIMD3<Float>(0, 1, 0))
        scene.joints = [.init(name: "Root", parent: -1, restRotation: identity, restPosition: .zero, node: 0),
                        .init(name: "Bone", parent: 0, restRotation: identity, restPosition: .zero, node: 1),
                        .init(name: "Bone", parent: 0, restRotation: identity, restPosition: .zero, node: 2),
                        .init(name: "", parent: 1, restRotation: identity, restPosition: .zero, node: 7),
                        .init(name: "a/b", parent: 1, restRotation: identity, restPosition: .zero, node: 8)]
        let paths = scene.jointPaths
        #expect(Set(paths).count == 5)
        #expect(paths[0] == "Root" && paths[1] == "Root/Bone" && paths[3] == "Root/Bone/node7" && paths[4] == "Root/Bone/a_b")
        #expect(paths[2].hasPrefix("Root/Bone"))
    }
}
