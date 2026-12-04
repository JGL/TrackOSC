//
//  Costume3DLibrary.swift
//  TrackOSC 3D Costumes (macOS)
//
//  What can be worn: the built-in mannequin and blocks, the bundled Blocky
//  (USD) and Springy (VRM) models, and the user's folder, remembered as a
//  bookmark and watched for changes. In that folder a USD file is a
//  rigged costume; a .vrm, .glb, .gltf or .dae file is an avatar; a
//  sub-folder of USD parts is a parts set; and a sub-folder holding an
//  avatar file (a Mixamo download unzipped, say, with its textures) is
//  that avatar.
//

import AppKit
import Foundation
import Observation

enum Costume3DKind: Hashable {
    case mannequin
    case blocks
    case rigged(URL)
    /// A glTF, GLB, VRM or Collada file.
    case avatar(URL)
    case parts(URL)
}

struct Costume3DEntry: Identifiable, Hashable {
    let id: String
    let name: String
    let kind: Costume3DKind
    let isBundled: Bool
}

@Observable @MainActor
final class Costume3DLibrary {
    private(set) var entries: [Costume3DEntry] = []
    private(set) var folderURL: URL?
    private(set) var folderError: String?
    private(set) var changeCount = 0

    static let modelExtensions: Set<String> = ["usdz", "usd", "usda", "usdc", "reality"]
    static let avatarExtensions = PreparedAvatar.avatarExtensions
    private var lastSignature: [String] = []
    private static let bookmarkKey = "modelsFolderBookmark"
    private var watcher: DispatchSourceFileSystemObject?
    private var rescanTask: Task<Void, Never>?

    init() {
        restoreFolder()
        rescan()
    }

    var bundled: [Costume3DEntry] { entries.filter(\.isBundled) }
    var user: [Costume3DEntry] { entries.filter { !$0.isBundled } }

