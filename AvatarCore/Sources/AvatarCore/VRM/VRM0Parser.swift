//
//  VRM0Parser.swift
//  AvatarCore
//
//  VRM 0.x (the `VRM` extension, as VRoid Studio and UniVRM wrote it for
//  years), read into VRM 1.0's terms: thumb bones renamed, expression
//  presets renamed (a → aa, joy → happy …), weights 0–100 → 0–1, spring
//  bone groups unrolled into chains, and collider offsets moved out of
//  Unity's left-handed axes.
//

import Foundation
import simd

enum VRM0Parser {
    /// 0.x preset → 1.0 name.
    static let presetNames: [String: String] = [
        "neutral": "neutral", "a": "aa", "i": "ih", "u": "ou", "e": "ee", "o": "oh",
        "blink": "blink", "blink_l": "blinkLeft", "blink_r": "blinkRight",
        "joy": "happy", "angry": "angry", "sorrow": "sad", "fun": "relaxed",
        "lookup": "lookUp", "lookdown": "lookDown", "lookleft": "lookLeft", "lookright": "lookRight",
    ]

    /// 0.x called the thumb's three bones proximal, intermediate, distal; 1.0 calls them metacarpal, proximal, distal.
    static func boneName(_ name: String) -> String {
        for side in ["left", "right"] {
            if name == side + "ThumbProximal" { return side + "ThumbMetacarpal" }
            if name == side + "ThumbIntermediate" { return side + "ThumbProximal" }
        }
        return name
    }

