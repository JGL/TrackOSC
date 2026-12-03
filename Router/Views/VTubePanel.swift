//
//  VTubePanel.swift
//  TrackOSC Router (macOS)
//
//  The VTube Studio tab: the connection, the table of mappings with what
//  each is sending, and an editor for the selected row.
//

import SwiftUI
import VTubeCore

struct VTubePanel: View {
    @Bindable var store: RouterStore
    @State private var confirmReset = false

    var body: some View {
        @Bindable var link = store.vtube
        VSplitView {
            VStack(alignment: .leading, spacing: 0) {
                connection(link).padding(10)
                Divider()
                HStack {
                    Button { link.addRow() } label: { Image(systemName: "plus") }
                    Button { link.removeSelected() } label: { Image(systemName: "minus") }.disabled(link.selectedID == nil)
                    Spacer()
                    Button("Create Parameters") { link.createParameters() }
                        .disabled(!link.status.isReady)
                        .help("Create the TrackOSC parameters that VTube Studio does not have yet")
                    Button("Reset to the Standard Set\u{2026}") { confirmReset = true }
                }
                .controlSize(.small)
                .padding(8)
                List(selection: $link.selectedID) {
                    ForEach(link.mappings) { mapping in row(mapping, link) .tag(mapping.id) }
                        .onMove { link.mappings.move(fromOffsets: $0, toOffset: $1) }
                }
                .listStyle(.inset)
            }
            .frame(minHeight: 280)

            if let mapping = link.selected {
                ScrollView { MappingEditor(link: link, mapping: mapping).padding() }
                    .frame(minHeight: 220)
            } else {
                Text("Select a row, or add one.").foregroundStyle(.secondary).frame(maxWidth: .infinity, minHeight: 160)
            }
        }
        .confirmationDialog("Replace every row with the standard twenty-one?", isPresented: $confirmReset) {
            Button("Reset", role: .destructive) { link.resetToStandard() }
        } message: {
            Text("Rows you added or changed are lost. Parameters already created in VTube Studio stay there.")
        }
    }

    private func connection(_ link: VTubeLink) -> some View {
        @Bindable var link = link
        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Circle().fill(dotColour(link.status.phase)).frame(width: 9, height: 9)
                Text(link.statusText).lineLimit(2).fixedSize(horizontal: false, vertical: true)
                Spacer()
                if link.needsAuthorising { Button("Authorise\u{2026}") { link.authorise() }.help("Shows the request to allow this app in VTube Studio") }
            }
            HStack {
                Toggle("Connect to VTube Studio", isOn: $link.isEnabled)
                Spacer()
                TextField("Host", text: $link.host).textFieldStyle(.roundedBorder).frame(width: 120).onSubmit { link.reconnect() }
                TextField("Port", value: $link.port, format: .number.grouping(.never)).textFieldStyle(.roundedBorder).frame(width: 62).onSubmit { link.reconnect() }
            }
            HStack {
                Toggle("Send values", isOn: $link.isStreaming)
                Toggle("Mirror", isOn: $link.mirror).help("Swap left and right, so the avatar moves like your reflection")
                Spacer()
                Text("\(link.sentCount) messages").font(.caption.monospaced()).foregroundStyle(.secondary)
            }
            if let error = link.lastError, link.status.isReady {
                Text(error).font(.caption).foregroundStyle(.orange).lineLimit(2)
            } else if case .retrying(let why, _) = link.status.phase {
                Text(why).font(.caption).foregroundStyle(.secondary).lineLimit(2)
            }
            if link.skippedRows > 0 {
                Text("\(link.skippedRows) row\(link.skippedRows == 1 ? "" : "s") from a newer version could not be read; the file as it was is kept as vtube.json.bak.")
                    .font(.caption).foregroundStyle(.orange)
            }
            Text("In VTube Studio, switch on **Start API** in the general settings (port 8001) and allow \u{201C}TrackOSC Router\u{201D} when it asks. Then, in a model's settings, choose the TrackOSC\u{2026} parameters as the **input** of whichever Live2D parameters they should move.")
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }

    private func dotColour(_ phase: VTSStatus.Phase) -> Color {
        switch phase {
        case .ready: .green
        case .connecting, .waitingForApproval: .yellow
        case .denied: .orange
        case .retrying: .red
        case .off: .gray
        }
    }

    private func row(_ mapping: VTubeMapping, _ link: VTubeLink) -> some View {
        let problem = link.problem(with: mapping)
        let value = link.liveValues[mapping.id]
        return HStack(spacing: 8) {
            Toggle("", isOn: Binding(get: { mapping.isEnabled }, set: { var copy = mapping; copy.isEnabled = $0; link.update(copy) }))
                .toggleStyle(.checkbox).labelsHidden()
            Circle()
                .fill(problem != nil ? Color.orange : (value != nil && mapping.isEnabled ? Color.green : Color.primary.opacity(0.15)))
                .frame(width: 7, height: 7)
                .help(problem ?? (value != nil ? "Sending" : "Nothing to send: the source has no value"))
            VStack(alignment: .leading, spacing: 1) {
                Text(mapping.parameter).font(.callout.monospaced()).lineLimit(1)
                Text(problem ?? mapping.source.kind.label).font(.caption).foregroundStyle(problem == nil ? Color.secondary : Color.orange).lineLimit(1)
            }
            Spacer()
            Text(value.map { String(format: "%.2f", $0) } ?? "\u{2013}").font(.callout.monospaced()).foregroundStyle(.secondary)
        }
    }
}

