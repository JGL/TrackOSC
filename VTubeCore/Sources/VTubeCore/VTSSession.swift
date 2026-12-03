//
//  VTSSession.swift
//  VTubeCore
//
//  Staying connected to VTube Studio: connect, authenticate with the saved
//  token or ask the user for one, list the parameters, create the custom
//  ones that are missing, then stream values; reconnect with a growing
//  wait when the connection drops. It asks the user for permission only
//  when it has been told it may: a refusal or a revoked token leaves it
//  "denied" until `authorise()` is called, so VTube Studio never fills
//  with pop-ups.
//

import Foundation

/// Where the access token is kept between runs.
public protocol VTSTokenStore: Sendable {
    func load() -> String?
    func save(_ token: String?)
}

/// A token kept in memory only (for tests).
public final class VTSMemoryTokenStore: VTSTokenStore, @unchecked Sendable {
    private let lock = NSLock()
    private var token: String?
    public init(_ token: String? = nil) { self.token = token }
    public func load() -> String? { lock.withLock { token } }
    public func save(_ token: String?) { lock.withLock { self.token = token } }
}

public struct VTSStatus: Sendable, Equatable {
    public enum Phase: Sendable, Equatable {
        case off
        case connecting
        /// The request to allow this plugin is showing in VTube Studio.
        case waitingForApproval
        case ready
        /// Not allowed (never asked, refused or revoked): `authorise()` asks again.
        case denied(String)
        /// Not reachable; trying again in this many seconds.
        case retrying(String, seconds: Int)
    }

    public var phase = Phase.off
    public var version = ""
    public var modelLoaded = false
    public var modelName = ""
    public var customParameters: [VTSParameter] = []
    public var defaultParameters: [VTSParameter] = []
    /// Names from the wanted list that could not be created, with why.
    public var parameterProblems: [String: String] = [:]

    public init() {}

    public var isReady: Bool { phase == .ready }
    public var allParameterNames: Set<String> { Set(customParameters.map(\.name) + defaultParameters.map(\.name)) }
}

