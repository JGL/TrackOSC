//
//  Panels3D.swift
//  TrackOSC 3D Costumes (macOS)
//

import Costume3DCore
import SwiftUI

struct Library3DPanel: View {
    @Bindable var store: Costumes3DStore

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            List(selection: Binding(get: { store.selectedID }, set: { id in
                if let id, let entry = store.library.entries.first(where: { $0.id == id }) { store.select(entry) }
            })) {
                Section("Built in") {
                    ForEach(store.library.bundled) { entry in row(entry) }
                }
                Section(store.library.folderURL?.lastPathComponent ?? "Your folder") {
                    if store.library.folderURL == nil {
                        Text("Choose a folder of models: VRM, glTF or GLB, Mixamo\u{2019}s .dae, or USD (.usdz), on any humanoid skeleton; and sub-folders of parts.").font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    } else if store.library.user.isEmpty {
                        Text("No models in this folder yet.").font(.caption).foregroundStyle(.secondary)
                    }
                    ForEach(store.library.user) { entry in row(entry) }
                }
            }
            .listStyle(.inset)
            Divider()
            HStack {
                Button("Choose Folder\u{2026}") { store.library.chooseFolder() }
                if store.library.folderURL != nil {
                    Button("Reveal") { store.library.revealFolder() }
                    Button("Forget") { store.library.forgetFolder() }
                }
                Spacer()
                Button {
                    NSWorkspace.shared.activateFileViewerSelecting([Bundle.main.url(forResource: "README", withExtension: "md") ?? Bundle.main.bundleURL])
                } label: { Label("About models", systemImage: "book") }
                .help("What kinds of model can be worn, and how to prepare one")
            }
            .controlSize(.small)
            .padding(8)
            if let error = store.library.folderError {
                Text(error).font(.caption).foregroundStyle(.orange).padding(.horizontal, 8).padding(.bottom, 6)
            }
            VStack(alignment: .leading, spacing: 6) {
                Picker("People", selection: $store.assignment) {
                    ForEach(Costume3DAssignment.allCases) { Text($0.label).tag($0) }
                }
                Text("Keys: [ and ] change costume, 1\u{2013}9 pick one, M mirror, G gnomon, 0 reset view, R reload.")
                    .font(.caption2).foregroundStyle(.secondary)
            }
            .controlSize(.small)
            .padding(8)
        }
    }

    private func row(_ entry: Costume3DEntry) -> some View {
        HStack {
            Image(systemName: icon(entry.kind)).foregroundStyle(entry.id == store.selectedID ? Color.accentColor : .secondary)
            Text(entry.name)
            Spacer()
            if let index = store.library.entries.firstIndex(of: entry), index < 9 {
                Text("\(index + 1)").font(.caption.monospaced()).foregroundStyle(.tertiary)
            }
        }
        .tag(entry.id)
    }

    private func icon(_ kind: Costume3DKind) -> String {
        switch kind {
        case .mannequin: "figure.stand"
        case .blocks: "cube"
        case .rigged: "figure.walk"
        case .avatar: "figure.wave"
        case .parts: "folder"
        }
    }
}

struct RigPanel: View {
    @Bindable var store: Costumes3DStore
    @State private var showsFingers = false

