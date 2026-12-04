//
//  GLTFAsset.swift
//  AvatarCore
//
//  A glTF document together with its bytes: the one binary chunk of a
//  .glb or .vrm, or the buffers a .gltf names (written into the file as
//  data: URIs, or as files beside it). Nothing outside the file's own
//  folder is ever opened.
//

import Foundation

public struct GLTFAsset: Sendable {
    public var document: GLTFDocument
    /// One per `document.buffers`; nil where a buffer could not be found.
    public var buffers: [Data?]
    /// The folder of a .gltf, for the images it names.
    public var folder: URL?

    public init(document: GLTFDocument, buffers: [Data?], folder: URL? = nil) {
        self.document = document
        self.buffers = buffers
        self.folder = folder
    }

    /// Read a .glb, .vrm or .gltf file.
    public init(contentsOf url: URL) throws {
        let data = try Data(contentsOf: url, options: .mappedIfSafe)
        if GLBContainer.isGLB(data) {
            try self.init(glb: data)
        } else if ["glb", "vrm"].contains(url.pathExtension.lowercased()) {
            throw AvatarFileError.notGLB
        } else {
            try self.init(json: data, folder: url.deletingLastPathComponent())
        }
    }

    public init(glb data: Data) throws {
        let container = try GLBContainer(data: data)
        let document = try GLTFDocument.decode(container.json)
        var buffers: [Data?] = []
        for (index, buffer) in (document.buffers ?? []).enumerated() {
            if let uri = buffer.uri {
                buffers.append(Self.dataURI(uri))   // a .glb has no folder to look in
            } else {
                buffers.append(index == 0 ? container.binary : nil)
            }
        }
        self.init(document: document, buffers: buffers)
    }

    public init(json: Data, folder: URL?) throws {
        let document = try GLTFDocument.decode(json)
        var buffers: [Data?] = []
        for buffer in document.buffers ?? [] {
            guard let uri = buffer.uri else { buffers.append(nil); continue }
            if let inline = Self.dataURI(uri) { buffers.append(inline); continue }
            guard let folder else { buffers.append(nil); continue }
            buffers.append(try? Data(contentsOf: try Self.resolve(uri, in: folder), options: .mappedIfSafe))
        }
        self.init(document: document, buffers: buffers, folder: folder)
    }

    // MARK: - URIs

    /// The bytes of a `data:` URI, or nil if it is not one.
    static func dataURI(_ uri: String) -> Data? {
        guard uri.hasPrefix("data:"), let comma = uri.firstIndex(of: ",") else { return nil }
        let header = uri[uri.index(uri.startIndex, offsetBy: 5)..<comma]
        let body = String(uri[uri.index(after: comma)...])
        if header.hasSuffix(";base64") { return Data(base64Encoded: body, options: .ignoreUnknownCharacters) }
        return body.removingPercentEncoding.map { Data($0.utf8) }
    }

    static func mimeType(ofDataURI uri: String) -> String? {
        guard uri.hasPrefix("data:"), let comma = uri.firstIndex(of: ",") else { return nil }
        let header = uri[uri.index(uri.startIndex, offsetBy: 5)..<comma]
        return header.split(separator: ";").first.map(String.init)
    }

    /// A relative path inside `folder`. Absolute paths, other schemes and paths that climb out are refused.
    static func resolve(_ uri: String, in folder: URL) throws -> URL {
        let path = uri.removingPercentEncoding ?? uri
        if path.hasPrefix("/") || path.hasPrefix("\\") || path.contains("://") || path.hasPrefix("file:") { throw AvatarFileError.outsideFolder(uri) }
        var depth = 0
        for part in path.split(whereSeparator: { $0 == "/" || $0 == "\\" }) {
            if part == ".." { depth -= 1 } else if part != "." { depth += 1 }
            if depth < 0 { throw AvatarFileError.outsideFolder(uri) }
        }
        let url = folder.appendingPathComponent(path.replacingOccurrences(of: "\\", with: "/")).standardizedFileURL
        let base = folder.standardizedFileURL.path
        guard url.path.hasPrefix(base.hasSuffix("/") ? base : base + "/") else { throw AvatarFileError.outsideFolder(uri) }
        return url
    }

    // MARK: - Bytes

    /// The bytes a buffer view covers.
    public func bytes(ofView index: Int) throws -> Data {
        guard let views = document.bufferViews, views.indices.contains(index) else { throw AvatarFileError.unreadable("buffer view \(index) does not exist") }
        let view = views[index]
        if view.extensions?["EXT_meshopt_compression"] != nil { throw AvatarFileError.unsupported("meshopt compression") }
        guard buffers.indices.contains(view.buffer), let buffer = buffers[view.buffer] else { throw AvatarFileError.missingBuffer(view.buffer) }
        let start = view.byteOffset ?? 0
        guard start >= 0, view.byteLength >= 0, start + view.byteLength <= buffer.count else { throw AvatarFileError.truncated("buffer view \(index)") }
        return buffer.subdata(in: buffer.startIndex + start..<buffer.startIndex + start + view.byteLength)
    }

    /// An image's encoded bytes (PNG, JPEG …) and what the file says they are.
    public func image(_ index: Int) throws -> (data: Data, mimeType: String?, name: String?) {
        guard let images = document.images, images.indices.contains(index) else { throw AvatarFileError.unreadable("image \(index) does not exist") }
        let image = images[index]
        if let view = image.bufferView { return (try bytes(ofView: view), image.mimeType, image.name) }
        guard let uri = image.uri else { throw AvatarFileError.unreadable("image \(index) has no data") }
        if let inline = Self.dataURI(uri) { return (inline, image.mimeType ?? Self.mimeType(ofDataURI: uri), image.name) }
        guard let folder else { throw AvatarFileError.unreadable("image \(index) is a separate file, and this file has no folder") }
        let url = try Self.resolve(uri, in: folder)
        do { return (try Data(contentsOf: url), image.mimeType, image.name ?? url.deletingPathExtension().lastPathComponent) }
        catch { throw AvatarFileError.unreadable("the picture \(url.lastPathComponent) is not beside the file") }
    }
}