    static func parse(_ vrm: JSONValue, document: GLTFDocument) -> VRMModel {
        var model = VRMModel(version: .v0)
        model.specVersion = vrm["specVersion"]?.string ?? vrm["exporterVersion"]?.string ?? ""
        let nodes = document.nodes ?? []

        if let meta = vrm["meta"] {
            func text(_ key: String) -> String { meta[key]?.string?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "" }
            model.meta.name = text("title")
            model.meta.version = text("version")
            if !text("author").isEmpty { model.meta.authors = [text("author")] }
            model.meta.contact = text("contactInformation")
            if !text("reference").isEmpty { model.meta.references = [text("reference")] }
            model.meta.otherLicenceURL = text("otherLicenseUrl")
            model.meta.licenceURL = text("otherPermissionUrl")
            if let texture = meta["texture"]?.int, texture >= 0 { model.meta.thumbnailImage = document.textures?[safe: texture]?.source }
            func term(_ label: String, _ key: String, _ words: [String: String]) {
                let value = text(key)
                if !value.isEmpty { model.meta.terms.append(.init(label, words[value] ?? value)) }
            }
            term("Who may wear it", "allowedUserName", ["OnlyAuthor": "only the author", "ExplicitlyLicensedPerson": "only people given permission", "Everyone": "everyone"])
            // The format itself spells these two with a double s.
            term("Violent acts", "violentUssageName", ["Disallow": "not allowed", "Allow": "allowed"])
            term("Sexual acts", "sexualUssageName", ["Disallow": "not allowed", "Allow": "allowed"])
            term("Commercial use", "commercialUssageName", ["Disallow": "not allowed", "Allow": "allowed"])
            term("Licence", "licenseName", ["Redistribution_Prohibited": "redistribution prohibited", "CC0": "CC0", "CC_BY": "CC BY", "CC_BY_NC": "CC BY-NC", "CC_BY_SA": "CC BY-SA",
                                            "CC_BY_NC_SA": "CC BY-NC-SA", "CC_BY_ND": "CC BY-ND", "CC_BY_NC_ND": "CC BY-NC-ND", "Other": "other (see the link)"])
        }

        for bone in vrm["humanoid"]?["humanBones"]?.array ?? [] {
            guard let name = bone["bone"]?.string, let node = bone["node"]?.int else { continue }
            model.humanoid[boneName(name)] = node
        }
        model.checkBones(nodeCount: nodes.count)

        for group in vrm["blendShapeMaster"]?["blendShapeGroups"]?.array ?? [] {
            let preset = (group["presetName"]?.string ?? "unknown").lowercased()
            let own = group["name"]?.string ?? ""
            let mapped = presetNames[preset]
            let binds: [VRMModel.MorphBind] = (group["binds"]?.array ?? []).compactMap { bind in
                guard let mesh = bind["mesh"]?.int, let index = bind["index"]?.int, mesh >= 0, index >= 0 else { return nil }
                return VRMModel.MorphBind(mesh: mesh, target: index, weight: min(max((bind["weight"]?.float ?? 100) / 100, 0), 1))
            }
            let name = mapped ?? (own.isEmpty ? preset : own)
            guard !model.expressions.contains(where: { $0.name == name }) else { continue }
            model.expressions.append(VRMModel.Expression(name: name, isPreset: mapped != nil, binds: binds, isBinary: group["isBinary"]?.bool ?? false))
        }

        if let secondary = vrm["secondaryAnimation"] {
            for group in secondary["colliderGroups"]?.array ?? [] {
                guard let node = group["node"]?.int, node >= 0, node < nodes.count else { model.colliderGroups.append(.init(name: "", colliders: [])); continue }
                var members: [Int] = []
                for collider in group["colliders"]?.array ?? [] {
                    var offset = collider["offset"]?.vector3 ?? .zero
                    offset.z = -offset.z   // written in Unity's axes, where z runs the other way
                    members.append(model.colliders.count)
                    model.colliders.append(.init(node: node, shape: .sphere(offset: offset, radius: collider["radius"]?.float ?? 0)))
                }
                model.colliderGroups.append(.init(name: nodes[node].name ?? "", colliders: members))
            }
            for group in secondary["boneGroups"]?.array ?? [] {
                // "stiffiness" is the format's own spelling.
                let stiffness = group["stiffiness"]?.float ?? group["stiffness"]?.float ?? 1
                let gravityPower = group["gravityPower"]?.float ?? 0
                let gravityDirection = group["gravityDir"]?.vector3 ?? SIMD3<Float>(0, -1, 0)
                let drag = group["dragForce"]?.float ?? 0.4
                let hitRadius = group["hitRadius"]?.float ?? 0.02
                let centre = group["center"]?.int.flatMap { $0 >= 0 && $0 < nodes.count ? $0 : nil }
                let groups = (group["colliderGroups"]?.array ?? []).compactMap(\.int).filter { $0 >= 0 && $0 < model.colliderGroups.count }
                let comment = group["comment"]?.string ?? ""
                func joint(_ node: Int) -> VRMModel.SpringJoint {
                    VRMModel.SpringJoint(node: node, hitRadius: hitRadius, stiffness: stiffness, gravityPower: gravityPower, gravityDirection: gravityDirection, drag: drag)
                }
                // Each listed bone is the root of a tree; a chain runs down first children, and every other child starts a chain of its own.
                var starts = (group["bones"]?.array ?? []).compactMap(\.int).filter { $0 >= 0 && $0 < nodes.count }
                var visited: Set<Int> = []
                while !starts.isEmpty {
                    var node = starts.removeFirst()
                    var chain: [VRMModel.SpringJoint] = []
                    while !visited.contains(node) {
                        visited.insert(node)
                        chain.append(joint(node))
                        let children = (nodes[node].children ?? []).filter { $0 >= 0 && $0 < nodes.count }
                        guard let first = children.first else { break }
                        starts.append(contentsOf: children.dropFirst())
                        node = first
                    }
                    if !chain.isEmpty {
                        model.springs.append(.init(name: comment.isEmpty ? (nodes[chain[0].node].name ?? "") : comment, joints: chain, colliderGroups: groups, centre: centre))
                    }
                }
            }
        }
        model.lookAtKind = (vrm["firstPerson"]?["lookAtTypeName"]?.string ?? "").lowercased() == "blendshape" ? "expression" : "bone"
        return model
    }
}
