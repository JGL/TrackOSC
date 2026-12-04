//
//  AccessorReader.swift
//  AvatarCore
//
//  Reads glTF accessors: any component type, normalised integers,
//  interleaved views (byteStride) and sparse accessors, into plain arrays.
//  Every read is checked against the bytes that are actually there.
//

import Foundation
import simd

extension GLTFAsset {
    enum Component: Int {
        case int8 = 5120, uint8 = 5121, int16 = 5122, uint16 = 5123, uint32 = 5125, float = 5126
        var size: Int {
            switch self {
            case .int8, .uint8: 1
            case .int16, .uint16: 2
            case .uint32, .float: 4
            }
        }
    }

    static func componentCount(ofType type: String) -> Int? {
        switch type {
        case "SCALAR": 1
        case "VEC2": 2
        case "VEC3": 3
        case "VEC4", "MAT2": 4
        case "MAT3": 9
        case "MAT4": 16
        default: nil
        }
    }

    /// Every component of an accessor as a number, element after element. Normalised integers become −1…1 or 0…1.
    public func numbers(_ index: Int) throws -> (values: [Float], components: Int) {
        // Plain floats, by far the commonest and the bulkiest (positions, morph targets), are read straight across.
        if let accessor = document.accessors?[safe: index], accessor.componentType == Component.float.rawValue, accessor.sparse == nil,
           let viewIndex = accessor.bufferView, let components = Self.componentCount(ofType: accessor.type), accessor.count >= 0, accessor.count <= 50_000_000 {
            let bytes = try bytes(ofView: viewIndex)
            let elementSize = 4 * components
            let stride = max(document.bufferViews?[viewIndex].byteStride ?? elementSize, 1)
            let offset = accessor.byteOffset ?? 0
            guard accessor.count == 0 || (offset >= 0 && offset + (accessor.count - 1) * stride + elementSize <= bytes.count) else { throw AvatarFileError.truncated("accessor \(index)") }
            var values = [Float](repeating: 0, count: accessor.count * components)
            values.withUnsafeMutableBytes { out in
                bytes.withUnsafeBytes { source in
                    if stride == elementSize {
                        out.copyMemory(from: UnsafeRawBufferPointer(rebasing: source[offset..<offset + out.count]))
                    } else {
                        for element in 0..<accessor.count {
                            let from = offset + element * stride
                            UnsafeMutableRawBufferPointer(rebasing: out[element * elementSize..<(element + 1) * elementSize])
                                .copyMemory(from: UnsafeRawBufferPointer(rebasing: source[from..<from + elementSize]))
                        }
                    }
                }
            }
            return (values, components)   // glTF is little-endian, as is every Mac
        }
        let raw = try rawNumbers(index, normalise: true)
        return (raw.values.map(Float.init), raw.components)
    }

    /// Every component as a whole number (indices, joint numbers).
    public func integers(_ index: Int) throws -> (values: [UInt32], components: Int) {
        let raw = try rawNumbers(index, normalise: false)
        return (raw.values.map { $0 < 0 ? 0 : UInt32($0) }, raw.components)
    }

