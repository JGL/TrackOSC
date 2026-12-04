//
//  GLTFDocument.swift
//  AvatarCore
//
//  The JSON of a glTF 2.0 file, as far as showing a rigged figure needs
//  it: nodes, meshes, skins, accessors, materials, textures and images.
//  Extensions are kept as loose JSON for the readers that know them.
//

import Foundation

public struct GLTFDocument: Decodable, Sendable {
    public struct Asset: Decodable, Sendable {
        public var version: String?
        public var generator: String?
    }

    public struct Scene: Decodable, Sendable {
        public var name: String?
        public var nodes: [Int]?
    }

    public struct Node: Decodable, Sendable {
        public var name: String?
        public var children: [Int]?
        public var mesh: Int?
        public var skin: Int?
        public var matrix: [Float]?
        public var translation: [Float]?
        public var rotation: [Float]?
        public var scale: [Float]?
        public var extensions: [String: JSONValue]?
    }

    public struct Primitive: Decodable, Sendable {
        public var attributes: [String: Int]
        public var indices: Int?
        public var material: Int?
        public var mode: Int?
        public var targets: [[String: Int]]?
        public var extras: JSONValue?
        public var extensions: [String: JSONValue]?
    }

    public struct Mesh: Decodable, Sendable {
        public var name: String?
        public var primitives: [Primitive]
        public var weights: [Float]?
        public var extras: JSONValue?
    }

    public struct Skin: Decodable, Sendable {
        public var name: String?
        public var inverseBindMatrices: Int?
        public var skeleton: Int?
        public var joints: [Int]
    }

    public struct Accessor: Decodable, Sendable {
        public struct Sparse: Decodable, Sendable {
            public struct Indices: Decodable, Sendable {
                public var bufferView: Int
                public var byteOffset: Int?
                public var componentType: Int
            }
            public struct Values: Decodable, Sendable {
                public var bufferView: Int
                public var byteOffset: Int?
            }
            public var count: Int
            public var indices: Indices
            public var values: Values
        }
        public var bufferView: Int?
        public var byteOffset: Int?
        public var componentType: Int
        public var normalized: Bool?
        public var count: Int
        public var type: String
        public var sparse: Sparse?
    }

    public struct BufferView: Decodable, Sendable {
        public var buffer: Int
        public var byteOffset: Int?
        public var byteLength: Int
        public var byteStride: Int?
        public var extensions: [String: JSONValue]?
    }

    public struct Buffer: Decodable, Sendable {
        public var uri: String?
        public var byteLength: Int
    }

    public struct TextureInfo: Decodable, Sendable {
        public var index: Int
        public var texCoord: Int?
        public var scale: Float?
        public var extensions: [String: JSONValue]?
    }

    public struct PBR: Decodable, Sendable {
        public var baseColorFactor: [Float]?
        public var baseColorTexture: TextureInfo?
        public var metallicFactor: Float?
        public var roughnessFactor: Float?
        public var metallicRoughnessTexture: TextureInfo?
    }

    public struct Material: Decodable, Sendable {
        public var name: String?
        public var pbrMetallicRoughness: PBR?
        public var normalTexture: TextureInfo?
        public var occlusionTexture: TextureInfo?
        public var emissiveTexture: TextureInfo?
        public var emissiveFactor: [Float]?
        public var alphaMode: String?
        public var alphaCutoff: Float?
        public var doubleSided: Bool?
        public var extensions: [String: JSONValue]?
    }

    public struct Texture: Decodable, Sendable {
        public var name: String?
        public var source: Int?
        public var sampler: Int?
        public var extensions: [String: JSONValue]?
    }

    public struct Image: Decodable, Sendable {
        public var name: String?
        public var uri: String?
        public var mimeType: String?
        public var bufferView: Int?
    }

    public struct Sampler: Decodable, Sendable {
        public var magFilter: Int?
        public var minFilter: Int?
        public var wrapS: Int?
        public var wrapT: Int?
    }

    public var asset: Asset?
    public var scene: Int?
    public var scenes: [Scene]?
    public var nodes: [Node]?
    public var meshes: [Mesh]?
    public var skins: [Skin]?
    public var accessors: [Accessor]?
    public var bufferViews: [BufferView]?
    public var buffers: [Buffer]?
    public var materials: [Material]?
    public var textures: [Texture]?
    public var images: [Image]?
    public var samplers: [Sampler]?
    public var extensionsUsed: [String]?
    public var extensionsRequired: [String]?
    public var extensions: [String: JSONValue]?

    public static func decode(_ json: Data) throws -> GLTFDocument {
        do {
            return try JSONDecoder().decode(GLTFDocument.self, from: json)
        } catch let error as DecodingError {
            throw AvatarFileError.badJSON(Self.describe(error))
        } catch {
            throw AvatarFileError.badJSON(error.localizedDescription)
        }
    }

    private static func describe(_ error: DecodingError) -> String {
        func path(_ context: DecodingError.Context) -> String {
            context.codingPath.map { $0.intValue.map { "[\($0)]" } ?? $0.stringValue }.joined(separator: ".")
        }
        switch error {
        case .keyNotFound(let key, let context): return "\u{201C}\(key.stringValue)\u{201D} is missing at \(path(context))"
        case .typeMismatch(_, let context), .valueNotFound(_, let context): return "an unexpected value at \(path(context))"
        case .dataCorrupted(let context): return context.codingPath.isEmpty ? "it is not JSON" : "a damaged value at \(path(context))"
        @unknown default: return "it is not what glTF describes"
        }
    }
}
