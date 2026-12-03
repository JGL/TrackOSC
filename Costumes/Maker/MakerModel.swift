//
//  MakerModel.swift
//  TrackOSC Costumes (macOS)
//
//  Making a character from a drawing: bring in a picture, find the mask
//  (the picture's own transparency, Vision's subject lifting, or lines on
//  paper), touch it up with a brush, place the sixteen joints, try it on
//  the stage and save it as a standard Animated Drawings folder.
//

import AppKit
import CostumeCore
import Foundation
import ImageIO
import Observation
import UniformTypeIdentifiers

@Observable @MainActor
final class MakerModel {
    static let windowID = "maker"

    enum MaskMethod: String, CaseIterable, Identifiable {
        case transparency, subject, paper
        var id: String { rawValue }
        var label: String {
            switch self {
            case .transparency: "Its own transparency"
            case .subject: "Lift the figure out"
            case .paper: "Lines on paper"
            }
        }
    }

    enum Tool: String, CaseIterable, Identifiable {
        case joints, add, erase
        var id: String { rawValue }
        var label: String {
            switch self {
            case .joints: "Move Joints"
            case .add: "Add to Mask"
            case .erase: "Erase Mask"
            }
        }
    }

    // The drawing.
    private(set) var image: CGImage?
    private(set) var mask: GrayBitmap?
    /// The mask as a picture, for the editor to clip with (refreshed whenever the mask changes).
    private(set) var maskImage: CGImage?
    var joints: [ADJoint: CGPoint] = [:]
    var name = "My Character"

    // Controls.
    var method = MaskMethod.paper
    private(set) var availableMethods: [MaskMethod] = [.subject, .paper]
    var sensitivity: Double = 24
    var tool = Tool.joints
    var brushSize: Double = 24

    private(set) var isBusy = false
    private(set) var status = "Open, paste or drop a picture of a figure: a drawing on paper works well."
    private(set) var error: String?
    private(set) var warnings: [String] = []
    private(set) var jointSource = ""
    /// The folder being edited, when the character came from "Made here".
    private(set) var editingURL: URL?
    private(set) var canUndo = false

    @ObservationIgnored private var rgba: [UInt8] = []
    @ObservationIgnored private var undoStack: [GrayBitmap] = []
    @ObservationIgnored private var work: Task<Void, Never>?
    @ObservationIgnored private var generation = 0

    var hasDrawing: Bool { image != nil && mask != nil }
    var maskCoverage: Double {
        guard let mask, !mask.pixels.isEmpty else { return 0 }
        return Double(mask.pixels.reduce(0) { $0 + ($1 >= 128 ? 1 : 0) }) / Double(mask.pixels.count)
    }

    // MARK: - Bringing a picture in

