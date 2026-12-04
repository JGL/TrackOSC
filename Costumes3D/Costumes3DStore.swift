//
//  Costumes3DStore.swift
//  TrackOSC 3D Costumes (macOS)
//
//  The app's state: the receiver model, the stage, the library, one
//  costume entity per tracked 3D body (same costume for everyone, or
//  cycling through the library), settings, and a 60 Hz tick that feeds
//  fresh /poses3d/arr bodies to the entities and fades them when gone.
//

import AppKit
import Costume3DCore
import Foundation
import Observation
import PoseioscShared
import RealityKit
import simd

enum Costume3DAssignment: String, CaseIterable, Identifiable {
    case same, cycle
    var id: String { rawValue }
    var label: String { self == .same ? "Everyone the same" : "Cycle through the library" }
}

@Observable @MainActor
final class Costumes3DStore {
    let model = ReceiverModel(app: .costumes3D)
    let library = Costume3DLibrary()
    let stage = Stage3D(showGnomon: true)

    var orbit = OrbitState()
    var assignment: Costume3DAssignment { didSet { UserDefaults.standard.set(assignment.rawValue, forKey: "assignment"); clearWearers() } }
    var smoothing: Double { didSet { UserDefaults.standard.set(smoothing, forKey: "smoothing"); for w in wearers { (w.costume as? any RiggedCostume)?.smoothing = Float(smoothing) } } }
    var fadeSeconds: Double { didSet { UserDefaults.standard.set(fadeSeconds, forKey: "fadeSeconds") } }
    var showGnomon: Bool { didSet { UserDefaults.standard.set(showGnomon, forKey: "showGnomon"); stage.showsGnomon = showGnomon } }
    var mirror: Bool { didSet { UserDefaults.standard.set(mirror, forKey: "mirror"); stage.isMirrored = mirror; for w in wearers { (w.costume as? AvatarCostumeEntity)?.isMirrored = mirror } } }
    /// Light VRM toon materials like any other model's, in place of drawing them flat.
    var shadeToon: Bool { didSet { UserDefaults.standard.set(shadeToon, forKey: "shadeToon"); for w in wearers { (w.costume as? AvatarCostumeEntity)?.shadesToon = shadeToon } } }

    private(set) var selectedID: String?
    private(set) var poseCount = 0
    private(set) var lastHeights: [Float] = []
    private(set) var currentWarnings: [String] = []
    private(set) var currentSummary = ""
    /// The first wearer's bones, for the Rig tab (rigged models only).
    private(set) var currentRig: RigReport?
    /// What the first wearer's model file says about itself.
    private(set) var currentAbout: AvatarAbout?
    private(set) var isLoading = false
    private(set) var isReceiving3D = false

    private struct Wearer {
        var costume: any CostumeEntity
        var entryID: String
        var opacity: Float
        var lastSeen: Date
        /// Where this wearer's hips last were, to tell people apart from one frame to the next.
        var hips: SIMD3<Float>
        var isLive = true
    }
    private var wearers: [Wearer] = []
    private var cycleIndex = 0
    private var tickTask: Task<Void, Never>?
    private var lastTick = Date()
    private var lastChangeCount = 0
    private var keyMonitor: Any?
    private var loadGeneration = 0
    private let avatars = AvatarCache()