    private static let mainBones: [HumanBone] = [.hips, .spine, .chest, .upperChest, .neck, .head,
                                                 .leftShoulder, .leftUpperArm, .leftLowerArm, .leftHand, .rightShoulder, .rightUpperArm, .rightLowerArm, .rightHand,
                                                 .leftUpperLeg, .leftLowerLeg, .leftFoot, .leftToes, .rightUpperLeg, .rightLowerLeg, .rightFoot, .rightToes]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                if let entry = store.selectedEntry {
                    Text(entry.name).font(.headline)
                    Text(store.isLoading ? "Loading\u{2026}" : store.currentSummary).font(.caption).foregroundStyle(.secondary)
                    if store.poseCount == 0 {
                        Text("Nothing is worn until a 3D body arrives.").font(.caption).foregroundStyle(.tertiary)
                    }
                }
                if let about = store.currentAbout, about.saysAnything { AboutModelBox(about: about) }
                if !store.currentWarnings.isEmpty {
                    GroupBox {
                        VStack(alignment: .leading, spacing: 4) {
                            ForEach(Array(store.currentWarnings.enumerated()), id: \.offset) { _, warning in
                                Label(warning, systemImage: "exclamationmark.triangle").font(.caption).fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    } label: { Text("Warnings").foregroundStyle(.orange) }
                }
                if let rig = store.currentRig {
                    bones(rig)
                } else {
                    GroupBox("Rigged models") {
                        Text("A rigged model (VRM, glTF or GLB, Collada, USD) can use any humanoid skeleton. A VRM file lists its own bones; for the rest the app works out which joint is which bone from the joints' names (Mixamo, Unreal, Blender's Rigify, VRoid, Apple's motion-capture rig and plain names such as \u{201C}Left Elbow\u{201D}) and from the skeleton's shape. When one is worn, its bones are listed here and can be corrected.")
                            .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                }
                GroupBox("Parts folders") {
                    Text("One model per bone, named " + PartBone.allCases.map(\.rawValue).joined(separator: ", ") + ". The longest axis is laid along the bone, top to bottom.")
                        .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                Button("Show the models README") {
                    NSWorkspace.shared.activateFileViewerSelecting([Bundle.main.url(forResource: "README", withExtension: "md") ?? Bundle.main.bundleURL])
                }
                .controlSize(.small)
            }
            .padding()
        }
    }

    @ViewBuilder
    private func bones(_ rig: RigReport) -> some View {
        GroupBox("Bones") {
            VStack(alignment: .leading, spacing: 5) {
                Text("Which of the model's joints was taken for each bone, and how it was found. Choose another if one is wrong; choices are kept in a small file beside the model.")
                    .font(.caption2).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                Grid(alignment: .leading, horizontalSpacing: 6, verticalSpacing: 3) {
                    ForEach(Self.mainBones, id: \.self) { bone in row(bone, rig) }
                    if showsFingers {
                        ForEach(HumanBone.allCases.filter { $0.isFinger || [.jaw, .leftEye, .rightEye].contains($0) }, id: \.self) { bone in row(bone, rig) }
                    }
                }
                Toggle("Show the fingers, eyes and jaw", isOn: $showsFingers).font(.caption)
                HStack {
                    Toggle("Swap left and right", isOn: Binding(get: { rig.override.swapLeftRight }, set: { store.setSwapLeftRight($0) }))
                        .help("For a model whose joints named left are on its right")
                    Spacer()
                    Button("Forget My Choices") { store.forgetAllChoices() }.disabled(rig.override.isEmpty)
                }
                .font(.caption)
                .controlSize(.small)
                if !rig.override.isEmpty, let url = rig.overrideURL {
                    Text("Kept in \(url.lastPathComponent)").font(.caption2).foregroundStyle(.tertiary)
                }
            }
        }
    }

    private func row(_ bone: HumanBone, _ rig: RigReport) -> some View {
        let source = rig.map.sources[bone]
        let isRequired = HumanBone.required.contains(bone)
        let leafCounts = Dictionary(rig.jointPaths.map { (AppleRig.name(fromPath: $0), 1) }, uniquingKeysWith: +)
        return GridRow {
            Text(bone.label).font(.caption).foregroundStyle(rig.map.bones[bone] == nil && isRequired ? Color.orange : Color.primary)
            Picker("", selection: Binding(get: { rig.map.bones[bone].map { rig.jointPaths[$0] } ?? "" }, set: { path in
                if path.isEmpty { store.choose(bone, joint: nil) } else {
                    // The joint's own name where that is enough to find it again, else its whole path.
                    let leaf = AppleRig.name(fromPath: path)
                    store.choose(bone, joint: leafCounts[leaf] == 1 ? leaf : path)
                }
            })) {
                Text("\u{2013}").tag("")
                ForEach(rig.jointPaths, id: \.self) { path in Text(AppleRig.name(fromPath: path)).tag(path) }
            }
            .labelsHidden()
            .controlSize(.small)
            .frame(maxWidth: 210)
            HStack(spacing: 2) {
                Text(Self.badge(source)).font(.caption2).foregroundStyle(source == .chosen ? Color.accentColor : .secondary)
                if rig.override.humanoid[bone.rawValue] != nil {
                    Button { store.forgetChoice(bone) } label: { Image(systemName: "arrow.uturn.backward") }
                        .buttonStyle(.borderless).controlSize(.mini).help("Go back to what the names and shape say")
                }
            }
        }
    }

    private static func badge(_ source: HumanoidMap.Source?) -> String {
        switch source {
        case .chosen: "chosen"
        case .stated: "from the file"
        case .name: "by name"
        case .shape: "by shape"
        case nil: ""
        }
    }
}

/// Who made a model and on what terms, as its file says (a VRM states both).
struct AboutModelBox: View {
    let about: AvatarAbout

