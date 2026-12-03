//
//  VTubeLink.swift
//  TrackOSC Router (macOS)
//
//  The Router's output to VTube Studio: a table of mappings, each reading
//  one source from the tracking and writing one of VTube Studio's tracking
//  parameters thirty times a second through its plugin API. The standard
//  rows write custom parameters named TrackOSC…, which this app creates;
//  in VTube Studio they are then chosen as the inputs of a model's Live2D
//  parameters. (TrackOSC does not load Live2D models itself: VTube Studio
//  does that, and this drives it.)
//

import AppKit
import Foundation
import Observation
import PoseioscShared
import VTubeCore

struct VTubeMapping: Codable, Identifiable, Hashable {
    var id = UUID()
    var isEnabled = true
    /// The tracking parameter written to.
    var parameter: String
    /// One of ours (created if missing) rather than one VTube Studio or another plugin already has.
    var isCustom = true
    var explanation = ""
    var source: ValueSource
    var inMin: Double
    var inMax: Double
    var outMin: Double
    var outMax: Double
    /// Where a custom parameter rests when nothing is sent.
    var rest = 0.0
    /// 0 follows at once; towards 1 it glides.
    var smoothing = 0.35
    /// 1 replaces VTube Studio's own value; less mixes with its face tracking.
    var weight = 1.0
    /// Left and right swap when Mirror is on.
    var flipsWithMirror = false

    func mapped(_ raw: Double, mirror: Bool) -> Double {
        let t = inMax == inMin ? 0 : min(max((raw - inMin) / (inMax - inMin), 0), 1)
        let out = outMin + t * (outMax - outMin)
        return mirror && flipsWithMirror ? outMin + outMax - out : out
    }

    var spec: VTSParameterSpec {
        VTSParameterSpec(parameterName: parameter, explanation: String(explanation.prefix(250)), min: min(outMin, outMax), max: max(outMin, outMax), defaultValue: rest)
    }

    /// The rows the app starts with: twenty-one custom parameters covering what TrackOSC tracks.
    static var standard: [VTubeMapping] {
        func row(_ name: String, _ why: String, _ kind: SourceKind, joint: Int = 0, person: Int = 0, _ input: ClosedRange<Double>, _ output: ClosedRange<Double>,
                 inverted: Bool = false, flips: Bool = false, smoothing: Double = 0.35) -> VTubeMapping {
            VTubeMapping(parameter: "TrackOSC" + name, explanation: why, source: ValueSource(kind: kind, joint: joint, person: person),
                         inMin: input.lowerBound, inMax: input.upperBound, outMin: inverted ? output.upperBound : output.lowerBound,
                         outMax: inverted ? output.lowerBound : output.upperBound, smoothing: smoothing, flipsWithMirror: flips)
        }
        let leftWrist = FrameMetrics.leftWristIndex, rightWrist = FrameMetrics.rightWristIndex
        return [
            row("Presence", "1 while a body is tracked, else 0.", .peopleCount, 0...1, 0...1, smoothing: 0.6),
            row("NoseX", "The nose across the picture, -1 left to 1 right.", .noseX, 0...1, -1...1, flips: true),
            row("NoseY", "The nose up the picture, -1 bottom to 1 top.", .noseY, 0...1, -1...1, inverted: true),
            row("FaceX", "The face's centre across the picture, -1 to 1.", .faceCentreX, 0...1, -1...1, flips: true),
            row("FaceY", "The face's centre up the picture, -1 to 1.", .faceCentreY, 0...1, -1...1, inverted: true),
            row("FaceSize", "The face's width as a share of the picture: nearer is larger.", .faceWidth, 0...0.5, 0...1),
            row("FaceYaw", "The head turning left and right, in degrees.", .faceYaw, -30...30, -30...30, flips: true),
            row("FacePitch", "The head nodding up and down, in degrees.", .facePitch, -30...30, -30...30),
            row("FaceRoll", "The head tilting to a shoulder, in degrees.", .faceRoll, -30...30, -30...30, flips: true),
            row("MouthOpen", "0 closed to 1 wide open (needs Face Landmarks).", .mouthOpenness, 0...1, 0...1, smoothing: 0.2),
            row("LeftWristX", "The left wrist across the picture, -1 to 1.", .jointX, joint: leftWrist, 0...1, -1...1, flips: true),
            row("LeftWristY", "The left wrist up the picture, -1 to 1.", .jointY, joint: leftWrist, 0...1, -1...1, inverted: true),
            row("RightWristX", "The right wrist across the picture, -1 to 1.", .jointX, joint: rightWrist, 0...1, -1...1, flips: true),
            row("RightWristY", "The right wrist up the picture, -1 to 1.", .jointY, joint: rightWrist, 0...1, -1...1, inverted: true),
            row("LeftHandUp", "1 while the left wrist is above its shoulder.", .leftHandRaised, 0...1, 0...1, smoothing: 0.5),
            row("RightHandUp", "1 while the right wrist is above its shoulder.", .rightHandRaised, 0...1, 0...1, smoothing: 0.5),
            row("Hand1Open", "The first hand, 0 a fist to 1 open (needs Hands).", .handOpenness, person: 0, 0...1, 0...1, smoothing: 0.25),
            row("Hand2Open", "The second hand, 0 a fist to 1 open (needs Hands).", .handOpenness, person: 1, 0...1, 0...1, smoothing: 0.25),
            row("BodyLean", "The body leaning sideways, -1 to 1 for 30 degrees each way.", .bodyLean, -30...30, -1...1, flips: true),
            row("ShoulderTilt", "The slope of the shoulders, -1 to 1 for 30 degrees each way.", .shoulderTilt, -30...30, -1...1, flips: true),
            row("Distance", "How far away the body is, 0 at half a metre to 1 at four (needs 3D Body).", .distance3D, 0.5...4, 0...1, smoothing: 0.6),
        ]
    }
}

