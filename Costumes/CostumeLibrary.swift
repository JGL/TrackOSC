//
//  CostumeLibrary.swift
//  TrackOSC Costumes (macOS)
//
//  The costumes on offer, from three places: the bundled ones, the
//  characters made here from drawings (kept in the app's own Application
//  Support folder) and a folder the user picks (remembered as a
//  security-scoped bookmark). A costume is an .svg file; a character is a
//  folder in Meta's Animated Drawings layout. Everything is watched, so a
//  costume reloads when it is saved from a drawing app kept open beside
//  the stage.
//

import AppKit
import CostumeCore
import Foundation
import Observation

struct CostumeEntry: Identifiable, Hashable {
    enum Kind { case svg, character }
    enum Origin { case bundled, made, folder }

    let id: String        // path
    let name: String
    let url: URL
    let kind: Kind
    let origin: Origin

    var isBundled: Bool { origin == .bundled }
    var symbol: String { kind == .character ? "figure.arms.open" : "tshirt" }
}

@Observable @MainActor
final class CostumeLibrary {
    private(set) var entries: [CostumeEntry] = []
    private(set) var folderURL: URL?
    private(set) var folderError: String?
    /// Bumped whenever a watched file changes, so the store reloads the current costume.
    private(set) var changeCount = 0

    private static let bookmarkKey = "costumesFolderBookmark"
    private var watchers: [DispatchSourceFileSystemObject] = []
    private var rescanTask: Task<Void, Never>?

    /// Where characters made in the app are kept (inside the app's container).
    static let madeFolder: URL = {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first ?? FileManager.default.temporaryDirectory
        return base.appendingPathComponent("TrackOSC Costumes", isDirectory: true).appendingPathComponent("Characters", isDirectory: true)
    }()

    init() {
        try? FileManager.default.createDirectory(at: Self.madeFolder, withIntermediateDirectories: true)
        restoreFolder()
        rescan()
    }

    var bundled: [CostumeEntry] { entries.filter { $0.origin == .bundled } }
    var made: [CostumeEntry] { entries.filter { $0.origin == .made } }
    var user: [CostumeEntry] { entries.filter { $0.origin == .folder } }

    // MARK: - Folder

