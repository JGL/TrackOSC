//
//  CostumesStore.swift
//  TrackOSC Costumes (macOS)
//
//  The app's state: the receiver model and scene builder, the library,
//  the chosen costume (or one per person), a rig per tracked person, the
//  display settings, keyboard shortcuts, recording, and a 60 Hz tick that
//  solves every rig into a StageFrame the stage and the recorder both draw.
//  Costumes load away from the main actor (a drawn character takes a
//  moment to mesh); a character's mesh is drawn by the GPU into a picture
//  once per tick, so drawing the frame stays plain Core Graphics.
//

import AppKit
import CostumeCore
import Foundation
import Observation
import PoseioscShared
import simd

enum CostumeAssignment: String, CaseIterable, Identifiable {
    /// Everyone wears the chosen costume.
    case same
    /// Each new person gets the next costume in the library.
    case cycle
    var id: String { rawValue }
    var label: String { self == .same ? "Everyone the same" : "Cycle through the library" }
}

enum StageFit: String, CaseIterable, Identifiable {
    case fit, fill
    var id: String { rawValue }
    var label: String { self == .fit ? "Fit (letterbox)" : "Fill (crop)" }
}

/// Everything needed to draw one frame, computed on the main actor and drawn anywhere.
struct StageFrame: @unchecked Sendable {
    /// One person's draw items, back to front.
    struct Wearer {
        var items: [DrawItem]
    }
    var wearers: [Wearer] = []
    /// Scenery to draw (once per puppet in use), with the transform that fits its document to the stage.
    var scenery: [([SVGShape], CGAffineTransform)] = []
    /// Debug overlay: points a character's rig derived (face points), coloured by side.
    var debugPoints: [DebugPoint] = []
    /// Loose props, drawn under and over the people.
    var propsBehind: [DrawItem] = []
    var propsFront: [DrawItem] = []
    /// Debug overlay: the bodies as collision shapes, and the points of dangling chains.
    var debugColliders: [Collider] = []
    var debugChains: [[CGPoint]] = []
    var size = CGSize(width: 1280, height: 720)
    var frameRect = CGRect.zero
    var isAttract = false
    var skeleton: [[CGPoint]] = []   // debug lines
}

@Observable @MainActor
final class CostumesStore {
    let model = ReceiverModel(app: .costumes)
    let builder = SceneBuilder()
    let library = CostumeLibrary()
    let recorder = CanvasRecorder()
    let maker = MakerModel()

    // Settings (UserDefaults).
    var mirror: Bool { didSet { UserDefaults.standard.set(mirror, forKey: "mirror"); builder.mirror = mirror } }
    var fit: StageFit { didSet { UserDefaults.standard.set(fit.rawValue, forKey: "fit") } }
    var assignment: CostumeAssignment { didSet { UserDefaults.standard.set(assignment.rawValue, forKey: "assignment"); assignments.removeAll() } }
    var smoothing: Float { didSet { UserDefaults.standard.set(smoothing, forKey: "smoothing"); builder.smoothing = smoothing } }
    var fadeSeconds: Double { didSet { UserDefaults.standard.set(fadeSeconds, forKey: "fadeSeconds") } }
    var attractDelay: Double { didSet { UserDefaults.standard.set(attractDelay, forKey: "attractDelay"); builder.attractDelay = Float(attractDelay) } }
    var showSkeleton: Bool { didSet { UserDefaults.standard.set(showSkeleton, forKey: "showSkeleton") } }
    /// Sliders for everything that dangles, springs or bounces.
    var physics: PhysicsSettings { didSet { Self.store(physics) } }
    /// Drawn characters keep their own limb lengths, or take the wearer's.
    var proportions: CharacterProportions { didSet { UserDefaults.standard.set(proportions.rawValue, forKey: "proportions") } }