/// The token VTube Studio gave this app, kept with the app's settings.
struct VTubeTokenDefaults: VTSTokenStore {
    static let key = "vtubeToken"
    func load() -> String? { UserDefaults.standard.string(forKey: Self.key) }
    func save(_ token: String?) {
        if let token { UserDefaults.standard.set(token, forKey: Self.key) } else { UserDefaults.standard.removeObject(forKey: Self.key) }
    }
}

@Observable @MainActor
final class VTubeLink {
    // Settings.
    var isEnabled: Bool { didSet { UserDefaults.standard.set(isEnabled, forKey: "vtubeEnabled"); if isEnabled != oldValue { isEnabled ? connect(mayAsk: true) : disconnect() } } }
    var host: String { didSet { UserDefaults.standard.set(host, forKey: "vtubeHost") } }
    var port: Int { didSet { UserDefaults.standard.set(port, forKey: "vtubePort") } }
    var isStreaming: Bool { didSet { UserDefaults.standard.set(isStreaming, forKey: "vtubeStreaming") } }
    var mirror: Bool { didSet { UserDefaults.standard.set(mirror, forKey: "vtubeMirror") } }

    var mappings: [VTubeMapping] { didSet { if mappings != oldValue { mappingsChanged() } } }
    var selectedID: UUID?

    private(set) var status = VTSStatus()
    /// What each row is sending now (absent when its source has nothing).
    private(set) var liveValues: [UUID: Double] = [:]
    private(set) var sentCount = 0
    private(set) var lastError: String?
    private(set) var skippedRows = 0

    private var session: VTSSession?
    private var statusTask: Task<Void, Never>?
    private var saveTask: Task<Void, Never>?
    private var smoothed: [UUID: Double] = [:]
    private var ruleSpecs: [VTSParameterSpec] = []
    private var ticks = 0

    static let fileURL: URL = RuleStore.fileURL.deletingLastPathComponent().appendingPathComponent("vtube.json")