public actor VTSSession {
    public static let pluginName = "TrackOSC Router"
    public static let pluginDeveloper = "Joel Gethin Lewis"

    public nonisolated let statuses: AsyncStream<VTSStatus>
    private let statusContinuation: AsyncStream<VTSStatus>.Continuation

    private let url: URL
    private let tokens: any VTSTokenStore
    private let pluginName: String
    private let pluginDeveloper: String
    /// Seconds to wait before the first and the latest retries.
    private let backoffRange: ClosedRange<Double>

    private var status = VTSStatus()
    private var client: VTSClient?
    private var runTask: Task<Void, Never>?
    private var mayAsk = false
    private var wanted: [VTSParameterSpec] = []
    private var sender = VTSSender()
    private var isSending = false
    private var pendingDenial: String?
    private var lastEnsure = -Double.infinity
    public private(set) var sentCount = 0
    public private(set) var lastError: String?

    public init(url: URL, tokens: any VTSTokenStore, pluginName: String = VTSSession.pluginName, pluginDeveloper: String = VTSSession.pluginDeveloper,
                backoff: ClosedRange<Double> = 1...15) {
        self.url = url
        self.tokens = tokens
        self.pluginName = pluginName
        self.pluginDeveloper = pluginDeveloper
        self.backoffRange = backoff
        (statuses, statusContinuation) = AsyncStream<VTSStatus>.makeStream(bufferingPolicy: .bufferingNewest(16))
    }

    public var current: VTSStatus { status }

    /// The custom parameters that should exist. Missing ones are created once connected.
    public func setWanted(_ specs: [VTSParameterSpec]) async {
        wanted = specs
        if status.isReady { await ensureParameters() }
    }

    /// Start connecting and keep connected. With `mayAsk` the user may be asked, once, to allow the plugin.
    public func start(mayAsk: Bool) {
        if mayAsk { self.mayAsk = true }
        guard runTask == nil else { return }
        runTask = Task { [weak self] in await self?.run() }
    }

    public func stop() async {
        runTask?.cancel()
        runTask = nil
        await client?.close()
        client = nil
        sender.forgetAll()
        update { $0 = VTSStatus() }
    }

    /// The user wants to be asked (again) to allow the plugin.
    public func authorise() {
        mayAsk = true
    }

    private func update(_ change: (inout VTSStatus) -> Void) {
        var next = status
        change(&next)
        guard next != status else { return }
        status = next
        statusContinuation.yield(next)
    }

    // MARK: - The loop

    private func run() async {
        var wait = backoffRange.lowerBound
        while !Task.isCancelled {
            do {
                update { $0.phase = .connecting }
                let client = VTSClient(url: url)
                self.client = client
                let api = try await client.connect()
                update { $0.version = api.vTubeStudioVersion }

                if let reason = pendingDenial {
                    pendingDenial = nil
                    try await waitForPermission(reason, closing: client)
                    continue
                }
                var token = tokens.load()
                if token == nil {
                    guard mayAsk else {
                        try await waitForPermission("VTube Studio has not been asked to allow TrackOSC Router yet.", closing: client)
                        continue
                    }
                    mayAsk = false
                    update { $0.phase = .waitingForApproval }
                    do {
                        token = try await client.requestToken(pluginName: pluginName, pluginDeveloper: pluginDeveloper)
                        tokens.save(token)
                    } catch let error as VTSError where error.apiID == VTS.ErrorID.tokenRequestDenied {
                        try await waitForPermission("The request was refused in VTube Studio.", closing: client)
                        continue
                    }
                }
                let answer = try await client.authenticate(pluginName: pluginName, pluginDeveloper: pluginDeveloper, token: token ?? "")
                guard answer.authenticated else {
                    // The saved token is no longer good: the user revoked it in VTube Studio.
                    tokens.save(nil)
                    try await waitForPermission("VTube Studio no longer accepts the saved permission (it was revoked there).", closing: client)
                    continue
                }
                try await client.subscribeToModelLoaded()
                try await refreshParameters(client)
                await ensureParameters()
                update { $0.phase = .ready }
                lastError = nil
                wait = backoffRange.lowerBound

                var reason = ""
                for await event in client.events {
                    switch event {
                    case .modelLoaded(let model):
                        update { $0.modelLoaded = model.modelLoaded; $0.modelName = model.modelLoaded ? model.modelName : "" }
                    case .closed(let why):
                        reason = why
                    }
                }
                try Task.checkCancellation()
                if pendingDenial != nil { continue }
                throw VTSError.closed(reason)
            } catch is CancellationError {
                break
            } catch {
                await client?.close()
                client = nil
                if Task.isCancelled { break }
                let message = (error as? VTSError)?.errorDescription ?? error.localizedDescription
                lastError = message
                let seconds = Int(wait.rounded(.up))
                update { $0.phase = .retrying(message, seconds: seconds); $0.customParameters = []; $0.defaultParameters = [] }
                try? await Task.sleep(for: .seconds(wait))
                wait = min(wait * 2, backoffRange.upperBound)
            }
        }
    }

    /// Sit in the denied state, disconnected, until `authorise()` says the user may be asked.
    private func waitForPermission(_ reason: String, closing client: VTSClient) async throws {
        await client.close()
        self.client = nil
        mayAsk = false
        sender.forgetAll()
        update { $0.phase = .denied(reason); $0.customParameters = []; $0.defaultParameters = [] }
        while !mayAsk {
            try await Task.sleep(for: .milliseconds(100))
        }
    }

    // MARK: - Parameters

    private func refreshParameters(_ client: VTSClient) async throws {
        let list = try await client.parameters()
        update {
            $0.modelLoaded = list.modelLoaded
            $0.modelName = list.modelLoaded ? list.modelName : ""
            $0.customParameters = list.customParameters
            $0.defaultParameters = list.defaultParameters
        }
    }

    /// Ask VTube Studio for its parameters again (the user may have loaded another model or plugin).
    public func refresh() async {
        guard let client, status.isReady else { return }
        try? await refreshParameters(client)
    }

    /// Create the wanted custom parameters that VTube Studio does not have under any owner (one of its own,
    /// or another plugin's, of the same name is simply used). Safe to call at any time.
    public func ensureParameters() async {
        guard let client else { return }
        var problems: [String: String] = [:]
        let existing = status.allParameterNames
        var created = false
        for spec in wanted where !existing.contains(spec.parameterName) {
            guard VTS.isValidParameterName(spec.parameterName) else {
                problems[spec.parameterName] = "Names are 4 to 32 letters and digits, with no spaces."
                continue
            }
            do {
                try await client.createParameter(spec)
                created = true
            } catch let error as VTSError {
                problems[spec.parameterName] = error.errorDescription ?? "could not be created"
                if case .api = error { continue }
                break   // the connection has gone; the loop will reconnect
            } catch {
                break
            }
        }
        if created { try? await refreshParameters(client) }
        update { $0.parameterProblems = problems }
    }

    // MARK: - Values

    /// Hand over the latest values. They go out at most thirty times a second, all together; a value not set
    /// again within `hold` seconds (half a second unless said) is dropped and VTube Studio lets the parameter rest.
    public func submit(_ values: [VTSParameterValue], faceFound: Bool, now: TimeInterval = ProcessInfo.processInfo.systemUptime, hold: TimeInterval? = nil) async {
        guard status.isReady, let client else { return }
        // Only parameters VTube Studio has: one unknown name would have the whole message refused.
        let known = status.allParameterNames
        sender.set(values.filter { known.contains($0.id) }, now: now, hold: hold)
        guard !isSending, let message = sender.due(now: now) else { return }
        isSending = true
        defer { isSending = false }
        do {
            try await client.inject(message, faceFound: faceFound)
            sentCount += 1
        } catch let error as VTSError {
            lastError = error.errorDescription
            switch error.apiID {
            case VTS.ErrorID.requestRequiresAuthentication:
                // Access was taken away while connected.
                tokens.save(nil)
                pendingDenial = "Permission was revoked in VTube Studio."
                await client.close()
            case VTS.ErrorID.injectDataParamNameNotFound:
                // A parameter has gone since it was listed (deleted in VTube Studio): list them again and
                // recreate ours, but not on every frame.
                if now - lastEnsure > 5 {
                    lastEnsure = now
                    try? await refreshParameters(client)
                    await ensureParameters()
                    for value in message where !status.allParameterNames.contains(value.id) { sender.forget(value.id) }
                }
            default:
                break
            }
        } catch {
            lastError = error.localizedDescription
        }
    }
}