    private func rawNumbers(_ index: Int, normalise: Bool) throws -> (values: [Double], components: Int) {
        guard let accessors = document.accessors, accessors.indices.contains(index) else { throw AvatarFileError.unreadable("accessor \(index) does not exist") }
        let accessor = accessors[index]
        guard let component = Component(rawValue: accessor.componentType), let components = Self.componentCount(ofType: accessor.type) else {
            throw AvatarFileError.unreadable("accessor \(index) is of an unknown kind")
        }
        guard accessor.count >= 0, accessor.count <= 50_000_000 else { throw AvatarFileError.unreadable("accessor \(index) has an impossible count") }
        var values = [Double](repeating: 0, count: accessor.count * components)
        let normalised = normalise && accessor.normalized == true

        func read(_ bytes: Data, offset: Int, stride: Int?, component: Component, components: Int, count: Int, normalised: Bool, into write: (Int, Double) -> Void, what: String) throws {
            let elementSize = component.size * components
            let stride = max(stride ?? elementSize, 1)
            guard count == 0 || (offset >= 0 && offset + (count - 1) * stride + elementSize <= bytes.count) else { throw AvatarFileError.truncated(what) }
            bytes.withUnsafeBytes { buffer in
                for element in 0..<count {
                    let base = offset + element * stride
                    for c in 0..<components {
                        let at = base + c * component.size
                        let value: Double
                        switch component {
                        case .float: value = Double(Float(bitPattern: buffer.loadUnaligned(fromByteOffset: at, as: UInt32.self).littleEndian))
                        case .uint32: value = Double(buffer.loadUnaligned(fromByteOffset: at, as: UInt32.self).littleEndian)
                        case .uint16:
                            let v = Double(buffer.loadUnaligned(fromByteOffset: at, as: UInt16.self).littleEndian)
                            value = normalised ? v / 65535 : v
                        case .int16:
                            let v = Double(Int16(littleEndian: buffer.loadUnaligned(fromByteOffset: at, as: Int16.self)))
                            value = normalised ? max(v / 32767, -1) : v
                        case .uint8:
                            let v = Double(buffer[at])
                            value = normalised ? v / 255 : v
                        case .int8:
                            let v = Double(Int8(bitPattern: buffer[at]))
                            value = normalised ? max(v / 127, -1) : v
                        }
                        write(element * components + c, value)
                    }
                }
            }
        }

        if let viewIndex = accessor.bufferView {
            let bytes = try bytes(ofView: viewIndex)
            let stride = document.bufferViews?[viewIndex].byteStride
            try values.withUnsafeMutableBufferPointer { out in
                try read(bytes, offset: accessor.byteOffset ?? 0, stride: stride, component: component, components: components, count: accessor.count, normalised: normalised,
                         into: { out[$0] = $1 }, what: "accessor \(index)")
            }
        }
        if let sparse = accessor.sparse, sparse.count > 0 {
            guard let indexComponent = Component(rawValue: sparse.indices.componentType) else { throw AvatarFileError.unreadable("accessor \(index) has sparse indices of an unknown kind") }
            var places = [Int](repeating: 0, count: sparse.count)
            try read(try bytes(ofView: sparse.indices.bufferView), offset: sparse.indices.byteOffset ?? 0, stride: nil, component: indexComponent, components: 1, count: sparse.count,
                     normalised: false, into: { places[$0] = Int($1) }, what: "the sparse indices of accessor \(index)")
            var changed = [Double](repeating: 0, count: sparse.count * components)
            try read(try bytes(ofView: sparse.values.bufferView), offset: sparse.values.byteOffset ?? 0, stride: nil, component: component, components: components, count: sparse.count,
                     normalised: normalised, into: { changed[$0] = $1 }, what: "the sparse values of accessor \(index)")
            for (k, place) in places.enumerated() where place >= 0 && place < accessor.count {
                for c in 0..<components { values[place * components + c] = changed[k * components + c] }
            }
        }
        return (values, components)
    }

    public func vectors3(_ index: Int) throws -> [SIMD3<Float>] {
        let (values, components) = try numbers(index)
        guard components >= 3 else { throw AvatarFileError.unreadable("accessor \(index) should hold three numbers each") }
        return stride(from: 0, to: values.count - components + 1, by: components).map { SIMD3<Float>(values[$0], values[$0 + 1], values[$0 + 2]) }
    }

    public func vectors2(_ index: Int) throws -> [SIMD2<Float>] {
        let (values, components) = try numbers(index)
        guard components >= 2 else { throw AvatarFileError.unreadable("accessor \(index) should hold two numbers each") }
        return stride(from: 0, to: values.count - components + 1, by: components).map { SIMD2<Float>(values[$0], values[$0 + 1]) }
    }

    public func vectors4(_ index: Int) throws -> [SIMD4<Float>] {
        let (values, components) = try numbers(index)
        guard components >= 4 else { throw AvatarFileError.unreadable("accessor \(index) should hold four numbers each") }
        return stride(from: 0, to: values.count - components + 1, by: components).map { SIMD4<Float>(values[$0], values[$0 + 1], values[$0 + 2], values[$0 + 3]) }
    }

    /// Column-major 4 × 4 matrices, as glTF writes them.
    public func matrices(_ index: Int) throws -> [simd_float4x4] {
        let (values, components) = try numbers(index)
        guard components == 16 else { throw AvatarFileError.unreadable("accessor \(index) should hold matrices") }
        return stride(from: 0, to: values.count, by: 16).map { o in
            simd_float4x4(columns: (SIMD4<Float>(values[o], values[o + 1], values[o + 2], values[o + 3]), SIMD4<Float>(values[o + 4], values[o + 5], values[o + 6], values[o + 7]),
                                    SIMD4<Float>(values[o + 8], values[o + 9], values[o + 10], values[o + 11]), SIMD4<Float>(values[o + 12], values[o + 13], values[o + 14], values[o + 15])))
        }
    }
}

extension Array {
    subscript(safe index: Int) -> Element? { indices.contains(index) ? self[index] : nil }
}
