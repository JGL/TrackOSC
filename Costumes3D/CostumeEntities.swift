//
//  CostumeEntities.swift
//  TrackOSC 3D Costumes (macOS)
//
//  Wearers as RealityKit entities: a rigged USD model on any humanoid
//  skeleton, whose joints the solver drives, a folder of parts hung on
//  bones, and the built-in primitive costumes (mannequin capsules,
//  blocks) that use the same parts maths without any files. Models in
//  glTF, VRM and Collada are in Avatar/AvatarCostumeEntity.swift.
//

import AppKit
import Costume3DCore
import Foundation
import RealityKit
import simd

@MainActor
protocol CostumeEntity: AnyObject {
    var root: Entity { get }
    var warnings: [String] { get }
    var summary: String { get }
    /// Apply a body (or hold the last one when nil). `deltaTime` in seconds.
    func update(live: Live3D?, deltaTime: Float)
    func setOpacity(_ opacity: Float)
    /// For rigged models: which joint was taken for which bone.
    var rigReport: RigReport? { get }
    /// For model files that say something about themselves (VRM): who made it, on what terms, what is in it.
    var about: AvatarAbout? { get }
}

/// A model with a skeleton of its own, whose bones can be chosen by hand.
@MainActor
protocol RiggedCostume: CostumeEntity {
    var smoothing: Float { get set }
    /// Work the bones out again with these choices, and keep them if asked.
    func apply(override: RigOverride, save: Bool)
}

extension CostumeEntity {
    var rigReport: RigReport? { nil }
    var about: AvatarAbout? { nil }
    func setOpacity(_ opacity: Float) {
        root.components.set(OpacityComponent(opacity: opacity))
    }
}

// MARK: - Rigged

/// What the Rig tab shows for a rigged model: which joint was taken for which bone, and why.
struct RigReport {
    var map: HumanoidMap
    /// Every joint's path, parents first (what a bone can be pointed at).
    var jointPaths: [String]
    var override: RigOverride
    /// Where the person's choices are kept.
    var overrideURL: URL?

    func jointName(_ bone: HumanBone) -> String? {
        map.bones[bone].map { AppleRig.name(fromPath: jointPaths[$0]) }
    }
}

@MainActor
final class RiggedCostumeEntity: RiggedCostume {
    let root = Entity()
    private(set) var warnings: [String] = []
    private(set) var summary = "loading\u{2026}"
    private(set) var rigReport: RigReport?
    /// Every skinned mesh in the file, each with where its joints are in the main skeleton.
    private var models: [(model: ModelEntity, mainIndex: [Int?])] = []
    private var rest: RestPose?
    private var rig: HumanoidRig?
    private var solver = FKSolver()
    private var modelURL: URL?
    private var hasSkeleton = false
    var smoothing: Float = 0.06 { didSet { solver.smoothing = smoothing } }

    init() {}

    /// Load a model file, find its skinned meshes and work out which joint is which bone.
    func load(url: URL) async {
        modelURL = url
        do {
            let loaded = try await Entity(contentsOf: url)
            root.addChild(loaded)
            var skinned: [ModelEntity] = []
            Self.collectSkinned(in: loaded, into: &skinned)
            guard let main = skinned.max(by: { $0.jointNames.count < $1.jointNames.count }) else {
                // No skeleton: show it whole at the hips, scaled to the person's height.
                warnings = ["This model has no skeleton, so it is shown whole at the hips. A rigged model (any humanoid skeleton) follows the body."]
                summary = "no skeleton"
                return
            }
            hasSkeleton = true
            let paths = main.jointNames
            let transforms = main.jointTransforms
            let index = Dictionary(paths.enumerated().map { ($1, $0) }, uniquingKeysWith: { first, _ in first })
            var parents: [Int] = []
            for path in paths {
                let parentPath = path.split(separator: "/").dropLast().joined(separator: "/")
                parents.append(index[parentPath] ?? -1)
            }
            var rest = RestPose(paths: paths, parents: parents, localRotations: transforms.map(\.rotation), localTranslations: transforms.map(\.translation))
            // Where the skeleton sits inside the costume: a file in centimetres or with Z up arrives turned and scaled.
            let placement = Transform(matrix: main.transformMatrix(relativeTo: root))
            rest.rootRotation = placement.rotation
            rest.rootScale = max(1e-6, (abs(placement.scale.x) + abs(placement.scale.y) + abs(placement.scale.z)) / 3)
            rest.rootTranslation = placement.translation
            self.rest = rest
            models = skinned.map { model in (model, model.jointNames.map { index[$0] }) }
            let overrideURL = Self.overrideURL(forModel: url)
            let override = Self.readOverride(forModel: url)
            rebuild(override: override, overrideURL: overrideURL)
            if skinned.count > 1 {
                let strangers = skinned.filter { model in model !== main && model.jointNames.contains { index[$0] == nil } }.count
                if strangers > 0 { warnings.append("\(strangers) of the model's meshes use joints that are not in its main skeleton; those joints keep their rest pose.") }
            }
        } catch {
            warnings = ["Could not load: \(error.localizedDescription)"]
            summary = "failed to load"
        }
    }

