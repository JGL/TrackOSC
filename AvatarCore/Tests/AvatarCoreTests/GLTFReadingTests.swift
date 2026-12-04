@testable import AvatarCore
import Foundation
import simd
import Testing

func close(_ a: SIMD3<Float>, _ b: SIMD3<Float>, _ tolerance: Float = 1e-4) -> Bool { simd_length(a - b) <= tolerance }

func data<T>(_ values: [T]) -> Data { values.withUnsafeBufferPointer { Data(buffer: $0) } }

@Suite struct GLBContainerTests {
    @Test func aContainerComesBackAsItWentIn() throws {
        let json = Data(#"{"asset":{"version":"2.0"}}"#.utf8)   // 27 bytes: needs padding
        let binary = Data([1, 2, 3, 4, 5])
        let encoded = GLBContainer(json: json, binary: binary).encoded()
        #expect(encoded.count % 4 == 0)
        #expect(GLBContainer.isGLB(encoded))
        let read = try GLBContainer(data: encoded)
        #expect(String(decoding: read.json, as: UTF8.self).trimmingCharacters(in: .whitespaces) == String(decoding: json, as: UTF8.self))
        #expect(read.binary?.prefix(5) == binary)
        #expect(read.binary?.count == 8)
        // A slice that does not start at zero reads the same.
        let offset = Data([9, 9, 9]) + encoded
        #expect(try GLBContainer(data: offset.dropFirst(3)).json == read.json)
    }

    @Test func filesThatAreNotGLBAreRefused() {
        #expect(throws: AvatarFileError.notGLB) { try GLBContainer(data: Data("not a model".utf8)) }
        #expect(throws: AvatarFileError.notGLB) { try GLBContainer(data: Data()) }
        var old = GLBContainer(json: Data("{}".utf8)).encoded()
        old[4] = 1
        #expect(throws: AvatarFileError.unsupportedVersion(1)) { try GLBContainer(data: old) }
    }

    @Test func aFileCutShortIsRefusedAndJunkAfterTheEndIsIgnored() throws {
        let whole = GLBContainer(json: Data(#"{"asset":{"version":"2.0"}}"#.utf8), binary: Data(repeating: 7, count: 64)).encoded()
        #expect(throws: AvatarFileError.self) { try GLBContainer(data: whole.prefix(whole.count - 10)) }
        #expect(throws: AvatarFileError.self) { try GLBContainer(data: whole.prefix(16)) }
        let read = try GLBContainer(data: whole + Data(repeating: 0xFF, count: 33))
        #expect(read.binary?.count == 64)
    }

    @Test func aDescriptionThatIsNotGLTFSaysWhy() {
        #expect(throws: AvatarFileError.self) { try GLTFAsset(glb: GLBContainer(json: Data("[1,2".utf8)).encoded()) }
        // A mesh without primitives is not glTF.
        let bad = GLBContainer(json: Data(#"{"asset":{"version":"2.0"},"meshes":[{"name":"x"}]}"#.utf8)).encoded()
        do {
            _ = try GLTFAsset(glb: bad)
            Issue.record("should not have read")
        } catch let error as AvatarFileError {
            if case .badJSON(let why) = error { #expect(why.contains("primitives")) } else { Issue.record("wrong error \(error)") }
        } catch { Issue.record("wrong error \(error)") }
    }
}

@Suite struct AccessorTests {
    @Test func everyComponentTypeIsReadAndNormalisedOnesAreScaled() throws {
        var builder = GLBBuilder()
        let bytes = builder.view(Data([0, 127, 255, 128]))
        let unsignedBytes = builder.accessor(view: bytes, componentType: 5121, count: 4, type: "SCALAR", extra: ["normalized": true])
        let signedBytes = builder.accessor(view: bytes, componentType: 5120, count: 4, type: "SCALAR", extra: ["normalized": true])
        let plainBytes = builder.accessor(view: bytes, componentType: 5121, count: 4, type: "SCALAR")
        let shorts = builder.accessor(view: builder.view(data([UInt16(0), 65535, 32768, 300])), componentType: 5123, count: 2, type: "VEC2", extra: ["normalized": true])
        let signedShorts = builder.accessor(view: builder.view(data([Int16(-32768), 32767, -16384, 0])), componentType: 5122, count: 4, type: "SCALAR", extra: ["normalized": true])
        let longs = builder.accessor(view: builder.view(data([UInt32(70000), 3, 2])), componentType: 5125, count: 3, type: "SCALAR")
        let floats = builder.accessor([SIMD3<Float>(1, 2, 3), SIMD3<Float>(-4.5, 0, 1e6)])
        let asset = try GLTFAsset(glb: builder.glb())

        #expect(try asset.numbers(unsignedBytes).values == [0, 127.0 / 255, 1, 128.0 / 255])
        #expect(try asset.numbers(signedBytes).values == [0, 1, -1.0 / 127, -1])
        #expect(try asset.integers(plainBytes).values == [0, 127, 255, 128])
        let s = try asset.vectors2(shorts)
        #expect(s[0] == SIMD2<Float>(0, 1))
        #expect(abs(s[1].x - 32768.0 / 65535) < 1e-6)
        #expect(try asset.numbers(signedShorts).values == [-1, 1, -16384.0 / 32767, 0])
        #expect(try asset.integers(longs).values == [70000, 3, 2])
        #expect(try asset.vectors3(floats) == [SIMD3<Float>(1, 2, 3), SIMD3<Float>(-4.5, 0, 1e6)])
    }

    @Test func interleavedViewsAreReadByTheirStride() throws {
        var builder = GLBBuilder()
        // position (3 floats) then a uv (2 floats), 20 bytes a point.
        let interleaved: [Float] = [1, 2, 3, 0.1, 0.2, 4, 5, 6, 0.3, 0.4, 7, 8, 9, 0.5, 0.6]
        let view = builder.view(data(interleaved), stride: 20)
        let positions = builder.accessor(view: view, componentType: 5126, count: 3, type: "VEC3")
        let uvs = builder.accessor(view: view, componentType: 5126, count: 3, type: "VEC2", extra: ["byteOffset": 12])
        let asset = try GLTFAsset(glb: builder.glb())
        #expect(try asset.vectors3(positions) == [SIMD3<Float>(1, 2, 3), SIMD3<Float>(4, 5, 6), SIMD3<Float>(7, 8, 9)])
        #expect(try asset.vectors2(uvs) == [SIMD2<Float>(0.1, 0.2), SIMD2<Float>(0.3, 0.4), SIMD2<Float>(0.5, 0.6)])
    }

    @Test func sparseAccessorsChangeOnlyTheirOwnElements() throws {
        var builder = GLBBuilder()
        let base = builder.view(data([Float](repeating: 1, count: 15)))
        let places = builder.view(data([UInt16(1), 4]))
        let values = builder.view(data([Float(9), 8, 7, 6, 5, 4]))
        let sparse: JSONValue = ["count": 2, "indices": ["bufferView": .number(Double(places)), "componentType": 5123], "values": ["bufferView": .number(Double(values))]]
        let overBase = builder.accessor(view: base, componentType: 5126, count: 5, type: "VEC3", extra: ["sparse": sparse])
        let asset = try GLTFAsset(glb: builder.glb())
        #expect(try asset.vectors3(overBase) == [SIMD3<Float>(1, 1, 1), SIMD3<Float>(9, 8, 7), SIMD3<Float>(1, 1, 1), SIMD3<Float>(1, 1, 1), SIMD3<Float>(6, 5, 4)])
        // With no base view the rest are zeros.
        var json = builder.json().object!
        var accessors = json["accessors"]!.array!
        var bare = accessors[overBase].object!
        bare["bufferView"] = nil
        accessors[overBase] = .object(bare)
        json["accessors"] = .array(accessors)
        let encoded = GLBContainer(json: try JSONEncoder().encode(JSONValue.object(json)), binary: builder.binary).encoded()
        #expect(try GLTFAsset(glb: encoded).vectors3(overBase)[0] == .zero)
        #expect(try GLTFAsset(glb: encoded).vectors3(overBase)[4] == SIMD3<Float>(6, 5, 4))
    }

    @Test func readingPastTheEndIsRefusedNotAttempted() throws {
        var builder = GLBBuilder()
        let view = builder.view(data([Float(1), 2, 3, 4, 5, 6]))
        let tooMany = builder.accessor(view: view, componentType: 5126, count: 3, type: "VEC3")
        let offEnd = builder.accessor(view: view, componentType: 5126, count: 2, type: "VEC3", extra: ["byteOffset": 4])
        let tooManyBytes = builder.accessor(view: view, componentType: 5121, count: 25, type: "SCALAR")
        let unknown = builder.accessor(view: view, componentType: 9999, count: 1, type: "SCALAR")
        let asset = try GLTFAsset(glb: builder.glb())
        #expect(throws: AvatarFileError.self) { try asset.vectors3(tooMany) }
        #expect(throws: AvatarFileError.self) { try asset.vectors3(offEnd) }
        #expect(throws: AvatarFileError.self) { try asset.integers(tooManyBytes) }
        #expect(throws: AvatarFileError.self) { try asset.numbers(unknown) }
        #expect(throws: AvatarFileError.self) { try asset.numbers(99) }
        // A view that runs off the end of the buffer.
        var json = builder.json().object!
        json["bufferViews"] = [["buffer": 0, "byteOffset": 16, "byteLength": 64]]
        let encoded = GLBContainer(json: try JSONEncoder().encode(JSONValue.object(json)), binary: builder.binary).encoded()
        #expect(throws: AvatarFileError.self) { try GLTFAsset(glb: encoded).bytes(ofView: 0) }
    }
}

@Suite struct ResourceTests {
    @Test func dataURIsAreDecoded() {
        #expect(GLTFAsset.dataURI("data:application/octet-stream;base64,AQID") == Data([1, 2, 3]))
        #expect(GLTFAsset.dataURI("data:text/plain,a%20b") == Data("a b".utf8))
        #expect(GLTFAsset.dataURI("model.bin") == nil)
    }

    @Test func aGLTFWithItsBufferAndPictureBesideItIsRead() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("avatarcore-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder.appendingPathComponent("textures"), withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        var builder = GLBBuilder()
        let positions = builder.accessor([SIMD3<Float>(0, 0, 0), SIMD3<Float>(1, 0, 0), SIMD3<Float>(0, 1, 0)])
        var json = builder.json().object!
        json["buffers"] = [["byteLength": .number(Double(builder.binary.count)), "uri": "my%20model.bin"]]
        json["meshes"] = [["primitives": [["attributes": ["POSITION": .number(Double(positions))], "material": 0]]]]
        json["nodes"] = [["name": "thing", "mesh": 0]]
        json["materials"] = [["pbrMetallicRoughness": ["baseColorTexture": ["index": 0]]]]
        json["textures"] = [["source": 0], ["source": 1], ["source": 2]]
        let picture = PNGWriter.png(width: 1, height: 1, pixels: [255, 0, 0, 255])
        json["images"] = [["uri": "textures/skin.png"], ["uri": .string("data:image/png;base64," + picture.base64EncodedString())], ["uri": "../secret.png"]]
        try builder.binary.write(to: folder.appendingPathComponent("my model.bin"))
        try picture.write(to: folder.appendingPathComponent("textures/skin.png"))
        try picture.write(to: folder.deletingLastPathComponent().appendingPathComponent("secret.png"))
        defer { try? FileManager.default.removeItem(at: folder.deletingLastPathComponent().appendingPathComponent("secret.png")) }
        let url = folder.appendingPathComponent("model.gltf")
        try JSONEncoder().encode(JSONValue.object(json)).write(to: url)

        let file = try AvatarFile(contentsOf: url)
        #expect(file.scene.primitives.count == 1)
        #expect(file.scene.primitives[0].positions.count == 3)
        #expect(file.scene.images[0].data == picture)
        #expect(file.scene.images[0].name == "skin")
        #expect(file.scene.images[1].data == picture)
        #expect(file.scene.images[1].mimeType == "image/png")
        // The picture outside the folder is there, but is not opened.
        #expect(file.scene.images[2].data == nil)
        #expect(file.scene.warnings.contains { $0.contains("outside its own folder") })
    }

    @Test func aFileNamedAsBinaryThatIsNotIsRefusedPlainly() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("avatarcore-\(UUID().uuidString).vrm")
        try Data("not a model".utf8).write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        #expect(throws: AvatarFileError.notGLB) { try AvatarFile(contentsOf: url) }
    }

    @Test func pathsThatLeaveTheFolderAreRefused() {
        let folder = URL(fileURLWithPath: "/tmp/models/one")
        for bad in ["../other.bin", "a/../../other.bin", "/etc/passwd", "file:///etc/passwd", "https://example.com/a.bin", "..\\other.bin"] {
            #expect(throws: AvatarFileError.self, "\(bad)") { try GLTFAsset.resolve(bad, in: folder) }
        }
        #expect((try? GLTFAsset.resolve("a/../b.bin", in: folder))?.path == "/tmp/models/one/b.bin")
        #expect((try? GLTFAsset.resolve("sub/b%20c.bin", in: folder))?.path == "/tmp/models/one/sub/b c.bin")
    }
}