    private(set) var selectedID: String?
    private(set) var puppet: Puppet?
    private(set) var loadError: String?
    private(set) var isLoading = false
    /// A character from the maker being tried on before it is saved: everyone wears it while it is set.
    var previewPuppet: Puppet? { didSet { rigs.removeAll() } }
    /// Milliseconds spent bending and drawing drawn characters each frame (smoothed).
    private(set) var characterMilliseconds: Double = 0
    private(set) var frame = StageFrame()
    private(set) var scene = TrackingScene.empty
    /// Which layers were placed this frame (for the inspector's live dots).
    private(set) var liveLayers: Set<Int> = []
    private(set) var isFacingAway = false
    var viewSize = CGSize(width: 1280, height: 720)
    var backingScale: CGFloat = 2

    private var rigs: [Int: PuppetRig] = [:]
    private var assignments: [Int: String] = [:]
    private var loaded: [String: Puppet] = [:]
    private var loading: Set<String> = []
    private var failed: Set<String> = []
    private var loadGeneration = 0
    private var rasteriser: MeshRasteriser?
    private var triedRasteriser = false
    /// One world of loose props per costume in use (by costume name).
    private var propWorlds: [String: PropWorld] = [:]
    private var cycleIndex = 0
    private var keyMonitor: Any?
    private var tickTask: Task<Void, Never>?
    private var lastChangeCount = 0