    func openPanel() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        panel.allowsMultipleSelection = false
        panel.message = "Choose a picture of a figure: a photograph or scan of a drawing, or any image."
        guard panel.runModal() == .OK, let url = panel.url else { return }
        importFile(url)
    }

    func importFile(_ url: URL) {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { error = "That file is not a picture this app can read."; return }
        importSource(source, name: url.deletingPathExtension().lastPathComponent)
    }

    func importData(_ data: Data, name: String = "My Character") {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { error = "That is not a picture this app can read."; return }
        importSource(source, name: name)
    }

    func paste() {
        let pasteboard = NSPasteboard.general
        if let url = (pasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingContentsConformToTypes: [UTType.image.identifier]]) as? [URL])?.first {
            importFile(url)
        } else if let data = pasteboard.data(forType: .png) ?? pasteboard.data(forType: .tiff) {
            importData(data)
        } else {
            error = "There is no picture on the clipboard."
        }
    }

    /// Upright (a phone's photograph carries its rotation as a tag) and no larger than a character's texture may be.
    private func importSource(_ source: CGImageSource, name: String) {
        let options: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
                                        kCGImageSourceThumbnailMaxPixelSize: CharacterFolder.maximumSide]
        guard let picture = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary), picture.width >= 16, picture.height >= 16 else {
            error = "That picture could not be read."
            return
        }
        editingURL = nil
        self.name = name.isEmpty ? "My Character" : name
        adopt(picture)
        findMask(automatic: true)
    }

    /// Open a character made earlier, to change its mask or joints.
    func open(_ folder: URL) {
        do {
            let source = try CharacterFolder.read(folder)
            adopt(source.texture)
            setMask(source.mask)
            var placed: [ADJoint: CGPoint] = [:]
            for joint in ADJoint.allCases { if let p = source.config.location(joint) { placed[joint] = p } }
            joints = placed
            name = folder.lastPathComponent
            editingURL = folder
            jointSource = "Joints as saved."
            status = "Editing \u{201C}\(name)\u{201D}."
            error = nil
            refreshWarnings()
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func adopt(_ picture: CGImage) {
        generation += 1
        work?.cancel()
        image = picture
        rgba = MaskTools.rgbaBytes(picture) ?? []
        mask = nil
        maskImage = nil
        joints = [:]
        undoStack.removeAll()
        canUndo = false
        warnings = []
        error = nil
        tool = .joints
        availableMethods = MaskTools.fromTransparency(rgba: rgba, width: picture.width, height: picture.height) != nil ? [.transparency, .subject, .paper] : [.subject, .paper]
    }

    func clear() {
        generation += 1
        work?.cancel()
        image = nil
        mask = nil
        maskImage = nil
        joints = [:]
        rgba = []
        undoStack.removeAll()
        canUndo = false
        editingURL = nil
        warnings = []
        error = nil
        isBusy = false
        status = "Open, paste or drop a picture of a figure: a drawing on paper works well."
    }

    // MARK: - The mask

    /// Work the mask out again. `automatic` tries the methods in order and keeps the first that gives one.
    func findMask(automatic: Bool = false) {
        guard let image, !rgba.isEmpty else { return }
        generation += 1
        let token = generation
        work?.cancel()
        isBusy = true
        status = "Finding the figure\u{2026}"
        let bytes = rgba, w = image.width, h = image.height, sensitivity = Int(sensitivity)
        let wanted: [MaskMethod] = automatic ? availableMethods : [method]
        work = Task { [weak self] in
            let found: (GrayBitmap, MaskMethod, [ADJoint: CGPoint]?)? = await Task.detached(priority: .userInitiated) {
                for candidate in wanted {
                    var mask: GrayBitmap?
                    switch candidate {
                    case .transparency: mask = MaskTools.fromTransparency(rgba: bytes, width: w, height: h)
                    case .subject: mask = MakerVision.subjectMask(image)
                    case .paper: mask = MaskTools.fromDrawingOnPaper(rgba: bytes, width: w, height: h, sensitivity: sensitivity)
                    }
                    guard var mask, mask.insideBounds != nil else { continue }
                    if candidate != .paper { mask = MaskTools.largestComponent(MaskTools.fillHoles(mask)) }
                    return (mask, candidate, MakerVision.bodyJoints(image))
                }
                return nil
            }.value
            guard let self, token == generation else { return }
            isBusy = false
            guard let (mask, used, seen) = found else {
                status = "No figure found that way. Try another method, or paint the mask with the brush."
                if self.mask == nil { setMask(GrayBitmap(width: w, height: h)) }
                return
            }
            method = used
            undoStack.removeAll()
            canUndo = false
            setMask(mask)
            if automatic || joints.isEmpty { placeJoints(seen: seen) }
            status = "Check the mask (the bright part is the character) and drag the joints into place."
            refreshWarnings()
        }
    }

    private func setMask(_ fresh: GrayBitmap) {
        mask = fresh
        maskImage = fresh.cgImage
    }

    /// Paint or rub out a round dab of the mask (in the drawing's pixels).
    func dab(at point: CGPoint, from previous: CGPoint?, adding: Bool) {
        guard var mask else { return }
        let radius = max(1, brushSize / 2)
        let start = previous ?? point
        let distance = hypot(point.x - start.x, point.y - start.y)
        let steps = max(1, Int(distance / max(1, radius / 2)))
        let value: UInt8 = adding ? 255 : 0
        for step in 0...steps {
            let t = CGFloat(step) / CGFloat(steps)
            let cx = start.x + (point.x - start.x) * t, cy = start.y + (point.y - start.y) * t
            let x0 = max(0, Int(cx - radius)), x1 = min(mask.width - 1, Int(cx + radius)), y0 = max(0, Int(cy - radius)), y1 = min(mask.height - 1, Int(cy + radius))
            guard x0 <= x1, y0 <= y1 else { continue }
            for y in y0...y1 {
                for x in x0...x1 where (CGFloat(x) + 0.5 - cx) * (CGFloat(x) + 0.5 - cx) + (CGFloat(y) + 0.5 - cy) * (CGFloat(y) + 0.5 - cy) <= radius * radius {
                    mask.pixels[y * mask.width + x] = value
                }
            }
        }
        setMask(mask)
    }

    /// Call before a brush stroke, so it can be undone.
    func beginStroke() {
        guard let mask else { return }
        undoStack.append(mask)
        if undoStack.count > 12 { undoStack.removeFirst() }
        canUndo = true
    }

    func endStroke() { refreshWarnings() }

    func undo() {
        guard let previous = undoStack.popLast() else { return }
        setMask(previous)
        canUndo = !undoStack.isEmpty
        refreshWarnings()
    }

    /// Fill the holes and drop the loose bits (after brushing).
    func tidyMask() {
        guard let mask else { return }
        beginStroke()
        setMask(MaskTools.largestComponent(MaskTools.fillHoles(mask)))
        refreshWarnings()
    }

    // MARK: - The joints

    /// Guess every joint again: from Vision if it sees a body in the drawing, else from the mask's shape.
    func guessJoints() {
        guard let image, mask != nil else { return }
        generation += 1
        let token = generation
        isBusy = true
        work = Task { [weak self] in
            let seen = await Task.detached(priority: .userInitiated) { MakerVision.bodyJoints(image) }.value
            guard let self, token == generation else { return }
            isBusy = false
            placeJoints(seen: seen)
            refreshWarnings()
        }
    }

    private func placeJoints(seen: [ADJoint: CGPoint]?) {
        guard let mask else { return }
        if let seen, seen.count == ADJoint.allCases.count {
            joints = seen
            jointSource = "Joints found by Vision's body pose."
        } else {
            joints = JointGuess.template(mask: mask)
            jointSource = "Joints guessed from the mask's shape."
        }
    }

    func swapSides() {
        joints = JointGuess.swappingSides(joints)
        refreshWarnings()
    }

    func refreshWarnings() {
        guard let mask else { warnings = []; return }
        warnings = JointGuess.warnings(joints: joints, mask: mask)
    }

    // MARK: - Trying on and saving

    private var source: CharacterSource? {
        guard let image, let mask, joints.count == ADJoint.allCases.count else { return nil }
        return CharacterSource(config: ADCharacterConfig(width: image.width, height: image.height, joints: joints), texture: image, mask: mask)
    }

    /// Build the character as it stands and hand it over to be worn on the stage, unsaved.
    func tryOn(_ wear: @escaping @MainActor (Puppet) -> Void) {
        guard let source else { error = "Place every joint first."; return }
        let name = name
        isBusy = true
        error = nil
        Task { [weak self] in
            let result = await Task.detached(priority: .userInitiated) { Result { try DrawnCharacter.build(name: name, source: source) } }.value
            guard let self else { return }
            isBusy = false
            switch result {
            case .success(let character):
                wear(.drawn(character))
                status = "On the stage now. Everyone wears it until you save it or close this window."
            case .failure(let failure):
                error = failure.localizedDescription
            }
        }
    }

    /// Write the standard folder (texture.png, mask.png, char_cfg.yaml) and say where it went.
    func save(to destination: URL) -> URL? {
        guard let source else { error = "Place every joint first."; return nil }
        guard source.mask.insideBounds != nil else { error = "The mask is empty: paint the character in, or try another method."; return nil }
        do {
            try CharacterFolder.write(texture: source.texture, mask: source.mask, config: source.config, to: destination)
            editingURL = destination
            name = destination.lastPathComponent
            error = nil
            status = "Saved \u{201C}\(destination.lastPathComponent)\u{201D}."
            return destination
        } catch {
            self.error = "Could not save: \(error.localizedDescription)"
            return nil
        }
    }
}