private struct MappingEditor: View {
    let link: VTubeLink
    let mapping: VTubeMapping
    @State private var draft: VTubeMapping

    init(link: VTubeLink, mapping: VTubeMapping) {
        self.link = link
        self.mapping = mapping
        _draft = State(initialValue: mapping)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Picker("Writes to", selection: $draft.isCustom) {
                Text("A TrackOSC parameter, created for you").tag(true)
                Text("A parameter VTube Studio already has").tag(false)
            }
            if draft.isCustom {
                TextField("Name (4 to 32 letters and digits)", text: $draft.parameter).textFieldStyle(.roundedBorder)
                TextField("What it is (shown in VTube Studio)", text: $draft.explanation).textFieldStyle(.roundedBorder)
            } else {
                // Only what VTube Studio itself lists: its parameters' names are its own to say.
                let names = (link.status.defaultParameters + link.status.customParameters.filter { $0.addedBy != VTSSession.pluginName }).map(\.name)
                Picker("Parameter", selection: $draft.parameter) {
                    if !names.contains(draft.parameter) { Text(draft.parameter.isEmpty ? "Choose\u{2026}" : "\(draft.parameter) (not listed)").tag(draft.parameter) }
                    ForEach(names, id: \.self) { Text($0).tag($0) }
                }
                if names.isEmpty {
                    Text("Connect to VTube Studio to see its parameters.").font(.caption).foregroundStyle(.secondary)
                } else {
                    Text("This takes the parameter over from VTube Studio's own tracking while values are sent; Weight below mixes the two.")
                        .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
            }
            HStack {
                Picker("Reads", selection: $draft.source.kind) {
                    ForEach(SourceKind.allCases.filter { !$0.isText }) { Text($0.label).tag($0) }
                }
                if draft.source.kind.usesJoint {
                    Picker("Joint", selection: $draft.source.joint) {
                        ForEach(Array(draft.source.kind.jointNames.enumerated()), id: \.offset) { index, name in Text(name).tag(index) }
                    }
                    .labelsHidden().frame(width: 130)
                }
                if draft.source.kind.usesPerson {
                    Stepper("#\(draft.source.person + 1)", value: $draft.source.person, in: 0...31).help("Which detection, in the order the sender lists them")
                }
            }
            Grid(alignment: .leading, horizontalSpacing: 6, verticalSpacing: 6) {
                GridRow {
                    Text("Source from")
                    number($draft.inMin)
                    Text("to")
                    number($draft.inMax)
                }
                GridRow {
                    Text("becomes")
                    number($draft.outMin)
                    Text("to")
                    number($draft.outMax)
                    if draft.isCustom {
                        Text("resting at").padding(.leading, 6)
                        number($draft.rest)
                    }
                }
            }
            LabeledContent("Smoothing") { Slider(value: $draft.smoothing, in: 0...0.95) }
            LabeledContent("Weight") {
                HStack {
                    Slider(value: $draft.weight, in: 0...1)
                    Text(String(format: "%.2f", draft.weight)).font(.caption.monospaced()).frame(width: 34)
                }
            }
            Toggle("Swaps left and right with Mirror", isOn: $draft.flipsWithMirror)
            if let problem = link.problem(with: draft) {
                Label(problem, systemImage: "exclamationmark.triangle").font(.caption).foregroundStyle(.orange)
            }
        }
        .onChange(of: draft) { _, new in link.update(new) }
        .onChange(of: mapping.id) { _, _ in draft = mapping }
        .onChange(of: draft.source.kind) { _, kind in
            draft.inMin = kind.defaultRange.lowerBound
            draft.inMax = kind.defaultRange.upperBound
            if draft.source.kind.usesJoint { draft.source.joint = min(draft.source.joint, kind.jointNames.count - 1) }
        }
    }

    private func number(_ value: Binding<Double>) -> some View {
        TextField("", value: value, format: .number).textFieldStyle(.roundedBorder).frame(width: 62)
    }
}
