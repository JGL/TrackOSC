//
//  AvatarCostumeEntity.swift
//  TrackOSC 3D Costumes (macOS)
//
//  A glTF, GLB, VRM or Collada model worn by one tracked body. The file
//  is prepared once and shared; each wearer has its own entity, its own
//  joint transforms and its own solver. Bones come from the file's own
//  list when it has one (VRM), else from the joints' names and the
//  skeleton's shape, and a person's choices beat both.
//

import AvatarCore
import Costume3DCore
import Foundation
import RealityKit
import simd

/// Prepared models, kept while their files stay as they are, so a second wearer or a change of costume and back costs nothing.
@MainActor
final class AvatarCache {
    private var entries: [String: (signature: String, task: Task<PreparedAvatar, any Error>)] = [:]

    private static func signature(_ url: URL) -> String {
        let attributes = try? FileManager.default.attributesOfItem(atPath: url.path)
        let modified = (attributes?[.modificationDate] as? Date)?.timeIntervalSinceReferenceDate ?? 0
        return "\(attributes?[.size] as? Int ?? -1)|\(modified)"
    }

    func prepared(_ url: URL) async throws -> PreparedAvatar {
        let signature = Self.signature(url)
        if let entry = entries[url.path], entry.signature == signature { return try await entry.task.value }
        let task = Task { try await PreparedAvatar.prepare(url: url) }
        entries[url.path] = (signature, task)
        do {
            return try await task.value
        } catch {
            entries[url.path] = nil   // try again next time
            throw error
        }
    }

    func forgetAll() { entries.removeAll() }
}

@MainActor
final class AvatarCostumeEntity: RiggedCostume {
    let root = Entity()
    private(set) var warnings: [String] = []
    private(set) var summary = "loading\u{2026}"
    private(set) var rigReport: RigReport?
    private(set) var about: AvatarAbout?
    var smoothing: Float = 0.06 { didSet { solver.smoothing = smoothing } }
    /// Light toon materials like any other, in place of drawing them flat.
    var shadesToon = false { didSet { if shadesToon != oldValue { applyMaterials() } } }
    /// The stage is mirrored, which turns every triangle inside out: the other side is the one to hide.
    var isMirrored = false { didSet { if isMirrored != oldValue { applyMaterials() } } }

    private var model: ModelEntity?
    private var prepared: PreparedAvatar?
    private var rig: HumanoidRig?
    private var solver = FKSolver()
    private var modelURL: URL?

    init() {}

    func load(url: URL, cache: AvatarCache) async {
        modelURL = url
        do {
            let prepared = try await cache.prepared(url)
            self.prepared = prepared
            about = prepared.about
            let model = ModelEntity(mesh: prepared.mesh, materials: prepared.materials(shaded: shadesToon, mirrored: isMirrored))
            self.model = model
            root.addChild(model)
            rebuild(override: RiggedCostumeEntity.readOverride(forModel: url), overrideURL: RiggedCostumeEntity.overrideURL(forModel: url))
        } catch {
            warnings = ["Could not load: \((error as? LocalizedError)?.errorDescription ?? error.localizedDescription)"]
            summary = "failed to load"
        }
    }

    private func applyMaterials() {
        guard let prepared, let model else { return }
        model.model?.materials = prepared.materials(shaded: shadesToon, mirrored: isMirrored)
    }

    func apply(override: RigOverride, save: Bool) {
        guard let modelURL else { return }
        let url = RiggedCostumeEntity.overrideURL(forModel: modelURL)
        if save {
            if override.isEmpty { try? FileManager.default.removeItem(at: url) } else if let data = try? override.encoded() { try? data.write(to: url, options: .atomic) }
        }
        rebuild(override: override, overrideURL: url)
    }

    private func rebuild(override: RigOverride, overrideURL: URL?) {
        guard let prepared else { return }
        let rest = prepared.rest
        let map = HumanoidMap.resolve(names: rest.paths, parents: rest.parents, positions: rest.worldTransforms().positions, stated: prepared.statedBones, override: override.isEmpty ? nil : override)
        rig = HumanoidRig(rest: rest, map: map)
        solver.reset()
        setJoints(rest.localRotations)
        rigReport = RigReport(map: map, jointPaths: rest.paths, override: override, overrideURL: overrideURL)
        var warnings = prepared.warnings + map.warnings
        if rig == nil {
            warnings.insert("No hips were found, so the model is shown whole and does not follow the body. If it has a skeleton, choose its bones in the table below.", at: 0)
        }
        self.warnings = warnings
        let driven = map.bones.keys.filter { !$0.isFinger }.count
        let how = prepared.statedBones.isEmpty ? (map.scheme == "plain names" ? "" : " (\(map.scheme) names)") : " (the file\u{2019}s own list)"
        summary = "\(prepared.about.format): \(prepared.about.contents); \(driven) bones found\(how)"
    }

    private func setJoints(_ rotations: [simd_quatf]) {
        guard let prepared, let model, rotations.count == prepared.jointCount else { return }
        var transforms = model.jointTransforms
        guard transforms.count == rotations.count else { return }
        for index in transforms.indices {
            transforms[index] = Transform(scale: SIMD3<Float>(repeating: 1), rotation: rotations[index], translation: prepared.localTranslations[index])
        }
        model.jointTransforms = transforms
    }

    func update(live: Live3D?, deltaTime: Float) {
        guard let prepared else { return }
        guard let rig else {
            // Nothing to pose: the whole model at the hips, scaled to the person, feet on the floor.
            if let live, live.joints.count >= 17 {
                let scale = (live.bodyHeight > 0.5 ? live.bodyHeight : 1.7) / prepared.height
                root.scale = SIMD3<Float>(repeating: scale)
                let floor = min(live.joints[Body3D.leftAnkle].y, live.joints[Body3D.rightAnkle].y) - 0.07
                root.position = SIMD3<Float>(live.joints[Body3D.root].x, floor - prepared.lowest * scale, live.joints[Body3D.root].z)
            }
            return
        }
        guard let result = solver.solve(rig: rig, live: live, deltaTime: deltaTime) else { return }
        setJoints(result.localRotations)
        root.scale = SIMD3<Float>(repeating: result.scale)
        root.position = result.hipsPosition - rig.restHipsPosition * result.scale
    }
}
