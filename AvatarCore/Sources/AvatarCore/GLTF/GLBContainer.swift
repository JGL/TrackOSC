//
//  GLBContainer.swift
//  AvatarCore
//
//  The binary wrapper of a .glb (and so of a .vrm): a twelve-byte header,
//  then chunks, the first being the glTF JSON and the second, if there is
//  one, the binary buffer.
//

import Foundation

public enum AvatarFileError: Error, LocalizedError, Equatable {
    case notGLB
    case unsupportedVersion(Int)
    case truncated(String)
    case badJSON(String)
    case missingBuffer(Int)
    case outsideFolder(String)
    case unreadable(String)
    case unsupported(String)
    case nothingToShow

    public var errorDescription: String? {
        switch self {
        case .notGLB: "This is not a binary glTF file."
        case .unsupportedVersion(let version): "This is glTF version \(version); only version 2 can be read."
        case .truncated(let what): "The file is cut short (\(what))."
        case .badJSON(let why): "The file's description could not be read: \(why)."
        case .missingBuffer(let index): "The file's data buffer \(index) is missing."
        case .outsideFolder(let path): "The file points outside its own folder (\(path)), which is not followed."
        case .unreadable(let what): "Part of the file could not be read: \(what)."
        case .unsupported(let what): "The file needs \(what), which cannot be read."
        case .nothingToShow: "The file has no meshes that can be shown."
        }
    }
}

public struct GLBContainer: Sendable, Equatable {
    public var json: Data
    public var binary: Data?

    static let magic: UInt32 = 0x4654_6C67        // "glTF"
    static let jsonChunk: UInt32 = 0x4E4F_534A    // "JSON"
    static let binaryChunk: UInt32 = 0x004E_4942  // "BIN\0"

    public init(json: Data, binary: Data? = nil) {
        self.json = json
        self.binary = binary
    }

    public static func isGLB(_ data: Data) -> Bool {
        data.count >= 4 && data.withUnsafeBytes { $0.loadUnaligned(as: UInt32.self) }.littleEndian == magic
    }

    public init(data: Data) throws {
        let data = Data(data)   // indices from zero, whatever slice was handed over
        guard data.count >= 12, Self.isGLB(data) else { throw AvatarFileError.notGLB }
        func word(_ offset: Int) -> UInt32 { data.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: offset, as: UInt32.self) }.littleEndian }
        let version = Int(word(4))
        guard version == 2 else { throw AvatarFileError.unsupportedVersion(version) }
        // The stated length may be longer than the file (cut short) or shorter (junk after it): never read past either.
        let end = min(Int(word(8)), data.count)
        var offset = 12
        var json: Data?, binary: Data?
        while offset + 8 <= end {
            let length = Int(word(offset)), kind = word(offset + 4)
            let start = offset + 8
            guard length >= 0, start + length <= end else { throw AvatarFileError.truncated("a chunk of \(length) bytes at \(offset)") }
            if kind == Self.jsonChunk, json == nil { json = data.subdata(in: start..<start + length) }
            else if kind == Self.binaryChunk, binary == nil { binary = data.subdata(in: start..<start + length) }
            offset = start + ((length + 3) & ~3)
        }
        guard let json else { throw AvatarFileError.truncated("no JSON chunk") }
        self.json = json
        self.binary = binary
    }

    /// The container as bytes: chunks padded to four bytes, JSON with spaces and the buffer with zeros.
    public func encoded() -> Data {
        func padded(_ data: Data, with byte: UInt8) -> Data {
            var out = data
            while out.count % 4 != 0 { out.append(byte) }
            return out
        }
        func word(_ value: Int) -> Data { withUnsafeBytes(of: UInt32(value).littleEndian) { Data($0) } }
        let jsonPart = padded(json, with: 0x20)
        let binaryPart = binary.map { padded($0, with: 0) }
        var out = Data()
        out.append(word(Int(Self.magic)))
        out.append(word(2))
        out.append(word(12 + 8 + jsonPart.count + (binaryPart.map { 8 + $0.count } ?? 0)))
        out.append(word(jsonPart.count))
        out.append(word(Int(Self.jsonChunk)))
        out.append(jsonPart)
        if let binaryPart {
            out.append(word(binaryPart.count))
            out.append(word(Int(Self.binaryChunk)))
            out.append(binaryPart)
        }
        return out
    }
}
