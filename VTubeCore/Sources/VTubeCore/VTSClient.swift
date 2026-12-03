//
//  VTSClient.swift
//  VTubeCore
//
//  One WebSocket connection to VTube Studio: requests go out with an ID
//  and each waits for the reply carrying the same ID, whatever order the
//  replies come in; anything unasked for (an event) goes to `events`.
//

import Foundation

public actor VTSClient {
    public enum Event: Sendable, Equatable {
        case modelLoaded(VTSModelLoaded)
        /// The connection is gone (with the reason, if there was one).
        case closed(String)
    }

    public nonisolated let events: AsyncStream<Event>
    private let eventContinuation: AsyncStream<Event>.Continuation

    private let url: URL
    private var session: URLSession?
    private var task: URLSessionWebSocketTask?
    private var receiveTask: Task<Void, Never>?
    private var pending: [String: CheckedContinuation<String, any Error>] = [:]
    private var counter = 0
    private var isClosed = false

    public init(url: URL) {
        self.url = url
        (events, eventContinuation) = AsyncStream<Event>.makeStream(bufferingPolicy: .bufferingNewest(32))
    }

    public static func url(host: String, port: Int) -> URL? {
        let trimmed = host.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, (1...65535).contains(port) else { return nil }
        return URL(string: "ws://\(trimmed.contains(":") && !trimmed.hasPrefix("[") ? "[\(trimmed)]" : trimmed):\(port)")
    }

    /// Open the socket and make sure VTube Studio's API answers.
    @discardableResult
    public func connect(timeout: Duration = .seconds(4)) async throws -> VTSAPIState {
        guard task == nil else { throw VTSError.badResponse("already connected") }
        let configuration = URLSessionConfiguration.ephemeral
        configuration.waitsForConnectivity = false
        let session = URLSession(configuration: configuration)
        let task = session.webSocketTask(with: url)
        task.maximumMessageSize = 4 << 20
        self.session = session
        self.task = task
        task.resume()
        receiveTask = Task { [weak self] in
            while true {
                do {
                    let message = try await task.receive()
                    switch message {
                    case .string(let text): await self?.handle(text)
                    case .data(let data): await self?.handle(String(decoding: data, as: UTF8.self))
                    @unknown default: break
                    }
                } catch {
                    await self?.finish((error as NSError).localizedDescription)
                    return
                }
                if self == nil { return }
            }
        }
        return try await apiState(timeout: timeout)
    }

    public func close() {
        finish("")
    }

    private func finish(_ reason: String) {
        guard !isClosed else { return }
        isClosed = true
        task?.cancel(with: .goingAway, reason: nil)
        session?.invalidateAndCancel()
        receiveTask?.cancel()
        let waiting = pending
        pending.removeAll()
        for continuation in waiting.values { continuation.resume(throwing: VTSError.closed(reason)) }
        eventContinuation.yield(.closed(reason))
        eventContinuation.finish()
    }

    private func handle(_ text: String) {
        guard let header = try? VTSCoding.header(of: text) else { return }
        if let id = header.requestID, let continuation = pending.removeValue(forKey: id) {
            continuation.resume(returning: text)
        } else if header.messageType == "ModelLoadedEvent", let event: VTSModelLoaded = try? VTSCoding.data(of: text) {
            eventContinuation.yield(.modelLoaded(event))
        }
    }

    private func fail(_ id: String, with error: any Error) {
        pending.removeValue(forKey: id)?.resume(throwing: error)
    }

    /// Send a request and wait for its reply. `timeout` nil waits for as long as the connection lasts.
    public func request<Request: Encodable & Sendable, Response: Decodable & Sendable>(
        _ messageType: String, _ data: Request?, as type: Response.Type = Response.self, timeout: Duration? = .seconds(5)
    ) async throws -> Response {
        guard let task, !isClosed else { throw VTSError.notConnected }
        counter += 1
        let id = "TrackOSC\(counter)"
        let text = try VTSCoding.encode(messageType: messageType, requestID: id, data: data)
        let reply: String = try await withCheckedThrowingContinuation { continuation in
            pending[id] = continuation
            Task { [weak self] in
                do { try await task.send(.string(text)) } catch { await self?.fail(id, with: VTSError.closed((error as NSError).localizedDescription)) }
            }
            if let timeout {
                Task { [weak self] in
                    try? await Task.sleep(for: timeout)
                    await self?.fail(id, with: VTSError.timedOut(messageType))
                }
            }
        }
        return try VTSCoding.reply(reply)
    }

    // MARK: - The requests this app makes

    public func apiState(timeout: Duration = .seconds(5)) async throws -> VTSAPIState {
        try await request("APIStateRequest", VTSEmpty?.none, timeout: timeout)
    }

    /// Ask the user, in VTube Studio, to allow this plugin. Waits for their answer; a refusal throws `api(id: 50, …)`.
    public func requestToken(pluginName: String, pluginDeveloper: String) async throws -> String {
        let response: VTSTokenResponse = try await request("AuthenticationTokenRequest", VTSTokenRequest(pluginName: pluginName, pluginDeveloper: pluginDeveloper), timeout: nil)
        return response.authenticationToken
    }

    public func authenticate(pluginName: String, pluginDeveloper: String, token: String) async throws -> VTSAuthenticationResponse {
        try await request("AuthenticationRequest", VTSAuthenticationRequest(pluginName: pluginName, pluginDeveloper: pluginDeveloper, authenticationToken: token))
    }

    public func parameters() async throws -> VTSParameterList {
        try await request("InputParameterListRequest", VTSEmpty?.none)
    }

    public func createParameter(_ spec: VTSParameterSpec) async throws {
        let _: VTSParameterNameResponse = try await request("ParameterCreationRequest", spec)
    }

    public func deleteParameter(_ name: String) async throws {
        let _: VTSParameterNameResponse = try await request("ParameterDeletionRequest", VTSParameterNameResponse(parameterName: name))
    }

    public func inject(_ values: [VTSParameterValue], faceFound: Bool, mode: String = "set") async throws {
        let _: VTSEmpty = try await request("InjectParameterDataRequest", VTSInjectRequest(faceFound: faceFound, mode: mode, parameterValues: values), timeout: .seconds(2))
    }

    @discardableResult
    public func subscribeToModelLoaded() async throws -> VTSEventSubscriptionResponse {
        try await request("EventSubscriptionRequest", VTSEventSubscriptionRequest(eventName: "ModelLoadedEvent", subscribe: true))
    }
}