    init() {
        assignment = Costume3DAssignment(rawValue: UserDefaults.standard.string(forKey: "assignment") ?? "") ?? .same
        smoothing = UserDefaults.standard.object(forKey: "smoothing") as? Double ?? 0.06
        fadeSeconds = UserDefaults.standard.object(forKey: "fadeSeconds") as? Double ?? 0.4
        showGnomon = UserDefaults.standard.object(forKey: "showGnomon") as? Bool ?? true
        mirror = UserDefaults.standard.bool(forKey: "mirror")
        shadeToon = UserDefaults.standard.bool(forKey: "shadeToon")
        stage.isMirrored = mirror
        stage.showsGnomon = showGnomon
        let stored = UserDefaults.standard.string(forKey: "costume")
        selectedID = library.entries.first { $0.id == stored }?.id ?? library.entries.first?.id
        installKeyMonitor()
        tickTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(16))
                guard let self else { return }
                tick()
            }
        }
    }

    // MARK: - Selection

    var selectedEntry: Costume3DEntry? { library.entries.first { $0.id == selectedID } }

    func select(_ entry: Costume3DEntry) {
        selectedID = entry.id
        UserDefaults.standard.set(entry.id, forKey: "costume")
        clearWearers()
    }

    func select(index: Int) {
        guard library.entries.indices.contains(index) else { return }
        select(library.entries[index])
    }

    func nextCostume(_ step: Int = 1) {
        guard !library.entries.isEmpty else { return }
        let current = library.entries.firstIndex { $0.id == selectedID } ?? 0
        select(library.entries[(current + step + library.entries.count) % library.entries.count])
    }

    func reload() {
        avatars.forgetAll()
        clearWearers()
    }

    func resetView() { orbit = OrbitState() }

    private func clearWearers() {
        for w in wearers { w.costume.root.removeFromParent() }
        wearers.removeAll()
        cycleIndex = 0
        loadGeneration += 1
        currentWarnings = []
        currentSummary = ""
        currentRig = nil
        currentAbout = nil
    }

    // MARK: - Bones chosen by hand

    /// Point a bone at a joint (nil = leave it unmapped), for the selected model, and keep the choice.
    func choose(_ bone: HumanBone, joint: String?) {
        guard var override = currentRig?.override else { return }
        override.humanoid[bone.rawValue] = .some(joint)
        apply(override)
    }

    /// Go back to what the names and the skeleton's shape say for this bone.
    func forgetChoice(_ bone: HumanBone) {
        guard var override = currentRig?.override else { return }
        override.humanoid[bone.rawValue] = nil
        apply(override)
    }

    func setSwapLeftRight(_ on: Bool) {
        guard var override = currentRig?.override else { return }
        override.swapLeftRight = on
        apply(override)
    }

    func forgetAllChoices() { apply(RigOverride()) }

    private func apply(_ override: RigOverride) {
        guard let id = selectedID else { return }
        var saved = false
        for wearer in wearers where wearer.entryID == id {
            (wearer.costume as? any RiggedCostume)?.apply(override: override, save: !saved)
            saved = true
        }
        refreshWarnings()
    }

    // MARK: - Costume entities

    private func makeCostume(for entry: Costume3DEntry) -> any CostumeEntity {
        switch entry.kind {
        case .mannequin:
            return PrimitiveCostumeEntity(style: .mannequin)
        case .blocks:
            return PrimitiveCostumeEntity(style: .blocks)
        case .rigged(let url):
            let rigged = RiggedCostumeEntity()
            rigged.smoothing = Float(smoothing)
            let generation = loadGeneration
            isLoading = true
            Task { [weak self] in
                await rigged.load(url: url)
                guard let self, generation == loadGeneration else { return }
                isLoading = false
                refreshWarnings()
            }
            return rigged
        case .avatar(let url):
            let avatar = AvatarCostumeEntity()
            avatar.smoothing = Float(smoothing)
            avatar.shadesToon = shadeToon
            avatar.isMirrored = mirror
            let generation = loadGeneration
            isLoading = true
            Task { [weak self] in
                guard let self else { return }
                await avatar.load(url: url, cache: avatars)
                guard generation == loadGeneration else { return }
                isLoading = false
                refreshWarnings()
            }
            return avatar
        case .parts(let folder):
            let parts = PartsCostumeEntity()
            let generation = loadGeneration
            isLoading = true
            Task { [weak self] in
                await parts.load(folder: folder)
                guard let self, generation == loadGeneration else { return }
                isLoading = false
                refreshWarnings()
            }
            return parts
        }
    }

    private func entry(forWearer index: Int) -> Costume3DEntry? {
        switch assignment {
        case .same:
            return selectedEntry
        case .cycle:
            guard !library.entries.isEmpty else { return nil }
            let e = library.entries[cycleIndex % library.entries.count]
            cycleIndex += 1
            return e
        }
    }

    private func refreshWarnings() {
        guard let first = wearers.first(where: { $0.entryID == selectedID }) ?? wearers.first else { currentWarnings = []; currentSummary = ""; currentRig = nil; currentAbout = nil; return }
        currentWarnings = first.costume.warnings
        currentSummary = first.costume.summary
        currentRig = first.costume.rigReport
        currentAbout = first.costume.about
    }

    // MARK: - Tick

    private func tick() {
        let now = Date()
        let dt = Float(min(0.1, now.timeIntervalSince(lastTick)))
        lastTick = now
        if library.changeCount != lastChangeCount {
            lastChangeCount = library.changeCount
            if selectedEntry == nil { selectedID = library.entries.first?.id }
            clearWearers()
        }
        var poses: [Pose3DDetection] = []
        if case .poses3D(let decoded)? = model.fresh(.poses3D, at: now) { poses = decoded.detections }
        isReceiving3D = !poses.isEmpty
        poseCount = poses.count
        lastHeights = poses.map(\.bodyHeight)

        // Who is who: each pose goes to the wearer whose hips were nearest last frame (within a metre); a pose
        // nobody claims gets a new wearer, and a wearer nobody claims fades out. So people keep their costume,
        // and what it has learnt about them, when the sender lists them in another order.
        let bodies: [Live3D] = poses.map { pose in
            Live3D(joints: pose.joints.map { Stage3D.scenePosition(x: $0.x, y: $0.y, z: $0.z) }, bodyHeight: pose.bodyHeight)
        }
        var bodyOfWearer = [Int?](repeating: nil, count: wearers.count)
        var claimed = [Bool](repeating: false, count: bodies.count)
        var pairs: [(distance: Float, wearer: Int, body: Int)] = []
        for (w, wearer) in wearers.enumerated() {
            for (b, body) in bodies.enumerated() where body.joints.count >= 17 {
                let distance = simd_length(body.joints[Body3D.root] - wearer.hips)
                if distance < 1 { pairs.append((distance, w, b)) }
            }
        }
        for pair in pairs.sorted(by: { $0.distance < $1.distance }) where bodyOfWearer[pair.wearer] == nil && !claimed[pair.body] {
            bodyOfWearer[pair.wearer] = pair.body
            claimed[pair.body] = true
        }
        for (b, body) in bodies.enumerated() where !claimed[b] && body.joints.count >= 17 {
            guard let entry = entry(forWearer: wearers.count) else { break }
            let costume = makeCostume(for: entry)
            stage.figures.addChild(costume.root)
            costume.setOpacity(0)
            wearers.append(Wearer(costume: costume, entryID: entry.id, opacity: 0, lastSeen: now, hips: body.joints[Body3D.root]))
            bodyOfWearer.append(b)
            if wearers.count == 1 { refreshWarnings() }
        }
        var lowest: Float?
        let fadeStep = fadeSeconds > 0 ? dt / Float(fadeSeconds) : 1
        for i in wearers.indices {
            if let b = bodyOfWearer[i] {
                let live = bodies[b]
                wearers[i].costume.update(live: live, deltaTime: dt)
                wearers[i].lastSeen = now
                wearers[i].hips = live.joints[Body3D.root]
                wearers[i].isLive = true
                wearers[i].opacity = min(1, wearers[i].opacity + fadeStep)
                let ankleY = min(live.joints[Body3D.leftAnkle].y, live.joints[Body3D.rightAnkle].y)
                lowest = min(lowest ?? ankleY, ankleY)
            } else {
                wearers[i].costume.update(live: nil, deltaTime: dt)
                wearers[i].isLive = false
                wearers[i].opacity = max(0, wearers[i].opacity - fadeStep)
            }
            wearers[i].costume.setOpacity(wearers[i].opacity)
        }
        // Drop wearers that have faded out.
        let before = wearers.count
        wearers.removeAll { wearer in
            guard !wearer.isLive, wearer.opacity <= 0 else { return false }
            wearer.costume.root.removeFromParent()
            return true
        }
        if wearers.count != before { refreshWarnings() }
        if currentRig == nil, wearers.first?.costume.rigReport != nil { refreshWarnings() }
        stage.settleFloor(under: lowest)
    }

    // MARK: - Keys

    private func installKeyMonitor() {
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self else { return event }
            if let responder = NSApp.keyWindow?.firstResponder, responder is NSTextView { return event }
            guard event.modifierFlags.intersection([.command, .control, .option]).isEmpty else { return event }
            guard let chars = event.charactersIgnoringModifiers?.lowercased(), !chars.isEmpty else { return event }
            switch chars {
            case "[": nextCostume(-1)
            case "]": nextCostume(1)
            case "m": mirror.toggle()
            case "g": showGnomon.toggle()
            case "r": reload()
            case "0": resetView()
            case "1", "2", "3", "4", "5", "6", "7", "8", "9": select(index: Int(chars)! - 1)
            default: return event
            }
            return nil
        }
    }
}
