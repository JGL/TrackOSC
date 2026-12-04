//
//  VRM1Parser.swift
//  AvatarCore
//
//  VRM 1.0: the `VRMC_vrm` extension (bones, expressions, who made it and
//  on what terms) and `VRMC_springBone` (chains and colliders).
//

import Foundation
import simd

enum VRM1Parser {
    static let presets: Set<String> = ["happy", "angry", "sad", "relaxed", "surprised", "aa", "ih", "ou", "ee", "oh", "blink", "blinkLeft", "blinkRight",
                                       "lookUp", "lookDown", "lookLeft", "lookRight", "neutral"]

    static func parse(_ vrm: JSONValue, springBone: JSONValue?, document: GLTFDocument) -> VRMModel {
        var model = VRMModel(version: .v1)
        model.specVersion = vrm["specVersion"]?.string ?? ""
        let nodes = document.nodes ?? []

        if let meta = vrm["meta"] {
            func text(_ key: String) -> String { meta[key]?.string?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "" }
            model.meta.name = text("name")
            model.meta.version = text("version")
            model.meta.authors = (meta["authors"]?.array ?? []).compactMap(\.string).filter { !$0.isEmpty }
            model.meta.contact = text("contactInformation")
            model.meta.copyright = text("copyrightInformation")
            model.meta.references = (meta["references"]?.array ?? []).compactMap(\.string).filter { !$0.isEmpty }
            model.meta.licenceURL = text("licenseUrl")
            model.meta.otherLicenceURL = text("otherLicenseUrl")
            model.meta.thumbnailImage = meta["thumbnailImage"]?.int
            func term(_ label: String, _ key: String, _ words: [String: String]) {
                let value = text(key)
                if !value.isEmpty { model.meta.terms.append(.init(label, words[value] ?? value)) }
            }
            func allowed(_ label: String, _ key: String) {
                if let value = meta[key]?.bool { model.meta.terms.append(.init(label, value ? "allowed" : "not allowed")) }
            }
            term("Who may wear it", "avatarPermission", ["onlyAuthor": "only the author", "onlySeparatelyLicensedPerson": "only people given permission", "everyone": "everyone"])
            allowed("Excessive violence", "allowExcessivelyViolentUsage")
            allowed("Excessively sexual use", "allowExcessivelySexualUsage")
            term("Commercial use", "commercialUsage", ["personalNonProfit": "personal, not for profit", "personalProfit": "personal, for profit", "corporation": "by companies too"])
            allowed("Political or religious use", "allowPoliticalOrReligiousUsage")
            allowed("Antisocial or hateful use", "allowAntisocialOrHateUsage")
            term("Credit", "creditNotation", ["required": "required", "unnecessary": "not needed"])
            allowed("Passing the file on", "allowRedistribution")
            term("Changing it", "modification", ["prohibited": "not allowed", "allowModification": "allowed", "allowModificationRedistribution": "allowed, and the result may be passed on"])
        }

        for (name, bone) in vrm["humanoid"]?["humanBones"]?.object ?? [:] {
            if let node = bone["node"]?.int { model.humanoid[name] = node }
        }
        model.checkBones(nodeCount: nodes.count)

        func expressions(_ list: [String: JSONValue]?, preset: Bool) {
            for (name, expression) in (list ?? [:]).sorted(by: { $0.key < $1.key }) {
                let binds: [VRMModel.MorphBind] = (expression["morphTargetBinds"]?.array ?? []).compactMap { bind in
                    // 1.0 names the node that carries the mesh.
                    guard let node = bind["node"]?.int, let mesh = nodes[safe: node]?.mesh, let index = bind["index"]?.int, index >= 0 else { return nil }
                    return VRMModel.MorphBind(mesh: mesh, target: index, weight: min(max(bind["weight"]?.float ?? 1, 0), 1))
                }
                model.expressions.append(VRMModel.Expression(name: name, isPreset: preset && presets.contains(name), binds: binds, isBinary: expression["isBinary"]?.bool ?? false))
            }
        }
        expressions(vrm["expressions"]?["preset"]?.object, preset: true)
        expressions(vrm["expressions"]?["custom"]?.object, preset: false)
        model.lookAtKind = vrm["lookAt"]?["type"]?.string ?? ""

        if let springBone {
            for collider in springBone["colliders"]?.array ?? [] {
                let node = collider["node"]?.int ?? -1
                var shape = VRMModel.ColliderShape.sphere(offset: .zero, radius: 0)
                if let sphere = collider["shape"]?["sphere"] {
                    shape = .sphere(offset: sphere["offset"]?.vector3 ?? .zero, radius: sphere["radius"]?.float ?? 0)
                } else if let capsule = collider["shape"]?["capsule"] {
                    shape = .capsule(offset: capsule["offset"]?.vector3 ?? .zero, radius: capsule["radius"]?.float ?? 0, tail: capsule["tail"]?.vector3 ?? .zero)
                }
                // Kept even if its node is wrong, so the groups' numbering holds; such a one is never hit.
                model.colliders.append(.init(node: node >= 0 && node < nodes.count ? node : -1, shape: shape))
            }
            for group in springBone["colliderGroups"]?.array ?? [] {
                let members = (group["colliders"]?.array ?? []).compactMap(\.int).filter { $0 >= 0 && $0 < model.colliders.count && model.colliders[$0].node >= 0 }
                model.colliderGroups.append(.init(name: group["name"]?.string ?? "", colliders: members))
            }
            for spring in springBone["springs"]?.array ?? [] {
                let joints: [VRMModel.SpringJoint] = (spring["joints"]?.array ?? []).compactMap { joint in
                    guard let node = joint["node"]?.int, node >= 0, node < nodes.count else { return nil }
                    return VRMModel.SpringJoint(node: node, hitRadius: joint["hitRadius"]?.float ?? 0, stiffness: joint["stiffness"]?.float ?? 1, gravityPower: joint["gravityPower"]?.float ?? 0,
                                                gravityDirection: joint["gravityDir"]?.vector3 ?? SIMD3<Float>(0, -1, 0), drag: joint["dragForce"]?.float ?? 0.5)
                }
                guard !joints.isEmpty else { continue }
                let groups = (spring["colliderGroups"]?.array ?? []).compactMap(\.int).filter { $0 >= 0 && $0 < model.colliderGroups.count }
                let centre = spring["center"]?.int.flatMap { $0 >= 0 && $0 < nodes.count ? $0 : nil }
                model.springs.append(.init(name: spring["name"]?.string ?? "", joints: joints, colliderGroups: groups, centre: centre))
            }
            model.colliders = model.colliders.map { $0.node >= 0 ? $0 : .init(node: 0, shape: .sphere(offset: .zero, radius: 0)) }
        }
        model.hasNodeConstraints = nodes.contains { $0.extensions?["VRMC_node_constraint"] != nil }
        return model
    }
}
