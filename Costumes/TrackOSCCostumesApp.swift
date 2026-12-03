//
//  TrackOSCCostumesApp.swift
//  TrackOSC Costumes (macOS)
//
//  Dresses tracked bodies, faces and hands in SVG costumes with named
//  layers, Pose Animator characters and Animated Drawings characters:
//  bundled ones, a folder of your own that reloads as you draw, and
//  characters made here from a drawing.
//

import SwiftUI

@main
struct TrackOSCCostumesApp: App {
    @State private var store = CostumesStore()

    var body: some Scene {
        WindowGroup {
            ContentView(store: store)
                .frame(minWidth: 1000, minHeight: 640)
                .tint(.yellow)
        }
        .commands {
            CommandGroup(replacing: .newItem) { NewCharacterCommand() }
            ReceiverCommands(model: store.model)
            CommandMenu("Costume") {
                Button("Previous Costume") { store.nextCostume(-1) }
                    .keyboardShortcut("[", modifiers: [.command])
                Button("Next Costume") { store.nextCostume(1) }
                    .keyboardShortcut("]", modifiers: [.command])
                Button("Reload") { store.reload() }
                    .keyboardShortcut("r", modifiers: [.command])
                Divider()
                Toggle("Mirror", isOn: $store.mirror)
                Toggle("Show Skeleton", isOn: $store.showSkeleton)
                Divider()
                Button("Choose Costumes Folder\u{2026}") { store.library.chooseFolder() }
                Button(store.recorder.isRecording ? "Stop Recording" : "Record Stage") { store.toggleRecording() }
            }
        }

        // Its own window, so the stage keeps running beside it and a character can be tried on as it is made.
        Window("New Character from Drawing", id: MakerModel.windowID) {
            CharacterMakerView(store: store)
                .frame(minWidth: 860, minHeight: 600)
                .tint(.yellow)
        }
        .defaultSize(width: 1040, height: 720)
        .restorationBehavior(.disabled)   // an installation should come back up as a stage, not with this open
    }
}

/// File > New Character from Drawing… (a view, so it can reach `openWindow`).
private struct NewCharacterCommand: View {
    @Environment(\.openWindow) private var openWindow
    var body: some View {
        Button("New Character from Drawing\u{2026}") { openWindow(id: MakerModel.windowID) }
            .keyboardShortcut("n", modifiers: [.command])
    }
}