    private static func collectSkinned(in entity: Entity, into list: inout [ModelEntity]) {
        if let model = entity as? ModelEntity, !model.jointNames.isEmpty { list.append(model) }
        for child in entity.children { collectSkinned(in: child, into: &list) }
    }

    // MARK: The person's choices

    /// Beside the model where that folder can be written, else in the app's own Application Support.
    static func overrideURL(forModel url: URL) -> URL {
        let beside = url.deletingLastPathComponent().appendingPathComponent(RigOverride.fileName(forModel: url.lastPathComponent))
        if FileManager.default.fileExists(atPath: beside.path) || FileManager.default.isWritableFile(atPath: url.deletingLastPathComponent().path), !url.path.hasPrefix(Bundle.main.bundlePath) {
            return beside
        }
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first ?? FileManager.default.temporaryDirectory
        let folder = base.appendingPathComponent("TrackOSC 3D Costumes", isDirectory: true).appendingPathComponent("Rig Choices", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder.appendingPathComponent(RigOverride.fileName(forModel: url.lastPathComponent))
    }

    static func readOverride(forModel url: URL) -> RigOverride {
        guard let data = try? Data(contentsOf: overrideURL(forModel: url)), let override = try? JSONDecoder().decode(RigOverride.self, from: data) else { return RigOverride() }
        return override
    }

    /// Work the bones out again with these choices, and keep them.
    func apply(override: RigOverride, save: Bool) {
        guard let modelURL else { return }
        let url = Self.overrideURL(forModel: modelURL)
        if save {
            if override.isEmpty { try? FileManager.default.removeItem(at: url) } else if let data = try? override.encoded() { try? data.write(to: url, options: .atomic) }
        }
        rebuild(override: override, overrideURL: url)
    }

    private func rebuild(override: RigOverride, overrideURL: URL?) {
        guard let rest else { return }
        let map = HumanoidMap.resolve(names: rest.paths, parents: rest.parents, positions: rest.worldTransforms().positions, override: override.isEmpty ? nil : override)
        rig = HumanoidRig(rest: rest, map: map)
        solver.reset()
        // Back to the rest pose, so joints that are no longer driven do not keep an old turn.
        for (model, mainIndex) in models {
            var transforms = model.jointTransforms
            for (k, main) in mainIndex.enumerated() where k < transforms.count { if let main { transforms[k].rotation = rest.localRotations[main] } }
            model.jointTransforms = transforms
        }
        rigReport = RigReport(map: map, jointPaths: rest.paths, override: override, overrideURL: overrideURL)
        var warnings = map.warnings
        if rig == nil { warnings.insert("No hips were found, so the model cannot be placed on a body. Choose them in the table below.", at: 0) }
        self.warnings = warnings
        let driven = map.bones.keys.filter { !$0.isFinger }.count
        summary = "\(rest.count) joints, \(driven) bones found" + (map.scheme == "plain names" ? "" : " (\(map.scheme) names)") + (models.count > 1 ? ", \(models.count) skinned meshes" : "")
    }

    func update(live: Live3D?, deltaTime: Float) {
        guard hasSkeleton, let rig else {
            // Whole model: at the root joint, scaled by height.
            if !hasSkeleton, let live {
                let scale = live.bodyHeight > 0.5 ? live.bodyHeight / 1.7 : 1
                root.scale = SIMD3<Float>(repeating: scale)
                root.position = live.joints[Body3D.root] - SIMD3<Float>(0, 0.92 * scale, 0)
            }
            return
        }
        guard let result = solver.solve(rig: rig, live: live, deltaTime: deltaTime) else { return }
        for (model, mainIndex) in models {
            var transforms = model.jointTransforms
            guard transforms.count == mainIndex.count else { continue }
            for (k, main) in mainIndex.enumerated() { if let main { transforms[k].rotation = result.localRotations[main] } }
            model.jointTransforms = transforms
        }
        root.scale = SIMD3<Float>(repeating: result.scale)
        root.position = result.hipsPosition - rig.restHipsPosition * result.scale
    }
}

// MARK: - Parts (files)

@MainActor
final class PartsCostumeEntity: CostumeEntity {
    let root = Entity()
    private(set) var warnings: [String] = []
    private(set) var summary = "loading\u{2026}"
    private struct Part {
        let bone: PartBone
        let holder: Entity
        let axis: (start: SIMD3<Float>, end: SIMD3<Float>)
    }
    private var parts: [Part] = []
    private var previous: Live3D?

    init() {}

