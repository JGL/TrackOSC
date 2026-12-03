//
//  InspectorPanel.swift
//  TrackOSC Costumes (macOS)
//
//  What the current costume contains, which layers are placed right now,
//  and the parser's warnings.
//

import CostumeCore
import SwiftUI

struct InspectorPanel: View {
    @Bindable var store: CostumesStore

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                if let puppet = store.puppet {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(puppet.name).font(.headline)
                        Text(puppet.summary).font(.caption).foregroundStyle(.secondary)
                        if case .drawn = puppet {} else {
                        Text("\(puppet.kindName), viewBox \(Int(puppet.viewBox.width)) \u{00D7} \(Int(puppet.viewBox.height))\(puppet.guideCount > 0 ? ", \(puppet.guideCount) guide\(puppet.guideCount == 1 ? "" : "s")" : "")")
                            .font(.caption2).foregroundStyle(.tertiary)
                        }
                        if store.scene.isLive {
                            Text(facingText(puppet)).font(.caption).foregroundStyle(.secondary)
                        }
                        if case .drawn = puppet, store.characterMilliseconds > 0 {
                            Text(String(format: "Bending and drawing: %.1f ms a frame", store.characterMilliseconds)).font(.caption2.monospaced()).foregroundStyle(.tertiary)
                        }
                        if store.isLoading { Text("Loading\u{2026}").font(.caption).foregroundStyle(.secondary) }
                    }
                    if !puppet.warnings.isEmpty {
                        GroupBox {
                            VStack(alignment: .leading, spacing: 4) {
                                ForEach(Array(puppet.warnings.enumerated()), id: \.offset) { _, warning in
                                    Label(warning, systemImage: "exclamationmark.triangle").font(.caption)
                                }
                            }
                        } label: { Text("Warnings").foregroundStyle(.orange) }
                    }
                    GroupBox(partsTitle(puppet)) {
                        VStack(alignment: .leading, spacing: 3) {
                            ForEach(puppet.parts) { part in
                                HStack(spacing: 6) {
                                    Circle()
                                        .fill(store.liveLayers.contains(part.id) ? Color.green : Color.primary.opacity(0.15))
                                        .frame(width: 7, height: 7)
                                    Text(part.label).font(.caption.monospaced()).lineLimit(1)
                                    Spacer()
                                    Text(part.detail).font(.caption2).foregroundStyle(.secondary)
                                    if part.hasPivot { Image(systemName: "line.diagonal").font(.caption2).foregroundStyle(.tertiary).help("Has a pivot") }
                                }
                            }
                        }
                    }
                    incoming
                } else {
                    Text(store.isLoading ? "Loading\u{2026}" : (store.loadError ?? "No costume selected.")).foregroundStyle(.secondary)
                }
            }
            .padding()
        }
    }

    private var incoming: some View {
        GroupBox("Arriving") {
            VStack(alignment: .leading, spacing: 3) {
                row("Bodies", store.scene.persons.count)
                row("Hands", store.scene.hands.count)
                row("Faces", store.scene.faces.count, note: store.scene.faces.contains { $0.landmarks.count >= 76 } ? "with landmarks" : nil)
                if store.scene.isAttract { Text("Attract figure").font(.caption).foregroundStyle(.secondary) }
                Text("Face parts need the Face Landmarks detector; hand parts need Hands. Without them they follow the head and the wrists. With the skeleton shown (K), a character's derived face points are dotted: the wearer's left red, right blue.")
                    .font(.caption2).foregroundStyle(.tertiary).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func row(_ name: String, _ count: Int, note: String? = nil) -> some View {
        HStack {
            Text(name).font(.caption)
            Spacer()
            if let note, count > 0 { Text(note).font(.caption2).foregroundStyle(.secondary) }
            Text("\(count)").font(.caption.monospaced()).foregroundStyle(count > 0 ? .primary : .tertiary)
        }
    }

    private func partsTitle(_ puppet: Puppet) -> String {
        switch puppet {
        case .poseAnimator: "Bone groups"
        case .drawn: "Parts of the mesh"
        case .layered: "Layers"
        }
    }

    private func facingText(_ puppet: Puppet) -> String {
        switch puppet {
        case .layered: store.isFacingAway ? "Facing away (mirrored)" : "Facing the camera"
        case .poseAnimator: store.isFacingAway ? "Drawn mirrored (the figure is the drawing's mirror image)" : "Drawn as it was drawn"
        case .drawn: store.isFacingAway ? "Never mirrored: its left arm is following your right" : "Never mirrored: its left arm is following your left"
        }
    }
}

struct DisplayPanel: View {
    @Bindable var store: CostumesStore

    private func physicsSlider(_ title: String, value: Binding<CGFloat>, range: ClosedRange<CGFloat>) -> some View {
        LabeledContent(title) {
            HStack {
                Slider(value: value, in: range)
                Text(String(format: "%.2f", Double(value.wrappedValue))).font(.caption.monospaced()).frame(width: 36)
            }
        }
        .disabled(!store.physics.isEnabled)
    }

    var body: some View {
        Form {
            Section("Stage") {
                Toggle("Mirror (like a mirror on the wall)", isOn: $store.mirror)
                Picker("Frame", selection: $store.fit) {
                    ForEach(StageFit.allCases) { Text($0.label).tag($0) }
                }
                ColorPicker("Background", selection: Binding(get: { store.model.settings.stageBackground }, set: { store.model.settings.stageBackground = $0 }), supportsOpacity: false)
                Toggle("Show the tracked skeleton", isOn: $store.showSkeleton)
            }
            Section("Motion") {
                LabeledContent("Smoothing") {
                    Slider(value: $store.smoothing, in: 0...0.4)
                }
                LabeledContent("Fade when a part is lost") {
                    HStack {
                        Slider(value: $store.fadeSeconds, in: 0...1.5)
                        Text(String(format: "%.1f s", store.fadeSeconds)).font(.caption.monospaced()).frame(width: 36)
                    }
                }
                LabeledContent("Attract figure after") {
                    HStack {
                        Slider(value: $store.attractDelay, in: 0...120, step: 5)
                        Text(store.attractDelay == 0 ? "never" : "\(Int(store.attractDelay)) s").font(.caption.monospaced()).frame(width: 44)
                    }
                }
            }
            Section("Physics") {
                Toggle("Hair, tails and props move", isOn: $store.physics.isEnabled)
                physicsSlider("Gravity", value: $store.physics.gravity, range: 0...2)
                physicsSlider("Stiffness", value: $store.physics.stiffness, range: 0...1)
                physicsSlider("Damping", value: $store.physics.damping, range: 0...1)
                physicsSlider("Bounce", value: $store.physics.bounce, range: 0...1)
                Toggle("Collide with bodies", isOn: $store.physics.collideWithBodies)
                Toggle("Props bounce off the stage edges", isOn: $store.physics.stageEdges)
                Button("Drop Props Again") { store.dropProps() }
                Text("Applies to layers named .dangle or .spring and to prop: layers. P drops the props again; K shows the collision shapes.")
                    .font(.caption2).foregroundStyle(.secondary)
            }
            Section("Drawn characters") {
                Picker("Limb lengths", selection: $store.proportions) {
                    Text("The drawing's own").tag(CharacterProportions.character)
                    Text("The wearer's").tag(CharacterProportions.wearer)
                }
                Text("A drawing keeps its own proportions and follows the directions of your limbs, or is stretched so its joints sit on yours. It is never mirrored: whichever of your arms is on its left side of the screen moves its left arm.")
                    .font(.caption2).foregroundStyle(.secondary)
            }
            Section("Recording") {
                if store.recorder.isRecording {
                    Text(String(format: "Recording\u{2026} %.0f s, %d frames", store.recorder.duration, store.recorder.frameCount)).foregroundStyle(.red)
                } else if let url = store.recorder.lastRecording {
                    HStack {
                        Text("Saved \(url.lastPathComponent)").font(.caption).lineLimit(1)
                        Spacer()
                        Button("Show") { NSWorkspace.shared.activateFileViewerSelecting([url]) }.controlSize(.small)
                    }
                }
                if let error = store.recorder.lastError { Text(error).font(.caption).foregroundStyle(.red) }
                Text("V records the stage to an .mp4 in Downloads at the window's size.").font(.caption2).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }
}