    func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.prompt = "Use Folder"
        panel.message = "Choose a folder of SVG costumes and Animated Drawings character folders. The app reloads a costume when you save it."
        guard panel.runModal() == .OK, let chosen = panel.url else { return }
        guard let data = try? chosen.bookmarkData(options: .withSecurityScope) else { folderError = "Could not remember that folder."; return }
        UserDefaults.standard.set(data, forKey: Self.bookmarkKey)
        folderURL?.stopAccessingSecurityScopedResource()
        _ = chosen.startAccessingSecurityScopedResource()
        folderURL = chosen
        folderError = nil
        rescan()
    }

    func forgetFolder() {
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
            folderError = "The costumes folder could not be opened again; choose it once more."
            return
        }
        if stale, let fresh = try? resolved.bookmarkData(options: .withSecurityScope) {
            UserDefaults.standard.set(fresh, forKey: Self.bookmarkKey)
        }
        folderURL = resolved
    }

    // MARK: - Scanning

    /// The .svg files and the character folders directly inside a directory, by name.
    private static func scan(_ directory: URL, origin: CostumeEntry.Origin) -> [CostumeEntry] {
        let urls = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles])) ?? []
        var found: [CostumeEntry] = []
        for url in urls.sorted(by: { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }) {
            if url.pathExtension.lowercased() == "svg" {
                found.append(CostumeEntry(id: url.path, name: url.deletingPathExtension().lastPathComponent, url: url, kind: .svg, origin: origin))
            } else if CharacterFolder.isCharacter(url) {
                found.append(CostumeEntry(id: url.path, name: url.lastPathComponent, url: url, kind: .character, origin: origin))
            }
        }
        return found
    }

    func rescan() {
        var found: [CostumeEntry] = []
        if let bundledFolder = Bundle.main.url(forResource: "Costumes", withExtension: nil) ?? Bundle.main.resourceURL {
            found += Self.scan(bundledFolder, origin: .bundled).filter { $0.kind == .svg }
        }
        if let characters = Bundle.main.url(forResource: "Characters", withExtension: nil) {
            found += Self.scan(characters, origin: .bundled).filter { $0.kind == .character }
        }
        found += Self.scan(Self.madeFolder, origin: .made).filter { $0.kind == .character }
        if let folderURL {
            if CharacterFolder.isCharacter(folderURL) {
                // The chosen folder is itself one character.
                found.append(CostumeEntry(id: folderURL.path, name: folderURL.lastPathComponent, url: folderURL, kind: .character, origin: .folder))
            } else {
                found += Self.scan(folderURL, origin: .folder)
            }
        }
        entries = found
        watch()
    }

    /// Read a costume or build a character away from the main actor (a character takes a moment).
    nonisolated static func loadPuppet(name: String, url: URL) async -> Result<Puppet, any Error> {
        await Task.detached(priority: .userInitiated) {
            Result { try PuppetLoader.load(name: name, contentsOf: url) }
        }.value
    }

    // MARK: - Characters made here

    /// A folder for a character of this name inside `root`, numbered if the name is taken (unless it is the one being replaced).
    func characterURL(named name: String, in root: URL, replacing: URL? = nil) -> URL {
        let safe = name.replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: "-").trimmingCharacters(in: .whitespacesAndNewlines)
        let base = safe.isEmpty || safe.hasPrefix(".") ? "Character" : safe
        var candidate = root.appendingPathComponent(base, isDirectory: true)
        var n = 2
        while FileManager.default.fileExists(atPath: candidate.path), candidate.standardizedFileURL.path != replacing?.standardizedFileURL.path {
            candidate = root.appendingPathComponent("\(base) \(n)", isDirectory: true)
            n += 1
        }
        return candidate
    }

    /// The entry for a folder just written, once the library has been scanned again.
    func entry(at url: URL) -> CostumeEntry? {
        let path = url.standardizedFileURL.resolvingSymlinksInPath().path
        return entries.first { $0.url.standardizedFileURL.resolvingSymlinksInPath().path == path }
    }

    func reveal(_ entry: CostumeEntry) {
        NSWorkspace.shared.activateFileViewerSelecting([entry.url])
    }

    func moveToTrash(_ entry: CostumeEntry) {
        guard entry.origin == .made else { return }
        try? FileManager.default.trashItem(at: entry.url, resultingItemURL: nil)
        rescan()
        changeCount += 1
    }

    /// Copy a character's folder somewhere the user chooses (to share it, or to use it with Meta's tools).
    func exportCopy(_ entry: CostumeEntry) {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.prompt = "Export Here"
        panel.message = "Choose where to put a copy of the \u{201C}\(entry.name)\u{201D} folder."
        guard panel.runModal() == .OK, let parent = panel.url else { return }
        var destination = parent.appendingPathComponent(entry.url.lastPathComponent, isDirectory: true)
        var n = 2
        while FileManager.default.fileExists(atPath: destination.path) {
            destination = parent.appendingPathComponent("\(entry.url.lastPathComponent) \(n)", isDirectory: true)
            n += 1
        }
        do {
            try FileManager.default.copyItem(at: entry.url, to: destination)
            NSWorkspace.shared.activateFileViewerSelecting([destination])
        } catch {
            folderError = "Could not export: \(error.localizedDescription)"
        }
    }

    // MARK: - Watching

    /// Watch the two folders that can change, and every character folder in them with its three files
    /// (a painting app saving `mask.png` in place changes the file, not the folder).
    private func watch() {
        for watcher in watchers { watcher.cancel() }
        watchers.removeAll()
        var paths: [String] = [Self.madeFolder.path]
        if let folderURL { paths.append(folderURL.path) }
        for entry in entries.prefix(80) where entry.kind == .character && entry.origin != .bundled {
            paths.append(entry.url.path)
            for name in [CharacterFolder.textureName, CharacterFolder.maskName, CharacterFolder.configName] {
                paths.append(entry.url.appendingPathComponent(name).path)
            }
        }
        for path in Set(paths) {
            let descriptor = open(path, O_EVTONLY)
            guard descriptor >= 0 else { continue }
            // Not .attrib: reading a picture touches its attributes, which would have every load ask for another.
            let source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: descriptor, eventMask: [.write, .rename, .delete, .extend], queue: .main)
            source.setEventHandler { [weak self] in
                MainActor.assumeIsolated { self?.changed() }
            }
            source.setCancelHandler { close(descriptor) }
            source.resume()
            watchers.append(source)
        }
    }

    private func changed() {
        // Coalesce the burst of events a save produces.
        rescanTask?.cancel()
        rescanTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(250))
            guard let self, !Task.isCancelled else { return }
            let before = signature
            rescan()
            // Only a real change (a file added, removed or saved) is worth reloading for.
            if signature != before { changeCount += 1 }
        }
    }

    /// Every entry's files with their sizes and modification dates.
    private var signature: [String] {
        entries.filter { $0.origin != .bundled }.flatMap { entry -> [String] in
            let files = entry.kind == .svg ? [entry.url] : [CharacterFolder.textureName, CharacterFolder.maskName, CharacterFolder.configName].map { entry.url.appendingPathComponent($0) }
            return files.map { url in
                let attributes = try? FileManager.default.attributesOfItem(atPath: url.path)
                let modified = (attributes?[.modificationDate] as? Date)?.timeIntervalSinceReferenceDate ?? 0
                return "\(url.path)|\(attributes?[.size] as? Int ?? -1)|\(modified)"
            }
        }
    }
}