    init() {
        mirror = UserDefaults.standard.object(forKey: "mirror") as? Bool ?? true
        fit = StageFit(rawValue: UserDefaults.standard.string(forKey: "fit") ?? "") ?? .fit
        assignment = CostumeAssignment(rawValue: UserDefaults.standard.string(forKey: "assignment") ?? "") ?? .same
        smoothing = UserDefaults.standard.object(forKey: "smoothing") as? Float ?? 0.08
        fadeSeconds = UserDefaults.standard.object(forKey: "fadeSeconds") as? Double ?? 0.3
        attractDelay = UserDefaults.standard.object(forKey: "attractDelay") as? Double ?? 20
        showSkeleton = UserDefaults.standard.bool(forKey: "showSkeleton")
        physics = Self.storedPhysics()
        proportions = CharacterProportions(rawValue: UserDefaults.standard.string(forKey: "proportions") ?? "") ?? .character
        builder.mirror = mirror
        builder.smoothing = smoothing
        builder.attractDelay = Float(attractDelay)
        let stored = UserDefaults.standard.string(forKey: "costume")
        if let entry = library.entries.first(where: { $0.id == stored }) ?? library.entries.first { select(entry) }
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

    var selectedEntry: CostumeEntry? { library.entries.first { $0.id == selectedID } }

    func select(_ entry: CostumeEntry) {
        selectedID = entry.id
        UserDefaults.standard.set(entry.id, forKey: "costume")
        reload()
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

    /// Save the maker's character as a folder inside `root` (the made-here place, or the user's folder), then wear it.
    @discardableResult
    func saveMakerCharacter(in root: URL) -> Bool {
        let editing = maker.editingURL.flatMap { $0.deletingLastPathComponent().standardizedFileURL.path == root.standardizedFileURL.path ? $0 : nil }
        let destination = library.characterURL(named: maker.name, in: root, replacing: editing)
        guard let saved = maker.save(to: destination) else { return false }
        previewPuppet = nil
        library.rescan()
        if let entry = library.entry(at: saved) { select(entry) }
        return true
    }

    /// Put every loose prop back where it was drawn.
    func dropProps() {
        let bounds = CGRect(origin: .zero, size: viewSize)
        for key in propWorlds.keys { propWorlds[key]?.drop(bounds: bounds) }
    }

    private static func storedPhysics() -> PhysicsSettings {
        let d = UserDefaults.standard
        var p = PhysicsSettings()
        p.isEnabled = d.object(forKey: "physicsEnabled") as? Bool ?? p.isEnabled
        p.gravity = (d.object(forKey: "physicsGravity") as? Double).map { CGFloat($0) } ?? p.gravity
        p.stiffness = (d.object(forKey: "physicsStiffness") as? Double).map { CGFloat($0) } ?? p.stiffness
        p.damping = (d.object(forKey: "physicsDamping") as? Double).map { CGFloat($0) } ?? p.damping
        p.bounce = (d.object(forKey: "physicsBounce") as? Double).map { CGFloat($0) } ?? p.bounce
        p.collideWithBodies = d.object(forKey: "physicsCollide") as? Bool ?? p.collideWithBodies
        p.stageEdges = d.object(forKey: "physicsEdges") as? Bool ?? p.stageEdges
        return p
    }

    private static func store(_ p: PhysicsSettings) {
        let d = UserDefaults.standard
        d.set(p.isEnabled, forKey: "physicsEnabled")
        d.set(Double(p.gravity), forKey: "physicsGravity")
        d.set(Double(p.stiffness), forKey: "physicsStiffness")
        d.set(Double(p.damping), forKey: "physicsDamping")
        d.set(Double(p.bounce), forKey: "physicsBounce")
        d.set(p.collideWithBodies, forKey: "physicsCollide")
        d.set(p.stageEdges, forKey: "physicsEdges")
    }

    /// Load the chosen costume again (and forget the others). The one being worn stays on until its replacement is ready.
    func reload() {
        loadGeneration += 1
        for case .drawn(let character) in loaded.values where character.id != currentCharacterID { rasteriser?.forget(character.id) }
        loaded.removeAll()
        loading.removeAll()
        failed.removeAll()
        guard let entry = selectedEntry else { puppet = nil; isLoading = false; return }
        startLoading(entry)
    }

    private var currentCharacterID: UUID? {
        if case .drawn(let character)? = puppet { return character.id }
        return nil
    }

    private func startLoading(_ entry: CostumeEntry) {
        guard !loading.contains(entry.id) else { return }
        loading.insert(entry.id)
        if entry.id == selectedID { isLoading = true }
        let generation = loadGeneration
        Task { [weak self] in
            let result = await CostumeLibrary.loadPuppet(name: entry.name, url: entry.url)
            guard let self, generation == loadGeneration else { return }
            loading.remove(entry.id)
            let isSelected = entry.id == selectedID
            switch result {
            case .success(let fresh):
                loaded[entry.id] = fresh
                if isSelected {
                    if let old = currentCharacterID { rasteriser?.forget(old) }
                    puppet = fresh
                    loadError = nil
                    rigs.removeAll()
                    propWorlds.removeAll()
                }
            case .failure(let error):
                failed.insert(entry.id)
                if isSelected {
                    puppet = nil
                    loadError = error.localizedDescription
                }
            }
            if isSelected { isLoading = false }
        }
    }

    private func puppet(for entry: CostumeEntry) -> Puppet? {
        if let c = loaded[entry.id] { return c }
        if !failed.contains(entry.id) { startLoading(entry) }
        return nil
    }

    private func puppet(forPerson id: Int) -> Puppet? {
        if let previewPuppet { return previewPuppet }
        switch assignment {
        case .same:
            return puppet
        case .cycle:
            if let assigned = assignments[id], let entry = library.entries.first(where: { $0.id == assigned }) { return puppet(for: entry) }
            // One that would not load is left out of the cycle.
            let choices = library.entries.filter { !failed.contains($0.id) }
            guard !choices.isEmpty else { return nil }
            let entry = choices[cycleIndex % choices.count]
            cycleIndex += 1
            assignments[id] = entry.id
            return puppet(for: entry)
        }
    }

    // MARK: - Recording

    func toggleRecording() {
        if recorder.isRecording {
            recorder.stop()
        } else {
            recorder.start(appName: TrackOSCApp.costumes.displayName, width: Int(viewSize.width * backingScale), height: Int(viewSize.height * backingScale))
        }
    }

    // MARK: - Tick

    private func tick() {
        if library.changeCount != lastChangeCount {
            lastChangeCount = library.changeCount
            if selectedEntry == nil, let first = library.entries.first { select(first) } else { reload() }
        }
        scene = builder.update(latest: model.latest)
        let size = viewSize
        let aspect = CGFloat(max(scene.frameAspect, 0.05))
        var rect: CGRect
        if fit == .fit {
            var w = size.width, h = w / aspect
            if h > size.height { h = size.height; w = h * aspect }
            rect = CGRect(x: (size.width - w) / 2, y: (size.height - h) / 2, width: w, height: h)
        } else {
            var w = size.width, h = w / aspect
            if h < size.height { h = size.height; w = h * aspect }
            rect = CGRect(x: (size.width - w) / 2, y: (size.height - h) / 2, width: w, height: h)
        }
        func px(_ p: ScenePoint) -> CGPoint { CGPoint(x: rect.minX + CGFloat(p.x) * rect.width, y: rect.minY + CGFloat(p.y) * rect.height) }

        var next = StageFrame()
        next.size = size
        next.frameRect = rect
        next.isAttract = scene.isAttract
        var live: Set<Int> = []
        var seenIDs: Set<Int> = []
        var sceneryDone: Set<String> = []
        let dt = CGFloat(scene.deltaTime)
        var allColliders: [Collider] = []
        var scales: [CGFloat] = []
        var characterNanoseconds: UInt64 = 0
        let stageBounds = CGRect(origin: .zero, size: size)

        let firstPersonID = scene.persons.map(\.id).min()
        var wornPuppets: [String: Puppet] = [:]
        func wear(id: Int, input: RigInput) {
            guard let worn = puppet(forPerson: id) else { return }
            var rig = rigs[id] ?? PuppetRig()
            rig.mirrored = mirror
            rig.fadeSeconds = CGFloat(fadeSeconds)
            rig.physics = physics
            rig.proportions = proportions
            let started = DispatchTime.now().uptimeNanoseconds
            var solved = rig.solve(worn, input: input, deltaTime: dt)
            if case .drawn = worn {
                // The GPU draws the bent mesh into a picture; without one, the renderer falls back on drawing it slowly.
                if rasteriser == nil, !triedRasteriser { triedRasteriser = true; rasteriser = MeshRasteriser() }
                if let rasteriser { solved.items = rasteriser.rasterise(solved.items, clip: stageBounds, scale: backingScale) }
                characterNanoseconds += DispatchTime.now().uptimeNanoseconds - started
            }
            allColliders += solved.colliders
            if let ppm = solved.pixelsPerMetre { scales.append(ppm) }
            wornPuppets[worn.name] = worn
            if showSkeleton {
                next.debugColliders += solved.colliders
                next.debugChains += solved.chainNodes
            }
            rigs[id] = rig
            seenIDs.insert(id)
            if id == firstPersonID || firstPersonID == nil {
                isFacingAway = solved.isFlipped
                live = solved.liveParts
            }
            next.wearers.append(StageFrame.Wearer(items: solved.items))
            if showSkeleton { next.debugPoints += solved.debugPoints }
            if !sceneryDone.contains(worn.name) {
                sceneryDone.insert(worn.name)
                let shapes = worn.sceneryShapes
                if !shapes.isEmpty { next.scenery.append((shapes, CostumeRenderer.fit(viewBox: worn.viewBox, into: CGRect(origin: .zero, size: size)))) }
            }
        }

        func rigHand(_ h: SceneHand) -> RigHand { RigHand(joints: h.joints.map(px), visible: h.visible, isLeft: h.isLeft) }
        func rigFace(_ f: SceneFace) -> RigFace {
            RigFace(landmarks: f.landmarks.count >= 76 ? f.landmarks.map(px) : [], rollDegrees: CGFloat(f.rollDegrees), mouthOpenness: CGFloat(f.mouthOpenness))
        }

        let persons = scene.persons.sorted { $0.id < $1.id }
        for person in persons {
            let input = RigInput(body: person.joints.map(px), bodyVisible: person.visible, hands: person.hands.map(rigHand), face: person.face.map(rigFace))
            wear(id: person.id, input: input)
            if showSkeleton {
                for (a, b) in Skeleton.body17Edges where person.visible[a] && person.visible[b] {
                    next.skeleton.append([px(person.joints[a]), px(person.joints[b])])
                }
                if let face = person.face, face.landmarks.count >= 76 {
                    for p in face.landmarks { let q = px(p); next.skeleton.append([q, CGPoint(x: q.x + 1.5, y: q.y + 1.5)]) }
                }
                for hand in person.hands {
                    for (a, b) in Skeleton.hand21Edges where hand.visible[a] && hand.visible[b] {
                        next.skeleton.append([px(hand.joints[a]), px(hand.joints[b])])
                    }
                }
            }
        }
        if persons.isEmpty {
            // Nobody's body, but maybe hands or a face on their own: dress those.
            let noBody = [CGPoint](repeating: .zero, count: 17), none = [Bool](repeating: false, count: 17)
            let unattachedHands = scene.hands.filter { $0.personID == nil }
            let unattachedFaces = scene.faces.filter { $0.personID == nil }
            if !unattachedHands.isEmpty || !unattachedFaces.isEmpty {
                wear(id: -1, input: RigInput(body: noBody, bodyVisible: none, hands: unattachedHands.map(rigHand), face: unattachedFaces.first.map(rigFace)))
            }
        }
        // Costumes with only scenery still show it.
        if next.scenery.isEmpty, let puppet, !puppet.sceneryShapes.isEmpty {
            next.scenery.append((puppet.sceneryShapes, CostumeRenderer.fit(viewBox: puppet.viewBox, into: CGRect(origin: .zero, size: size))))
        }
        for id in rigs.keys where !seenIDs.contains(id) { rigs[id] = nil; assignments[id] = nil }

        // Loose props: one world per costume in use (the chosen one when nobody is here), shared by everyone.
        var worn = wornPuppets
        if worn.isEmpty, let puppet { worn[puppet.name] = puppet }
        let stage = CGRect(origin: .zero, size: size)
        let pixelsPerMetre = scales.isEmpty ? size.height / 2.2 : scales.reduce(0, +) / CGFloat(scales.count)
        for (name, candidate) in worn {
            guard case .layered(let costume) = candidate, costume.hasProps else { continue }
            let base = CostumeRenderer.fit(viewBox: costume.document.viewBox, into: stage)
            var world = propWorlds[name] ?? {
                var fresh = PropWorld()
                fresh.load(costume, base: base, bounds: stage)
                return fresh
            }()
            world.rebase(base)
            world.step(deltaTime: dt, colliders: allColliders, bounds: stage, settings: physics, pixelsPerMetre: pixelsPerMetre)
            let items = world.items()
            next.propsBehind += items.behind
            next.propsFront += items.front
            propWorlds[name] = world
        }
        for name in propWorlds.keys where worn[name] == nil { propWorlds[name] = nil }
        let milliseconds = Double(characterNanoseconds) / 1_000_000
        if abs(milliseconds - characterMilliseconds) > 0.01 { characterMilliseconds += (milliseconds - characterMilliseconds) * (milliseconds == 0 ? 1 : 0.1) }
        if !persons.isEmpty { liveLayers = live } else if scene.hands.isEmpty && scene.faces.isEmpty { liveLayers = [] } else { liveLayers = live }
        frame = next

        if recorder.isRecording {
            let snapshot = next
            let scale = backingScale
            let background = NSColor(model.settings.stageBackground).cgColor
            recorder.capture { context, pixelSize in
                context.setFillColor(background)
                context.fill(CGRect(origin: .zero, size: pixelSize))
                context.scaleBy(x: scale, y: scale)
                Self.draw(snapshot, in: context)
            }
        }
    }

    /// Draw a frame into a y-down CoreGraphics context (the Canvas's, or the recorder's flipped one).
    nonisolated static func draw(_ frame: StageFrame, in context: CGContext) {
        for (shapes, base) in frame.scenery {
            CostumeRenderer.drawScenery(shapes, base: base, in: context)
        }
        CostumeRenderer.draw(frame.propsBehind, in: context)
        for wearer in frame.wearers {
            CostumeRenderer.draw(wearer.items, in: context)
        }
        CostumeRenderer.draw(frame.propsFront, in: context)
        // Debug: collision shapes in amber, chain points in white.
        if !frame.debugColliders.isEmpty || !frame.debugChains.isEmpty {
            context.saveGState()
            context.setLineCap(.round)
            context.setStrokeColor(CGColor(srgbRed: 1, green: 0.7, blue: 0.1, alpha: 0.25))
            for collider in frame.debugColliders {
                context.setLineWidth(collider.radius * 2)
                context.move(to: collider.a)
                context.addLine(to: CGPoint(x: collider.b.x + 0.01, y: collider.b.y))
                context.strokePath()
            }
            context.setFillColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.9))
            context.setStrokeColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.6))
            context.setLineWidth(1)
            for chain in frame.debugChains where !chain.isEmpty {
                context.addLines(between: chain)
                context.strokePath()
                for node in chain { context.fillEllipse(in: CGRect(x: node.x - 2, y: node.y - 2, width: 4, height: 4)) }
            }
            context.restoreGState()
        }
        if !frame.skeleton.isEmpty {
            context.saveGState()
            context.setStrokeColor(CGColor(srgbRed: 0, green: 1, blue: 0.6, alpha: 0.7))
            context.setLineWidth(2)
            for line in frame.skeleton where line.count == 2 {
                context.move(to: line[0]); context.addLine(to: line[1])
            }
            context.strokePath()
            context.restoreGState()
        }
        // Derived face points: the subject's left in red, right in blue, the first point of each feature ringed.
        for point in frame.debugPoints {
            let colour: CGColor = switch point.kind {
            case .left: CGColor(srgbRed: 1, green: 0.25, blue: 0.25, alpha: 0.95)
            case .right: CGColor(srgbRed: 0.3, green: 0.55, blue: 1, alpha: 0.95)
            case .centre: CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.95)
            }
            context.setFillColor(colour)
            context.fillEllipse(in: CGRect(x: point.position.x - 1.25, y: point.position.y - 1.25, width: 2.5, height: 2.5))
            if point.isFirst {
                context.setStrokeColor(colour)
                context.setLineWidth(0.75)
                context.strokeEllipse(in: CGRect(x: point.position.x - 3.5, y: point.position.y - 3.5, width: 7, height: 7))
            }
        }
    }

    // MARK: - Keys

    private func installKeyMonitor() {
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self else { return event }
            if let responder = NSApp.keyWindow?.firstResponder, responder is NSTextView { return event }
            // The stage's single-letter keys are not for the character maker's window.
            if event.window?.identifier?.rawValue.hasPrefix(MakerModel.windowID) == true { return event }
            guard event.modifierFlags.intersection([.command, .control, .option]).isEmpty else { return event }
            guard let chars = event.charactersIgnoringModifiers?.lowercased(), !chars.isEmpty else { return event }
            switch chars {
            case "[": nextCostume(-1)
            case "]": nextCostume(1)
            case "m": mirror.toggle()
            case "k": showSkeleton.toggle()
            case "v": toggleRecording()
            case "r": reload()
            case "p": dropProps()
            case "1", "2", "3", "4", "5", "6", "7", "8", "9": select(index: Int(chars)! - 1)
            default: return event
            }
            return nil
        }
    }
}