    var body: some View {
        GroupBox("About this model") {
            VStack(alignment: .leading, spacing: 4) {
                if !about.name.isEmpty {
                    Text(about.name + (about.version.isEmpty ? "" : " (version \(about.version))")).font(.callout.weight(.medium))
                }
                if !about.authors.isEmpty { line("By", about.authors.joined(separator: ", ")) }
                if !about.copyright.isEmpty { line("Copyright", about.copyright) }
                if !about.contact.isEmpty { line("Contact", about.contact) }
                ForEach(about.references, id: \.self) { line("Reference", $0) }
                if !about.terms.isEmpty {
                    Divider()
                    Text("Terms of use, as the file states them:").font(.caption2).foregroundStyle(.secondary)
                    ForEach(about.terms) { term in line(term.label, term.value) }
                }
                link("Licence", about.licenceURL)
                link("More terms", about.otherLicenceURL)
                if !about.terms.isEmpty || !about.licenceURL.isEmpty {
                    Text("TrackOSC shows these terms and does not enforce them: keeping to them is up to you.")
                        .font(.caption2).foregroundStyle(.tertiary).fixedSize(horizontal: false, vertical: true)
                }
                if !about.generator.isEmpty { line("Written by", about.generator) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func line(_ label: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(label).font(.caption).foregroundStyle(.secondary).frame(width: 96, alignment: .leading)
            Text(value).font(.caption).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
        }
    }

    @ViewBuilder
    private func link(_ label: String, _ address: String) -> some View {
        if let url = URL(string: address), let scheme = url.scheme?.lowercased(), scheme == "https" || scheme == "http" {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(label).font(.caption).foregroundStyle(.secondary).frame(width: 96, alignment: .leading)
                Link(address, destination: url).font(.caption).lineLimit(2)
            }
        } else if !address.isEmpty {
            line(label, address)
        }
    }
}

struct Display3DPanel: View {
    @Bindable var store: Costumes3DStore

    var body: some View {
        Form {
            Section("Stage") {
                Toggle("Mirror (like a mirror on the wall)", isOn: $store.mirror)
                Toggle("Axis gnomon and camera marker", isOn: $store.showGnomon)
                Toggle("Light toon models (VRM) like the others", isOn: $store.shadeToon)
                    .help("VRM models are usually drawn with flat colour, as their makers meant; this lights them by the stage instead")
                ColorPicker("Background", selection: Binding(get: { store.model.settings.stageBackground }, set: { store.model.settings.stageBackground = $0 }), supportsOpacity: false)
                Button("Reset View") { store.resetView() }
            }
            Section("Motion") {
                LabeledContent("Smoothing") {
                    HStack {
                        Slider(value: $store.smoothing, in: 0...0.5)
                        Text(String(format: "%.2f s", store.smoothing)).font(.caption.monospaced()).frame(width: 44)
                    }
                }
                LabeledContent("Fade when a body is lost") {
                    HStack {
                        Slider(value: $store.fadeSeconds, in: 0...2)
                        Text(String(format: "%.1f s", store.fadeSeconds)).font(.caption.monospaced()).frame(width: 36)
                    }
                }
            }
            Section {
                Text("Units are metres from /poses3d/arr: x right, y up, z Vision camera space, the camera marker at the origin. The floor settles under the lowest ankle.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }
}