    init() {
        let defaults = UserDefaults.standard
        isEnabled = defaults.bool(forKey: "vtubeEnabled")
        host = defaults.string(forKey: "vtubeHost") ?? "127.0.0.1"
        // integer(forKey:) also reads a number given on the command line, which arrives as text.
        port = defaults.object(forKey: "vtubePort") != nil && (1...65535).contains(defaults.integer(forKey: "vtubePort")) ? defaults.integer(forKey: "vtubePort") : VTS.defaultPort
        isStreaming = defaults.object(forKey: "vtubeStreaming") as? Bool ?? true
        mirror = defaults.bool(forKey: "vtubeMirror")
        if let data = try? Data(contentsOf: Self.fileURL), let stored = try? LossyArray<VTubeMapping>.decode(data) {
            mappings = stored.elements
            skippedRows = stored.skipped
            if stored.skipped > 0 {
                let backup = Self.fileURL.appendingPathExtension("bak")
                try? FileManager.default.removeItem(at: backup)
                try? FileManager.default.copyItem(at: Self.fileURL, to: backup)
            }
        } else {
            mappings = VTubeMapping.standard
        }
        selectedID = mappings.first?.id
        // Coming back up connects again without asking; `-vtubeAskAtLaunch YES` is for checking from the command line.
        if isEnabled { connect(mayAsk: defaults.bool(forKey: "vtubeAskAtLaunch")) }
    }

    var selected: VTubeMapping? { mappings.first { $0.id == selectedID } }

    // MARK: - Connection

    private func connect(mayAsk: Bool) {
        disconnect()
        guard let url = VTSClient.url(host: host, port: port) else {
            lastError = "\(host):\(port) is not an address."
            return
        }
        let session = VTSSession(url: url, tokens: VTubeTokenDefaults())
        self.session = session
        let specs = wantedSpecs
        statusTask = Task { [weak self] in
            await session.setWanted(specs)
            await session.start(mayAsk: mayAsk)
            for await status in session.statuses {
                guard let self, !Task.isCancelled else { return }
                self.status = status
            }
        }
    }

    private func disconnect() {
        statusTask?.cancel()
        statusTask = nil
        if let session { Task { await session.stop() } }
        session = nil
        status = VTSStatus()
        liveValues = [:]
        smoothed = [:]
    }

    /// Use the host and port as they now stand. This does not by itself ask for permission: only switching
    /// Connect on and the Authorise button do, so VTube Studio shows its request when the user has just asked for it.
    func reconnect() {
        if isEnabled { connect(mayAsk: false) }
    }

    /// Ask VTube Studio (again) to allow this app.
    func authorise() {
        guard let session else { return }
        Task { await session.authorise() }
    }

    func createParameters() {
        guard let session else { return }
        let specs = wantedSpecs
        Task {
            await session.setWanted(specs)
            await session.ensureParameters()
            await session.refresh()
        }
    }

    func refreshParameters() {
        guard let session else { return }
        Task { await session.refresh() }
    }

    var statusText: String {
        switch status.phase {
        case .off: isEnabled ? "Starting\u{2026}" : "Off"
        case .connecting: "Connecting to \(host):\(port)\u{2026}"
        case .waitingForApproval: "Waiting for you to allow \u{201C}TrackOSC Router\u{201D} in VTube Studio\u{2026}"
        case .ready: status.modelLoaded ? "Connected \u{2013} model \u{201C}\(status.modelName)\u{201D}" : "Connected \u{2013} no model loaded"
        case .denied(let why): why
        case .retrying(_, let seconds): "VTube Studio is not answering at \(host):\(port). Is it running, with Start API switched on? Trying again in \(seconds) s."
        }
    }

    var needsAuthorising: Bool { if case .denied = status.phase { true } else { false } }

    // MARK: - The table

    private var wantedSpecs: [VTSParameterSpec] {
        var seen: Set<String> = []
        return (mappings.filter(\.isCustom).map(\.spec) + ruleSpecs).filter { seen.insert($0.parameterName).inserted }
    }

    /// Rules that set a parameter VTube Studio does not have get it created, from 0 to 1.
    func syncWanted(rules: [Rule]) {
        let known = Set(status.defaultParameters.map(\.name))
        ruleSpecs = rules.compactMap { rule in
            guard case .vtubeParameter(let name, _) = rule.action, VTS.isValidParameterName(name), !known.contains(name) else { return nil }
            return VTSParameterSpec(parameterName: name, explanation: "Set by the TrackOSC Router rule \u{201C}\(rule.name.prefix(120))\u{201D}.", min: 0, max: 1, defaultValue: 0)
        }
        pushWanted()
    }

