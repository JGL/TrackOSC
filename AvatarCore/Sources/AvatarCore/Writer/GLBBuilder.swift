//
//  GLBBuilder.swift
//  AvatarCore
//
//  Writes a binary glTF: numbers go into one buffer through buffer views
//  and accessors, the rest of the document is set as JSON by the caller.
//  Used for the example figure and for the tests' own small files.
//

import Foundation
import simd

public struct GLBBuilder: Sendable {
    public private(set) var binary = Data()
    public private(set) var bufferViews: [JSONValue] = []
    public private(set) var accessors: [JSONValue] = []
    /// Everything else of the document: nodes, meshes, skins, materials, extensions …
    public var root: [String: JSONValue] = ["asset": ["version": "2.0", "generator": "TrackOSC avatar-example"]]

    public init() {}

    /// Add bytes as a buffer view (aligned to four bytes) and return its index.
    @discardableResult
    public mutating func view(_ data: Data, target: Int? = nil, stride: Int? = nil) -> Int {
        while binary.count % 4 != 0 { binary.append(0) }
        var view: [String: JSONValue] = ["buffer": 0, "byteOffset": .number(Double(binary.count)), "byteLength": .number(Double(data.count))]
        if let target { view["target"] = .number(Double(target)) }
        if let stride { view["byteStride"] = .number(Double(stride)) }
        binary.append(data)
        bufferViews.append(.object(view))
        return bufferViews.count - 1
    }

    @discardableResult
    public mutating func accessor(view: Int, componentType: Int, count: Int, type: String, extra: [String: JSONValue] = [:]) -> Int {
        var accessor: [String: JSONValue] = ["bufferView": .number(Double(view)), "componentType": .number(Double(componentType)), "count": .number(Double(count)), "type": .string(type)]
        for (key, value) in extra { accessor[key] = value }
        accessors.append(.object(accessor))
        return accessors.count - 1
    }

    private static func bytes(_ floats: [Float]) -> Data { floats.withUnsafeBufferPointer { Data(buffer: $0) } }

    public mutating func accessor(_ values: [SIMD3<Float>], withBounds: Bool = false, target: Int? = 34962) -> Int {
        var extra: [String: JSONValue] = [:]
        if withBounds, let first = values.first {
            var low = first, high = first
            for value in values { low = simd_min(low, value); high = simd_max(high, value) }
            extra["min"] = .numbers([low.x, low.y, low.z]); extra["max"] = .numbers([high.x, high.y, high.z])
        }
        return accessor(view: view(Self.bytes(values.flatMap { [$0.x, $0.y, $0.z] }), target: target), componentType: 5126, count: values.count, type: "VEC3", extra: extra)
    }

    public mutating func accessor(_ values: [SIMD2<Float>]) -> Int {
        accessor(view: view(Self.bytes(values.flatMap { [$0.x, $0.y] }), target: 34962), componentType: 5126, count: values.count, type: "VEC2")
    }

    public mutating func accessor(_ values: [SIMD4<Float>]) -> Int {
        accessor(view: view(Self.bytes(values.flatMap { [$0.x, $0.y, $0.z, $0.w] }), target: 34962), componentType: 5126, count: values.count, type: "VEC4")
    }

    public mutating func accessor(_ values: [simd_float4x4]) -> Int {
        let floats = values.flatMap { m in [m.columns.0, m.columns.1, m.columns.2, m.columns.3].flatMap { [$0.x, $0.y, $0.z, $0.w] } }
        return accessor(view: view(Self.bytes(floats)), componentType: 5126, count: values.count, type: "MAT4")
    }

    /// Joint numbers, four per point, as unsigned shorts.
    public mutating func accessor(joints values: [SIMD4<UInt16>]) -> Int {
        let shorts = values.flatMap { [$0.x, $0.y, $0.z, $0.w] }
        return accessor(view: view(shorts.withUnsafeBufferPointer { Data(buffer: $0) }, target: 34962), componentType: 5123, count: values.count, type: "VEC4")
    }

    /// Triangle indices, as shorts when they fit.
    public mutating func accessor(indices values: [UInt32]) -> Int {
        if (values.max() ?? 0) < 65535 {
            let shorts = values.map { UInt16($0) }
            return accessor(view: view(shorts.withUnsafeBufferPointer { Data(buffer: $0) }, target: 34963), componentType: 5123, count: values.count, type: "SCALAR")
        }
        return accessor(view: view(values.withUnsafeBufferPointer { Data(buffer: $0) }, target: 34963), componentType: 5125, count: values.count, type: "SCALAR")
    }

    /// The whole document as JSON (with the buffer, its views and accessors filled in).
    public func json() -> JSONValue {
        var document = root
        document["buffers"] = [["byteLength": .number(Double(binary.count))]]
        document["bufferViews"] = .array(bufferViews)
        document["accessors"] = .array(accessors)
        return .object(document)
    }

    public func glb() -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        let json = (try? encoder.encode(json())) ?? Data("{}".utf8)
        return GLBContainer(json: json, binary: binary.isEmpty ? nil : binary).encoded()
    }
}