    func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.prompt = "Use Folder"
        panel.message = "Choose a folder of models (.vrm, .glb, .gltf, .dae, .usdz) and parts sub-folders."
        guard panel.runModal() == .OK, let chosen = panel.url else { return }
        guard let data = try? chosen.bookmarkData(options: .withSecurityScope) else { folderError = "Could not remember that folder."; return }
        UserDefaults.standard.set(data, forKey: Self.bookmarkKey)
        stopWatching()
        folderURL?.stopAccessingSecurityScopedResource()
        _ = chosen.startAccessingSecurityScopedResource()
        folderURL = chosen
        folderError = nil
        rescan()
        watch()
    }

    func forgetFolder() {
        stopWatching()
        folderURL?.stopAccessingSecurityScopedResource()
        folderURL = nil
        UserDefaults.standard.removeObject(forKey: Self.bookmarkKey)
        rescan()
    }

    func revealFolder() {
        if let folderURL { NSWorkspace.shared.activateFileViewerSelecting([folderURL]) }
    }

    private func restoreFolder() {
        guard let data = UserDefaults.standard.data(forKey: Self.bookmarkKey) else { return }
        var stale = false
        guard let resolved = try? URL(resolvingBookmarkData: data, options: .withSecurityScope, bookmarkDataIsStale: &stale),
              resolved.startAccessingSecurityScopedResource() else {
            folderError = "The models folder could not be opened again; choose it once more."
            return
        }
        if stale, let fresh = try? resolved.bookmarkData(options: .withSecurityScope) { UserDefaults.standard.set(fresh, forKey: Self.bookmarkKey) }
        folderURL = resolved
        watch()
    }

    private static func sorted(_ folder: URL) -> [URL] {
        ((try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles])) ?? [])
            .sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
    }

    /// The models directly inside a folder, and its sub-folders taken as parts sets or as avatars with their textures.
    private static func scan(_ folder: URL, subfolders: Bool) -> [Costume3DEntry] {
        var found: [Costume3DEntry] = []
        for url in sorted(folder) {
            let kind = url.pathExtension.lowercased()
            let isDirectory = (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
            if isDirectory {
                guard subfolders, kind != "fbm" else { continue }
                let inside = sorted(url)
                let avatars = inside.filter { avatarExtensions.contains($0.pathExtension.lowercased()) }
                if !avatars.isEmpty {
                    // A model with its pictures in a folder of its own: one entry per model, named for the folder if there is only one.
                    for avatar in avatars {
                        let name = avatars.count == 1 ? url.lastPathComponent : url.lastPathComponent + " / " + avatar.deletingPathExtension().lastPathComponent
                        found.append(Costume3DEntry(id: avatar.path, name: name, kind: .avatar(avatar), isBundled: false))
                    }
                } else if inside.contains(where: { modelExtensions.contains($0.pathExtension.lowercased()) }) {
                    found.append(Costume3DEntry(id: url.path, name: url.lastPathComponent + " (parts)", kind: .parts(url), isBundled: false))
                }
            } else if modelExtensions.contains(kind) {
                found.append(Costume3DEntry(id: url.path, name: url.deletingPathExtension().lastPathComponent, kind: .rigged(url), isBundled: false))
            } else if avatarExtensions.contains(kind) {
                found.append(Costume3DEntry(id: url.path, name: url.deletingPathExtension().lastPathComponent, kind: .avatar(url), isBundled: false))
            }
        }
        return found
    }

    func rescan() {
        var found: [Costume3DEntry] = [
            Costume3DEntry(id: "mannequin", name: "Mannequin", kind: .mannequin, isBundled: true),
            Costume3DEntry(id: "blocks", name: "Blocks", kind: .blocks, isBundled: true),
        ]
        if let blocky = Bundle.main.url(forResource: "Blocky", withExtension: "usda") {
            found.append(Costume3DEntry(id: blocky.path, name: "Blocky (rigged)", kind: .rigged(blocky), isBundled: true))
        }
        if let springy = Bundle.main.url(forResource: "Springy", withExtension: "vrm") {
            found.append(Costume3DEntry(id: springy.path, name: "Springy (VRM)", kind: .avatar(springy), isBundled: true))
        }
        if let folderURL { found += Self.scan(folderURL, subfolders: true) }
        // For checking from the command line: --models <folder> lists that folder's models too (it must be
        // somewhere the sandbox lets the app read, such as inside its own bundle).
        let arguments = CommandLine.arguments
        if let index = arguments.firstIndex(of: "--models"), index + 1 < arguments.count {
            found += Self.scan(URL(fileURLWithPath: arguments[index + 1]), subfolders: true)
        }
        entries = found
        lastSignature = signature
    }

    /// Every entry's file with its size and date (for a parts set, each part's), so only a real change reloads anything.
    private var signature: [String] {
        entries.filter { !$0.isBundled }.flatMap { entry -> [String] in
            let files: [URL]
            switch entry.kind {
            case .rigged(let url), .avatar(let url): files = [url]
            case .parts(let folder): files = Self.sorted(folder).filter { Self.modelExtensions.contains($0.pathExtension.lowercased()) }
            case .mannequin, .blocks: files = []
            }
            return files.map { url in
                let attributes = try? FileManager.default.attributesOfItem(atPath: url.path)
                let modified = (attributes?[.modificationDate] as? Date)?.timeIntervalSinceReferenceDate ?? 0
                return "\(entry.id)|\(url.lastPathComponent)|\(attributes?[.size] as? Int ?? -1)|\(modified)"
            }
        }
    }

    private func watch() {
        guard let folderURL else { return }
        let descriptor = open(folderURL.path, O_EVTONLY)
        guard descriptor >= 0 else { return }
        // Not .attrib: reading a file touches its attributes.
        let source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: descriptor, eventMask: [.write, .rename, .delete, .extend], queue: .main)
        source.setEventHandler { [weak self] in
            guard let self else { return }
            rescanTask?.cancel()
            rescanTask = Task { @MainActor [weak self] in
                try? await Task.sleep(for: .milliseconds(400))
                guard let self, !Task.isCancelled else { return }
                let before = lastSignature
                rescan()
                // The app's own notes beside a model (its bone choices) change the folder but not the models.
                if signature != before { changeCount += 1 }
            }
        }
        source.setCancelHandler { close(descriptor) }
        source.resume()
        watcher = source
    }

    private func stopWatching() {
        watcher?.cancel()
        watcher = nil
    }
}
