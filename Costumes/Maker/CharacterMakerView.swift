//
//  CharacterMakerView.swift
//  TrackOSC Costumes (macOS)
//
//  The window that turns a drawing into a character: the picture on the
//  left with its mask lit up and its sixteen joints as handles to drag,
//  the steps on the right. The stage keeps running in the main window, so
//  "Try It On" shows the character moving before it is saved.
//

import CostumeCore
import SwiftUI
import UniformTypeIdentifiers

struct CharacterMakerView: View {
    @Bindable var store: CostumesStore
    @State private var dragging: ADJoint?
    @State private var lastPoint: CGPoint?
    @State private var strokeActive = false
    @State private var pointer: CGPoint?
    @State private var isTargeted = false

    private var maker: MakerModel { store.maker }

    var body: some View {
        HStack(spacing: 0) {
            editor
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color(white: 0.12))
                .overlay { if isTargeted { RoundedRectangle(cornerRadius: 8).stroke(Color.accentColor, lineWidth: 3).padding(6) } }
                .onDrop(of: [.image, .fileURL], isTargeted: $isTargeted, perform: drop)
            Divider()
            steps.frame(width: 310)
        }
        .onPasteCommand(of: [.image, .fileURL]) { _ in maker.paste() }
        .onDisappear { store.previewPuppet = nil }
    }

    // MARK: - The picture

    private static func fit(_ image: CGImage, in size: CGSize) -> CGRect {
        let padding: CGFloat = 18
        let available = CGSize(width: max(1, size.width - padding * 2), height: max(1, size.height - padding * 2))
        let scale = min(available.width / CGFloat(image.width), available.height / CGFloat(image.height))
        let w = CGFloat(image.width) * scale, h = CGFloat(image.height) * scale
        return CGRect(x: (size.width - w) / 2, y: (size.height - h) / 2, width: w, height: h)
    }

    private var editor: some View {
        GeometryReader { proxy in
            if let image = maker.image {
                let rect = Self.fit(image, in: proxy.size)
                let scale = rect.width / CGFloat(image.width)
                Canvas { context, _ in
                    // The whole picture dimmed, then the character at full strength through its mask.
                    var dimmed = context
                    dimmed.opacity = maker.mask == nil ? 1 : 0.3
                    dimmed.draw(Image(decorative: image, scale: 1), in: rect)
                    if let maskImage = maker.maskImage {
                        context.withCGContext { cg in
                            cg.saveGState()
                            cg.translateBy(x: rect.minX, y: rect.maxY)
                            cg.scaleBy(x: 1, y: -1)
                            let local = CGRect(origin: .zero, size: rect.size)
                            cg.clip(to: local, mask: maskImage)
                            cg.draw(image, in: local)
                            cg.restoreGState()
                        }
                    }
                    func place(_ p: CGPoint) -> CGPoint { CGPoint(x: rect.minX + p.x * scale, y: rect.minY + p.y * scale) }
                    // Bones, then handles: the figure's left in orange, its right in blue.
                    for joint in ADJoint.allCases {
                        guard let parent = joint.parent, let a = maker.joints[parent], let b = maker.joints[joint] else { continue }
                        var line = Path()
                        line.move(to: place(a))
                        line.addLine(to: place(b))
                        context.stroke(line, with: .color(.black.opacity(0.7)), lineWidth: 4)
                        context.stroke(line, with: .color(.white.opacity(0.9)), lineWidth: 1.5)
                    }
                    for joint in ADJoint.allCases where joint != .root {
                        guard let p = maker.joints[joint] else { continue }
                        let centre = place(p)
                        let radius: CGFloat = joint == dragging ? 8 : 6
                        let dot = Path(ellipseIn: CGRect(x: centre.x - radius, y: centre.y - radius, width: radius * 2, height: radius * 2))
                        context.fill(dot, with: .color(Self.colour(joint)))
                        context.stroke(dot, with: .color(.black), lineWidth: 1.5)
                        let label = Text(Self.shortLabel(joint)).font(.system(size: 9, weight: .semibold)).foregroundStyle(.white)
                        let resolved = context.resolve(label)
                        let size = resolved.measure(in: CGSize(width: 200, height: 40))
                        let origin = CGPoint(x: centre.x + 9, y: centre.y - size.height / 2)
                        context.fill(Path(roundedRect: CGRect(origin: origin, size: size).insetBy(dx: -3, dy: -1), cornerRadius: 3), with: .color(.black.opacity(0.55)))
                        context.draw(resolved, at: origin, anchor: .topLeading)
                    }
                    // The brush.
                    if maker.tool != .joints, let pointer, rect.contains(pointer) {
                        let radius = maker.brushSize / 2 * scale
                        context.stroke(Path(ellipseIn: CGRect(x: pointer.x - radius, y: pointer.y - radius, width: radius * 2, height: radius * 2)),
                                       with: .color(maker.tool == .add ? .white : .red), lineWidth: 1.5)
                    }
                }
                .gesture(DragGesture(minimumDistance: 0).onChanged { value in
                    pointer = value.location
                    let p = CGPoint(x: min(max((value.location.x - rect.minX) / scale, 0), CGFloat(image.width - 1)),
                                    y: min(max((value.location.y - rect.minY) / scale, 0), CGFloat(image.height - 1)))
                    switch maker.tool {
                    case .joints:
                        if dragging == nil, lastPoint == nil {
                            // Pick up the nearest handle within reach.
                            let start = CGPoint(x: (value.startLocation.x - rect.minX) / scale, y: (value.startLocation.y - rect.minY) / scale)
                            let reach = 16 / scale
                            dragging = ADJoint.allCases.filter { $0 != .root }.compactMap { joint in maker.joints[joint].map { (joint, hypot($0.x - start.x, $0.y - start.y)) } }
                                .filter { $0.1 <= reach }.min { $0.1 < $1.1 }?.0
                        }
                        if let dragging {
                            maker.joints[dragging] = p
                            if dragging == .hip { maker.joints[.root] = p }
                        }
                    case .add, .erase:
                        if !strokeActive { maker.beginStroke(); strokeActive = true }
                        maker.dab(at: p, from: lastPoint, adding: maker.tool == .add)
                    }
                    lastPoint = p
                }.onEnded { _ in
                    if strokeActive { maker.endStroke() } else { maker.refreshWarnings() }
                    dragging = nil
                    lastPoint = nil
                    strokeActive = false
                })
                .onContinuousHover { phase in
                    if case .active(let location) = phase { pointer = location } else { pointer = nil }
                }
            } else {
                VStack(spacing: 14) {
                    Image(systemName: "scribble.variable").font(.system(size: 54)).foregroundStyle(.secondary)
                    Text("Drop a picture of a figure here").font(.title3)
                    Text("A drawing on paper, photographed or scanned, works well: one figure, facing you, arms and legs apart, on plain paper.")
                        .font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center).frame(maxWidth: 380)
                    HStack {
                        Button("Open\u{2026}") { maker.openPanel() }
                        Button("Paste") { maker.paste() }
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }

    private static func colour(_ joint: ADJoint) -> Color {
        if joint.rawValue.hasPrefix("left") { return .orange }
        if joint.rawValue.hasPrefix("right") { return Color(red: 0.3, green: 0.65, blue: 1) }
        return .white
    }

    private static func shortLabel(_ joint: ADJoint) -> String {
        switch joint {
        case .neck: "head"
        case .torso: "chest"
        case .hip, .root: "hips"
        default: joint.rawValue.replacingOccurrences(of: "left_", with: "L ").replacingOccurrences(of: "right_", with: "R ")
        }
    }

    private func drop(_ providers: [NSItemProvider]) -> Bool {
        guard let provider = providers.first else { return false }
        let maker = maker
        let suggested = provider.suggestedName ?? "My Character"
        if provider.hasItemConformingToTypeIdentifier(UTType.image.identifier) {
            _ = provider.loadDataRepresentation(forTypeIdentifier: UTType.image.identifier) { data, _ in
                guard let data else { return }
                Task { @MainActor in maker.importData(data, name: suggested) }
            }
            return true
        }
        if provider.canLoadObject(ofClass: URL.self) {
            _ = provider.loadObject(ofClass: URL.self) { url, _ in
                guard let url else { return }
                Task { @MainActor in maker.importFile(url) }
            }
            return true
        }
        return false
    }

    // MARK: - The steps

    private var steps: some View {
        @Bindable var maker = store.maker
        return ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                GroupBox("1  The drawing") {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Button("Open\u{2026}") { maker.openPanel() }
                            Button("Paste") { maker.paste() }
                            Spacer()
                            Button("Start Again") { store.previewPuppet = nil; maker.clear() }.disabled(maker.image == nil)
                        }
                        if let image = maker.image {
                            Text("\(image.width) \u{00D7} \(image.height) pixels").font(.caption).foregroundStyle(.secondary)
                        } else {
                            Text("Or drop a picture on the left.").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                GroupBox("2  The mask") {
                    VStack(alignment: .leading, spacing: 8) {
                        Picker("Find it by", selection: Binding(get: { maker.method }, set: { maker.method = $0; maker.findMask() })) {
                            ForEach(maker.availableMethods) { Text($0.label).tag($0) }
                        }
                        if maker.method == .paper {
                            LabeledContent("Sensitivity") {
                                Slider(value: Binding(get: { 86 - maker.sensitivity }, set: { maker.sensitivity = 86 - $0 }), in: 6...80) { editing in
                                    if !editing { maker.findMask() }
                                }
                            }
                            .help("Further right catches fainter lines (and more of the paper's shadows).")
                        }
                        Picker("Tool", selection: $maker.tool) {
                            ForEach(MakerModel.Tool.allCases) { Text($0.label).tag($0) }
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                        if maker.tool != .joints {
                            LabeledContent("Brush") { Slider(value: $maker.brushSize, in: 4...160) }
                        }
                        HStack {
                            Button("Undo") { maker.undo() }.disabled(!maker.canUndo)
                            Button("Tidy Up") { maker.tidyMask() }.help("Fill holes and drop loose specks")
                            Spacer()
                            if maker.mask != nil { Text(String(format: "%.0f %% of the picture", maker.maskCoverage * 100)).font(.caption).foregroundStyle(.secondary) }
                        }
                        Text("The bright part is the character; the dimmed part is left out. Everything inside the outline should be bright, with no gaps between the legs filled in.")
                            .font(.caption2).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .disabled(maker.image == nil)
                GroupBox("3  The joints") {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Button("Guess Again") { maker.guessJoints() }
                            Button("Swap Left and Right") { maker.swapSides() }
                        }
                        if !maker.jointSource.isEmpty { Text(maker.jointSource).font(.caption).foregroundStyle(.secondary) }
                        Text("Drag each handle to the middle of its joint. Left and right are the figure's own: for a figure facing you, its left (orange) is on your right. \u{201C}head\u{201D} goes in the middle of the head, \u{201C}chest\u{201D} between the shoulders.")
                            .font(.caption2).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                        ForEach(Array(maker.warnings.enumerated()), id: \.offset) { _, warning in
                            Label(warning, systemImage: "exclamationmark.triangle").font(.caption).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .disabled(!maker.hasDrawing)
                GroupBox("4  Wear it") {
                    VStack(alignment: .leading, spacing: 8) {
                        TextField("Name", text: $maker.name)
                        HStack {
                            Button("Try It On") { maker.tryOn { store.previewPuppet = $0 } }
                                .help("Wear it on the stage without saving")
                            Button(maker.editingURL == nil ? "Save" : "Save Changes") { store.saveMakerCharacter(in: CostumeLibrary.madeFolder) }
                                .keyboardShortcut("s", modifiers: [.command])
                                .buttonStyle(.borderedProminent)
                        }
                        if let folder = store.library.folderURL, !CharacterFolder.isCharacter(folder) {
                            Button("Save in \u{201C}\(folder.lastPathComponent)\u{201D}") { store.saveMakerCharacter(in: folder) }
                                .help("Write the character's folder into your costumes folder instead")
                        }
                        Text("Saving writes a folder with texture.png, mask.png and char_cfg.yaml, the layout Meta's Animated Drawings uses.")
                            .font(.caption2).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .disabled(!maker.hasDrawing)
                HStack(spacing: 6) {
                    if maker.isBusy { ProgressView().controlSize(.small) }
                    Text(maker.status).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                if let error = maker.error {
                    Label(error, systemImage: "xmark.octagon").font(.caption).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(12)
        }
    }
}