    func load(folder: URL) async {
        let urls = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        var loaded: [Part] = []
        var unmatched: [String] = []
        for url in urls where Costume3DLibrary.modelExtensions.contains(url.pathExtension.lowercased()) {
            let name = url.deletingPathExtension().lastPathComponent
            guard let bone = PartBone.match(fileName: name) else { unmatched.append(name); continue }
            do {
                let entity = try await Entity(contentsOf: url)
                let bounds = entity.visualBounds(relativeTo: entity)
                let holder = Entity()
                holder.addChild(entity)
                root.addChild(holder)
                loaded.append(Part(bone: bone, holder: holder, axis: PartsMath.axis(ofBounds: bounds.min, bounds.max)))
            } catch {
                warnings.append("\(url.lastPathComponent): \(error.localizedDescription)")
            }
        }
        parts = loaded
        if !unmatched.isEmpty { warnings.append("Not a bone name, skipped: " + unmatched.joined(separator: ", ")) }
        let missing = PartBone.allCases.filter { bone in !loaded.contains { $0.bone == bone } }
        if loaded.isEmpty { warnings.append("No part files matched a bone name (torso, head, forearm-left…).") }
        summary = "\(loaded.count) part\(loaded.count == 1 ? "" : "s")" + (missing.isEmpty ? "" : ", \(missing.count) bones bare")
    }

    func update(live: Live3D?, deltaTime: Float) {
        guard let live = live ?? previous else { return }
        previous = live
        for part in parts {
            guard let segment = part.bone.segment(in: live) else { continue }
            let placement = PartsMath.place(artAxis: part.axis, on: segment)
            part.holder.position = placement.position
            part.holder.orientation = placement.rotation
            part.holder.scale = SIMD3<Float>(repeating: placement.scale)
        }
    }
}

// MARK: - Primitives (mannequin, blocks)

@MainActor
final class PrimitiveCostumeEntity: CostumeEntity {
    enum Style { case mannequin, blocks }
    let root = Entity()
    let warnings: [String] = []
    let summary: String
    private let style: Style
    private var bones: [(a: Int, b: Int, entity: ModelEntity, radius: Float)] = []
    private var joints: [ModelEntity] = []
    private var head: ModelEntity
    private var previous: Live3D?

    init(style: Style) {
        self.style = style
        summary = style == .mannequin ? "capsules on every bone" : "a box on every bone"
        let colour = style == .mannequin ? NSColor(calibratedRed: 0.85, green: 0.82, blue: 0.75, alpha: 1) : NSColor(calibratedRed: 0.35, green: 0.6, blue: 0.9, alpha: 1)
        let material = SimpleMaterial(color: colour, roughness: 0.6, isMetallic: false)
        let radii: [Float] = [0.09, 0.09, 0.05, 0.06, 0.055, 0.04, 0.035, 0.055, 0.04, 0.035, 0.075, 0.055, 0.045, 0.075, 0.055, 0.045]
        for (i, (a, b)) in Body3D.edges.enumerated() {
            let r = radii[i]
            let mesh: MeshResource = style == .mannequin ? .generateCylinder(height: 1, radius: r) : .generateBox(size: SIMD3<Float>(r * 1.8, 1, r * 1.8))
            let entity = ModelEntity(mesh: mesh, materials: [material])
            root.addChild(entity)
            bones.append((a, b, entity, r))
        }
        if style == .mannequin {
            for _ in 0..<17 {
                let joint = ModelEntity(mesh: .generateSphere(radius: 0.05), materials: [material])
                root.addChild(joint)
                joints.append(joint)
            }
        }
        head = ModelEntity(mesh: style == .mannequin ? .generateSphere(radius: 0.11) : .generateBox(size: SIMD3<Float>(0.2, 0.24, 0.2)), materials: [material])
        root.addChild(head)
    }

    func update(live: Live3D?, deltaTime: Float) {
        guard let live = live ?? previous, live.joints.count >= 17 else { return }
        previous = live
        for bone in bones {
            let a = live.joints[bone.a], b = live.joints[bone.b]
            let delta = b - a
            let length = simd_length(delta)
            guard length > 1e-4 else { bone.entity.isEnabled = false; continue }
            bone.entity.isEnabled = true
            bone.entity.position = (a + b) / 2
            bone.entity.scale = SIMD3<Float>(1, length, 1)
            let up = SIMD3<Float>(0, 1, 0)
            let direction = delta / length
            bone.entity.orientation = simd_dot(up, direction) < -0.9999 ? simd_quatf(angle: .pi, axis: SIMD3<Float>(1, 0, 0)) : simd_quatf(from: up, to: direction)
        }
        for (i, joint) in joints.enumerated() {
            joint.position = live.joints[i]
            joint.scale = SIMD3<Float>(repeating: i == Body3D.root || i == Body3D.centerShoulder ? 1.6 : (i >= 11 ? 1.2 : 0.9))
        }
        let centre = (live.joints[Body3D.centerHead] + live.joints[Body3D.topHead]) / 2
        head.position = centre
        let neck = live.joints[Body3D.topHead] - live.joints[Body3D.centerHead]
        if simd_length(neck) > 1e-4 {
            head.orientation = simd_quatf(from: SIMD3<Float>(0, 1, 0), to: simd_normalize(neck))
        }
    }
}
