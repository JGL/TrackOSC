//
//  ContentView.swift
//  TrackOSC Router (macOS)
//

import SwiftUI

struct ContentView: View {
    @Bindable var store: RouterStore
    @State private var tab: String = {
        let args = CommandLine.arguments
        if let i = args.firstIndex(of: "--panel"), i + 1 < args.count { return args[i + 1].lowercased() }
        return "rules"
    }()

    var body: some View {
        ReceiverWindow(model: store.model) {
            ActivityStage(store: store)
        } controls: {
            TabView(selection: $tab) {
                Tab("Rules", systemImage: "list.bullet", value: "rules") {
                    RulesPanel(store: store)
                }
                Tab("VTube Studio", systemImage: "theatermasks", value: "vtube") {
                    VTubePanel(store: store)
                }
                Tab("Sources", systemImage: "gauge.with.dots.needle.33percent", value: "sources") {
                    SourcesPanel(store: store)
                }
                Tab("Outputs", systemImage: "cable.connector", value: "outputs") {
                    ScrollView { OutputsPanel(store: store).padding() }
                }
                Tab("Status", systemImage: "waveform.path.ecg", value: "status") {
                    ReceiverStatusView(model: store.model)
                }
            }
        } toolbar: {
            ToolbarItemGroup(placement: .automatic) {
                Toggle(isOn: Binding(get: { store.engine.dryRun }, set: { store.setDryRun($0) })) {
                    Label("Dry run", systemImage: "eye")
                }
                .help("Log what would happen without sending anything")
            }
        }
    }
}
