@testable import AvatarCore
import Foundation
import simd
import Testing

@Suite struct ExampleAvatarTests {
    static let variants: [ExampleAvatar] = [
        ExampleAvatar(format: .vrm1), ExampleAvatar(format: .vrm0), ExampleAvatar(format: .plain),
        ExampleAvatar(format: .vrm1, obscureNames: true), ExampleAvatar(format: .plain, scaledArmature: true), ExampleAvatar(format: .vrm0, obscureNames: true, scaledArmature: true),
    ]

    @Test(arguments: variants) func everyVariantReadsBackAsItWasMade(_ avatar: ExampleAvatar) throws {
        let file = try AvatarFile(glb: avatar.glb())
        let scene = file.scene
        #expect(scene.warnings.isEmpty, "\(scene.warnings)")
        #expect(file.generator == "TrackOSC avatar-example")
        // Every joint is where the figure has it, in metres, however the file's nodes were scaled or turned.
        let expected = avatar.joints
        for joint in expected {
            let index = try #require(scene.joints.firstIndex { $0.name == joint.name })
            #expect(close(scene.joints[index].restPosition, joint.position, 1e-4), "\(joint.name)")
            if joint.parent >= 0 { #expect(scene.joints[scene.joints[index].parent].name == expected[joint.parent].name) }
        }
        #expect(scene.joints.contains { $0.name == "Hat" })
        #expect(scene.joints.contains { $0.name == "Armature" } == avatar.scaledArmature)
        // Seven body parts, four face parts and the hat.
        #expect(scene.primitives.count == 12)
        #expect(scene.primitives.map(\.mesh).sorted() == [Int](repeating: 0, count: 7) + [Int](repeating: 1, count: 4) + [2])
        #expect(scene.vertexCount == 652)
        #expect(scene.primitives.allSatisfy { $0.jointWeights.allSatisfy { abs($0.x + $0.y + $0.z + $0.w - 1) < 1e-5 } })
        // The figure stands on the floor, a little under 1.9 m with its hat, facing the way its format says.
        let bounds = try #require(scene.bounds)
        #expect(abs(bounds.min.y - 0) < 0.03)
        #expect(abs(bounds.max.y - 1.875) < 0.01)
        let facing: Float = avatar.format == .vrm0 ? -1 : 1
        let toes = try #require(scene.joints.first { $0.name == expected.first { $0.key == "leftToes" }!.name })
        #expect(toes.restPosition.z * facing > 0.1)
        #expect(toes.restPosition.x * facing > 0.05)   // its left foot is on its own left
        // The hat has no skin: it rides on its own joint, at its node's scale.
        let hat = try #require(scene.primitives.first { $0.mesh == 2 })
        let hatJoint = try #require(scene.joints.firstIndex { $0.name == "Hat" })
        #expect(hat.jointIndices.allSatisfy { Int($0.x) == hatJoint })
        let hatWidth = (hat.positions.map(\.x).max() ?? 0) - (hat.positions.map(\.x).min() ?? 0)
        #expect(abs(hatWidth - 0.26) < 1e-3)
        // The cape hangs behind and faces backwards.
        let cape = scene.primitives.filter { $0.mesh == 0 }[5]
        #expect(cape.normals.allSatisfy { $0.z * facing < -0.9 } && cape.positions.allSatisfy { $0.z * facing < -0.1 })
        // The ponytail's in-between rings are shared half and half.
        let hair = scene.primitives.filter { $0.mesh == 0 }[4]
        #expect(hair.jointWeights.contains { $0.x == 0.5 && $0.y == 0.5 })
    }

    @Test func theSameFigureComesOutWhateverTheArmature() throws {
        let plain = try AvatarFile(glb: ExampleAvatar(format: .plain).glb()).scene
        let scaled = try AvatarFile(glb: ExampleAvatar(format: .plain, scaledArmature: true).glb()).scene
        #expect(plain.primitives.count == scaled.primitives.count)
        for (a, b) in zip(plain.primitives, scaled.primitives) {
            for (p, q) in zip(a.positions, b.positions) { #expect(close(p, q, 1e-4)) }
            for (p, q) in zip(a.normals, b.normals) { #expect(close(p, q, 1e-3)) }
            #expect(a.indices == b.indices)
        }
        // Under the armature the joints are turned at rest (Z up inside it), and still the same joints.
        let hips = try #require(scaled.joints.first { $0.name == "mixamorig:Hips" })
        #expect(close(hips.restRotation.act(SIMD3<Float>(0, 0, 1)), SIMD3<Float>(0, 1, 0), 1e-4))
    }

    @Test func aVRMStatesItsBonesEvenWhenTheNamesSayNothing() throws {
        for format in [ExampleAvatar.Format.vrm1, .vrm0] {
            let avatar = ExampleAvatar(format: format, obscureNames: true)
            let file = try AvatarFile(glb: avatar.glb())
            let stated = file.statedBones
            let expected = avatar.joints
            #expect(stated.count == expected.filter { $0.bone != nil }.count)
            for joint in expected {
                guard let bone = joint.bone else { continue }
                let index = try #require(stated[bone], "\(bone)")
                #expect(file.scene.joints[index].name == joint.name)
            }
            #expect(file.scene.joints.allSatisfy { $0.name.hasPrefix("n") || $0.name == "Hat" || $0.name == "Body" || $0.name == "Face" })
        }
        let plain = try AvatarFile(glb: ExampleAvatar(format: .plain).glb())
        #expect(plain.statedBones.isEmpty)
    }

    @Test func expressionsSpringsAndTermsAreRead() throws {
        for format in [ExampleAvatar.Format.vrm1, .vrm0] {
            let avatar = ExampleAvatar(format: format)
            let file = try AvatarFile(glb: avatar.glb())
            let vrm = try #require(file.vrm)
            #expect(vrm.version == (format == .vrm1 ? .v1 : .v0))
            #expect(vrm.meta.name == "Springy")
            #expect(vrm.meta.authors == ["TrackOSC"])
            #expect(vrm.meta.terms.contains(.init("Who may wear it", "everyone")))
            #expect(Set(vrm.expressions.map(\.name)) == ["aa", "blink", "blinkLeft", "blinkRight"])
            #expect(vrm.expression("aa")?.binds == [.init(mesh: 1, target: 0, weight: 1)])
            #expect(vrm.expression("blink")?.binds.map(\.target) == [1, 2])
            // One chain down the four hair joints.
            #expect(vrm.springs.count == 1)
            let names = vrm.springs[0].joints.map { file.scene.joints[file.scene.jointOfNode[$0.node]!].name }
            #expect(names == ["J_Sec_Hair1_01", "J_Sec_Hair2_01", "J_Sec_Hair3_01", "J_Sec_Hair4_01"])
            #expect(vrm.springs[0].joints.allSatisfy { $0.stiffness == 1 && abs($0.gravityPower - 0.2) < 1e-6 && abs($0.drag - 0.4) < 1e-6 })
            #expect(vrm.colliders.count == 2)
            #expect(vrm.lookAtKind == "bone")
            // Every face part carries the three morph targets by name; opening the mouth moves the mouth and nothing else.
            let face = file.scene.primitives.filter { $0.mesh == 1 }
            #expect(face.allSatisfy { $0.targets.map(\.name) == ["mouthOpen", "blinkLeft", "blinkRight"] })
            let mouth = face[2]
            let moved = file.scene.skinned(mouth, targetWeights: [1, 0, 0])
            #expect(abs((moved[0].y - mouth.positions[0].y) + 0.03) < 1e-5)
            #expect(face[0].targets[0].offsets.allSatisfy { $0 == .zero })
            // Toon materials, as a VRM's are.
            #expect(file.scene.materials.allSatisfy { $0.isToon })
        }
        let plain = try AvatarFile(glb: ExampleAvatar(format: .plain).glb())
        #expect(plain.vrm == nil)
        #expect(plain.scene.materials.allSatisfy { !$0.isToon })
    }

    @Test func materialsAndThePictureAreRead() throws {
        let scene = try AvatarFile(glb: ExampleAvatar().glb()).scene
        #expect(scene.materials.map(\.name) == ["Skin", "Shirt", "Trousers", "Shoes", "Hair", "Face", "Mouth", "Fringe", "Cape", "Band"])
        #expect(scene.materials[5].baseColourTexture == AvatarScene.Texture(image: 0, wrapS: .clamp, wrapT: .clamp, isSmooth: false))
        #expect(scene.materials[0].baseColourTexture == nil)
        #expect(scene.materials[7].alpha == .mask(0.5) && scene.materials[7].isDoubleSided)
        #expect(scene.materials[8].alpha == .blend && abs(scene.materials[8].baseColour.w - 0.45) < 1e-6)
        #expect(scene.materials[1].alpha == .opaque && !scene.materials[1].isDoubleSided)
        #expect(abs(scene.materials[1].baseColour.x - 0.8900) < 1e-3 && scene.materials[1].metallic == 0)   // 0.95 as it looks, written linear
        // The picture is a PNG, 64 pixels square, whose first row is hair and whose face starts a quarter of the way down.
        let picture = try #require(scene.images.first?.data)
        #expect(scene.images[0].mimeType == "image/png")
        #expect(picture.prefix(8) == Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]))
        #expect(picture[16..<24] == Data([0, 0, 0, 64, 0, 0, 0, 64]))
        // The face's front: picture columns run to the figure's own left (+X), rows run down.
        let face = scene.primitives.filter { $0.mesh == 1 }[0]
        #expect(face.uvs?[0] == SIMD2<Float>(0, 1))       // bottom, the figure's right
        #expect(face.uvs?[2] == SIMD2<Float>(1, 0.25))    // top, the figure's left
        #expect(face.positions[2].x > 0 && face.positions[2].y > face.positions[0].y)
    }

    @Test func aLargeSkeletonAndPicturedShineAreRead() throws {
        let file = try AvatarFile(glb: ExampleAvatar(format: .plain, extraJoints: 400).glb())
        #expect(file.scene.joints.count == 432)
        let last = try #require(file.scene.joints.first { $0.name == "J_Sec_Extra19_19" })
        #expect(file.scene.joints[last.parent].name == "J_Sec_Extra19_18")
        let band = try #require(file.scene.materials.first { $0.name == "Band" })
        #expect(band.metallicRoughnessTexture?.image == 0 && band.normalTexture?.image == 0 && band.metallic == 1)
        #expect(band.emissive.y > 0.05)
        // The VRM versions keep the band plain.
        let vrm = try AvatarFile(glb: ExampleAvatar().glb())
        #expect(vrm.scene.materials.first { $0.name == "Band" }?.normalTexture == nil)
    }

    @Test func theStrongestFourInfluencesAreKept() {
        let picked = SourceScene.strongestFour(joints: [0, 1, 2, 3, 4, 5, 9, 9, 9, 9, 9, 9], weights: [0.1, 0.3, 0.05, 0.2, 0.25, 0.1, 0, 1, 0, 0, 0, 0], perPoint: 6)
        #expect(picked.joints == [SIMD4<UInt16>(1, 4, 3, 0), SIMD4<UInt16>(9, 0, 0, 0)] || picked.joints == [SIMD4<UInt16>(1, 4, 3, 5), SIMD4<UInt16>(9, 0, 0, 0)])
        #expect(picked.weights[0].x == 0.3 && picked.weights[0].y == 0.25 && picked.weights[0].z == 0.2 && picked.weights[0].w == 0.1)
        #expect(picked.weights[1] == SIMD4<Float>(1, 0, 0, 0))
        #expect(SourceScene.strongestFour(joints: [1, 2], weights: [0.5], perPoint: 2).joints.isEmpty)
    }

    @Test func aPNGIsWellFormed() {
        let png = PNGWriter.png(width: 2, height: 1, pixels: [255, 0, 0, 255, 0, 0, 255, 128])
        // The end chunk's checksum is the same in every PNG there is.
        #expect(png.suffix(12) == Data([0, 0, 0, 0, 0x49, 0x45, 0x4E, 0x44, 0xAE, 0x42, 0x60, 0x82]))
        #expect(PNGWriter.crc32(Array("123456789".utf8)) == 0xCBF4_3926)
        // A picture bigger than one stored block still closes properly.
        let big = PNGWriter.png(width: 200, height: 200, pixels: [UInt8](repeating: 9, count: 160_000))
        #expect(big.count > 160_000 && big.suffix(4) == Data([0xAE, 0x42, 0x60, 0x82]))
    }

    @Test func theBundledSpringyIsWhatTheWriterWrites() throws {
        let bundled = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Costumes3D/Resources/Springy.vrm")
        let data = try Data(contentsOf: bundled)
        #expect(data == ExampleAvatar().glb(), "regenerate it: swift run avatar-example ../Costumes3D/Resources/Springy.vrm")
    }

    @Test func theColladaFormIsWrittenInCentimetresWithMixamosNames() {
        let written = ExampleAvatar().collada(pictureName: "face.png")
        #expect(written.text.contains("<unit meter=\"0.01\""))
        #expect(written.text.contains("<node id=\"mixamorig_Hips\" name=\"mixamorig_Hips\" sid=\"mixamorig_Hips\" type=\"JOINT\">"))
        #expect(written.text.contains("<init_from>face.png</init_from>"))
        #expect(!written.text.contains("mixamorig:"))
        #expect(written.picture.prefix(4) == Data([0x89, 0x50, 0x4E, 0x47]))
        #expect(XMLDocumentCheck.isWellFormed(written.text))
    }
}

enum XMLDocumentCheck {
    static func isWellFormed(_ text: String) -> Bool {
        let parser = XMLParser(data: Data(text.utf8))
        return parser.parse()
    }
}

@Suite struct GLTFMeshTests {
    /// A GLB with one mesh on one node, its primitive given as JSON.
    static func file(positions: [SIMD3<Float>], extra: (inout GLBBuilder, inout [String: JSONValue]) -> Void, root: [String: JSONValue] = [:]) -> Data {
        var builder = GLBBuilder()
        var primitive: [String: JSONValue] = ["attributes": ["POSITION": .number(Double(builder.accessor(positions)))]]
        extra(&builder, &primitive)
        builder.root["meshes"] = [["primitives": [.object(primitive)]]]
        builder.root["nodes"] = [["name": "node", "mesh": 0]]
        for (key, value) in root { builder.root[key] = value }
        return builder.glb()
    }

    static let square = [SIMD3<Float>(0, 0, 0), SIMD3<Float>(1, 0, 0), SIMD3<Float>(0, 1, 0), SIMD3<Float>(1, 1, 0), SIMD3<Float>(0, 2, 0)]

    @Test func stripsAndFansAreUnrolledIntoTriangles() throws {
        let strip = try AvatarFile(glb: Self.file(positions: Self.square) { _, primitive in primitive["mode"] = 5 }).scene.primitives[0]
        #expect(strip.indices == [0, 1, 2, 2, 1, 3, 2, 3, 4])
        // Every triangle of the strip faces the same way.
        for t in stride(from: 0, to: strip.indices.count, by: 3) {
            let a = strip.positions[Int(strip.indices[t])], b = strip.positions[Int(strip.indices[t + 1])], c = strip.positions[Int(strip.indices[t + 2])]
            #expect(simd_cross(b - a, c - a).z > 0)
        }
        let fan = try AvatarFile(glb: Self.file(positions: Self.square) { builder, primitive in
            primitive["mode"] = 6
            primitive["indices"] = .number(Double(builder.accessor(indices: [0, 1, 3, 2])))
        }).scene.primitives[0]
        #expect(fan.indices == [0, 1, 3, 0, 3, 2])
        // Without indices, plain triangles are the points three by three.
        let plain = try AvatarFile(glb: Self.file(positions: Array(Self.square.prefix(3))) { _, _ in }).scene.primitives[0]
        #expect(plain.indices == [0, 1, 2])
    }

    @Test func linesAndPointsAreLeftOutWithAWord() throws {
        #expect(throws: AvatarFileError.nothingToShow) { try AvatarFile(glb: Self.file(positions: Self.square) { _, primitive in primitive["mode"] = 1 }) }
    }

    @Test func moreThanFourInfluencesAreReducedToTheStrongest() throws {
        let skinned = Self.file(positions: Array(Self.square.prefix(3)), extra: { builder, primitive in
            var attributes = primitive["attributes"]!.object!
            attributes["JOINTS_0"] = .number(Double(builder.accessor(joints: [SIMD4<UInt16>(0, 1, 2, 3), SIMD4<UInt16>(0, 1, 2, 3), SIMD4<UInt16>(0, 0, 0, 0)])))
            attributes["WEIGHTS_0"] = .number(Double(builder.accessor([SIMD4<Float>(0.1, 0.1, 0.1, 0.1), SIMD4<Float>(0.4, 0.3, 0.2, 0.1), SIMD4<Float>(1, 0, 0, 0)])))
            attributes["JOINTS_1"] = .number(Double(builder.accessor(joints: [SIMD4<UInt16>(4, 5, 0, 0), SIMD4<UInt16>(0, 0, 0, 0), SIMD4<UInt16>(0, 0, 0, 0)])))
            attributes["WEIGHTS_1"] = .number(Double(builder.accessor([SIMD4<Float>(0.4, 0.2, 0, 0), SIMD4<Float>(0, 0, 0, 0), SIMD4<Float>(0, 0, 0, 0)])))
            primitive["attributes"] = .object(attributes)
        }, root: [
            "nodes": [["name": "mesh", "mesh": 0, "skin": 0], ["name": "j0"], ["name": "j1"], ["name": "j2"], ["name": "j3"], ["name": "j4"], ["name": "j5"]],
            "skins": [["joints": [1, 2, 3, 4, 5, 6]]],
        ])
        let scene = try AvatarFile(glb: skinned).scene
        let primitive = scene.primitives[0]
        func named(_ v: Int) -> [String: Float] {
            var out: [String: Float] = [:]
            for k in 0..<4 where primitive.jointWeights[v][k] > 0 { out[scene.joints[Int(primitive.jointIndices[v][k])].name, default: 0] += primitive.jointWeights[v][k] }
            return out
        }
        // Six influences of 0.4, 0.2 and four of 0.1: the strongest four are kept and made to add up to one.
        let first = named(0)
        #expect(first.count == 4)
        #expect(abs(first["j4"]! - 0.5) < 1e-5 && abs(first["j5"]! - 0.25) < 1e-5)
        #expect(abs(first.values.reduce(0, +) - 1) < 1e-5)
        #expect(named(1) == ["j0": 0.4, "j1": 0.3, "j2": 0.2, "j3": 0.1])
        #expect(named(2) == ["j0": 1])
        #expect(scene.warnings.contains { $0.contains("more than four joints") })
        // A skin with no bind matrices binds where the joints stand.
        #expect(close(primitive.positions[1], Self.square[1]))
    }

    @Test func compressionThatCannotBeReadIsSaid() throws {
        let required = Self.file(positions: Self.square, extra: { _, _ in }, root: ["extensionsRequired": ["KHR_draco_mesh_compression"]])
        #expect(throws: AvatarFileError.unsupported("Draco mesh compression")) { try AvatarFile(glb: required) }
        // One compressed part among others: the rest is shown, with a warning.
        var builder = GLBBuilder()
        let positions = builder.accessor(Array(Self.square.prefix(3)))
        builder.root["meshes"] = [["primitives": [["attributes": ["POSITION": .number(Double(positions))]],
                                                  ["attributes": ["POSITION": .number(Double(positions))], "extensions": ["KHR_draco_mesh_compression": ["bufferView": 0]]]]]]
        builder.root["nodes"] = [["mesh": 0]]
        let scene = try AvatarFile(glb: builder.glb()).scene
        #expect(scene.primitives.count == 1)
        #expect(scene.warnings.contains { $0.contains("Draco") })
        #expect(throws: AvatarFileError.nothingToShow) { try AvatarFile(glb: GLBBuilder().glb()) }
    }

    @Test func onlyTheScenesOwnNodesAreShownAndASharedMeshIsShownTwice() throws {
        var builder = GLBBuilder()
        let positions = builder.accessor(Array(Self.square.prefix(3)))
        builder.root["meshes"] = [["name": "tri", "primitives": [["attributes": ["POSITION": .number(Double(positions))]]]]]
        builder.root["nodes"] = [["name": "a", "mesh": 0, "translation": [1, 0, 0]], ["name": "b", "mesh": 0, "matrix": [2, 0, 0, 0, 0, 2, 0, 0, 0, 0, 2, 0, 0, 5, 0, 1]],
                                 ["name": "hidden", "mesh": 0], ["name": "turned", "mesh": 0, "rotation": [0, 0, 0.7071068, 0.7071068], "scale": [1, 3, 1]]]
        builder.root["scenes"] = [["nodes": [2]], ["nodes": [0, 1, 3]]]
        builder.root["scene"] = 1
        let scene = try AvatarFile(glb: builder.glb()).scene
        #expect(scene.primitives.count == 3)
        #expect(close(scene.primitives[0].positions[1], SIMD3<Float>(2, 0, 0)))
        #expect(close(scene.primitives[1].positions[1], SIMD3<Float>(2, 5, 0)))
        // Scaled, then turned a quarter round z: the point at (0, 1, 0) goes to (−3, 0, 0).
        #expect(close(scene.primitives[2].positions[2], SIMD3<Float>(-3, 0, 0)))
        #expect(!scene.joints.contains { $0.name == "hidden" })
        #expect(scene.primitives[0].name == "tri")
    }
}