    private func pushWanted() {
        guard let session else { return }
        let specs = wantedSpecs
        Task { await session.setWanted(specs) }
    }

    private func mappingsChanged() {
        saveTask?.cancel()
        saveTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(600))
            guard let self, !Task.isCancelled else { return }
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            if let data = try? encoder.encode(mappings) { try? data.write(to: Self.fileURL, options: .atomic) }
            pushWanted()
        }
    }

    func addRow() {
        var n = 1
        while mappings.contains(where: { $0.parameter == "TrackOSCCustom\(n)" }) { n += 1 }
        let row = VTubeMapping(parameter: "TrackOSCCustom\(n)", source: ValueSource(kind: .noseX), inMin: 0, inMax: 1, outMin: 0, outMax: 1)
        mappings.append(row)
        selectedID = row.id
    }

    func removeSelected() {
        guard let index = mappings.firstIndex(where: { $0.id == selectedID }) else { return }
        mappings.remove(at: index)
        selectedID = mappings[safe: min(index, mappings.count - 1)]?.id
    }

    func resetToStandard() {
        mappings = VTubeMapping.standard
        selectedID = mappings.first?.id
        smoothed = [:]
    }

    func update(_ mapping: VTubeMapping) {
        guard let index = mappings.firstIndex(where: { $0.id == mapping.id }) else { return }
        mappings[index] = mapping
    }

    /// Why a row is not going out, if it is not.
    func problem(with mapping: VTubeMapping) -> String? {
        if let problem = status.parameterProblems[mapping.parameter] { return problem }
        if mapping.isCustom, !VTS.isValidParameterName(mapping.parameter) { return "Names are 4 to 32 letters and digits, with no spaces." }
        if status.isReady, !status.allParameterNames.contains(mapping.parameter) {
            return mapping.isCustom ? "Not created yet: press Create Parameters." : "VTube Studio has no parameter of this name."
        }
        return nil
    }

    // MARK: - Values

    /// Called at the Router's tick with the latest frames.
    func tick(latest: [FrameKind: TimestampedFrame], now: Date = .now) {
        ticks += 1
        guard let session, status.isReady else {
            if !liveValues.isEmpty { liveValues = [:] }
            return
        }
        if ticks % 30 == 0 {
            Task { [weak self] in
                let (sent, error) = (await session.sentCount, await session.lastError)
                self?.sentCount = sent
                self?.lastError = error
            }
        }
        guard isStreaming else {
            if !liveValues.isEmpty { liveValues = [:] }
            return
        }
        var values: [VTSParameterValue] = []
        var live: [UUID: Double] = [:]
        for mapping in mappings where mapping.isEnabled {
            guard let raw = SourceReader.read(mapping.source, latest: latest, now: now, staleInterval: ReceiverModel.staleInterval).number else {
                smoothed[mapping.id] = nil
                continue
            }
            let target = mapping.mapped(raw, mirror: mirror)
            let previous = smoothed[mapping.id] ?? target
            let value = previous + (target - previous) * (1 - min(max(mapping.smoothing, 0), 0.98))
            smoothed[mapping.id] = value
            live[mapping.id] = value
            values.append(VTSParameterValue(id: mapping.parameter, value: value, weight: mapping.weight < 0.999 ? max(mapping.weight, 0) : nil))
        }
        if live != liveValues { liveValues = live }
        guard !values.isEmpty else { return }
        func isFresh(_ kind: FrameKind) -> Bool {
            guard let frame = latest[kind] else { return false }
            return now.timeIntervalSince(frame.receivedAt) < ReceiverModel.staleInterval && frame.decoded.detectionCount > 0
        }
        let found = isFresh(.faces) || isFresh(.faceBoxes) || isFresh(.poses)
        Task { await session.submit(values, faceFound: found) }
    }

    /// A rule sets a parameter: held for a second and a half, so a continuous rule that repeats once a second keeps hold of it.
    func pulse(name: String, value: Double, weight: Double) {
        guard let session else { return }
        let entry = VTSParameterValue(id: name, value: value, weight: weight < 0.999 ? max(weight, 0) : nil)
        Task { await session.submit([entry], faceFound: true, hold: 1.5) }
    }
}
