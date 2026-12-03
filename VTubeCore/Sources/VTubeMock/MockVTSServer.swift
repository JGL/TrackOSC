//
//  MockVTSServer.swift
//  VTubeMock
//
//  A stand-in for VTube Studio's plugin API on a local WebSocket: tokens
//  (allowed, refused or left waiting), authentication, the parameter list,
//  creating custom parameters with the real limits, injecting values
//  (which fall back to their defaults a second after the last message, as
//  in VTube Studio) and the model-loaded event. It answers what TrackOSC
//  Router asks and no more.
//

import Foundation
import Network
import VTubeCore

public final class MockVTSServer: @unchecked Sendable {
    public enum TokenPolicy: Sendable, Equatable {
        case allow
        case deny
        /// Leave the pop-up showing until `answerTokenRequests(allow:)`.
        case wait
    }

    private let queue = DispatchQueue(label: "vts-mock")
    private var listener: NWListener?
    private var connections: [ObjectIdentifier: Peer] = [:]

    /// One connected plugin. Touched only on `queue`.
    private final class Peer: @unchecked Sendable {
        let connection: NWConnection
        var plugin: String?            // set once authenticated
        var subscribedToModel = false
        init(_ connection: NWConnection) { self.connection = connection }
    }

    private struct Custom { var spec: VTSParameterSpec; var addedBy: String }
    private struct Injected { var value: Double; var at: Date; var by: String }
    private struct WaitingToken { var peer: Peer; var requestID: String; var name: String; var developer: String }

    // State, touched only on `queue`.
    private var policy = TokenPolicy.allow
    private var tokens: [String: String] = [:]          // token → plugin name
    private var waiting: [WaitingToken] = []
    private var customs: [String: Custom] = [:]
    private var injected: [String: Injected] = [:]
    private var model = VTSModelLoaded(modelLoaded: true, modelName: "Mock Model", modelID: "0123456789abcdef0123456789abcdef")
    private var counts: [String: Int] = [:]
    private var lastInject: [VTSParameterValue] = []
    private var delays: [String: TimeInterval] = [:]
    private var log: (@Sendable (String) -> Void)?

    /// The tracking parameters this mock says VTube Studio has of its own.
    public static let defaultParameters: [VTSParameter] = [
        ("FacePositionX", -15, 15), ("FacePositionY", -15, 15), ("FacePositionZ", -10, 10),
        ("FaceAngleX", -30, 30), ("FaceAngleY", -30, 30), ("FaceAngleZ", -30, 30),
        ("MouthSmile", 0, 1), ("MouthOpen", 0, 1), ("Brows", 0, 1),
        ("EyeOpenLeft", 0, 1), ("EyeOpenRight", 0, 1), ("EyeLeftX", -1, 1), ("EyeLeftY", -1, 1),
    ].map { VTSParameter(name: $0.0, addedBy: "VTube Studio", value: 0, min: Double($0.1), max: Double($0.2), defaultValue: 0) }

    public init() {}

    // MARK: - Running

    /// Start listening. Port 0 picks a free one; the port in use is returned.
    @discardableResult
    public func start(port: UInt16 = 0) throws -> UInt16 {
        let parameters = NWParameters.tcp
        parameters.allowLocalEndpointReuse = true
        parameters.requiredLocalEndpoint = .hostPort(host: .ipv4(.loopback), port: NWEndpoint.Port(rawValue: port) ?? .any)
        let options = NWProtocolWebSocket.Options()
        options.autoReplyPing = true
        parameters.defaultProtocolStack.applicationProtocols.insert(options, at: 0)
        let listener = try NWListener(using: parameters)
        let ready = DispatchSemaphore(value: 0)
        final class Outcome: @unchecked Sendable { var error: NWError? }
        let outcome = Outcome()
        listener.stateUpdateHandler = { state in
            switch state {
            case .ready: ready.signal()
            case .failed(let error): outcome.error = error; ready.signal()
            default: break
            }
        }
        listener.newConnectionHandler = { [weak self] connection in self?.accept(connection) }
        listener.start(queue: queue)
        self.listener = listener
        _ = ready.wait(timeout: .now() + 5)
        if let error = outcome.error { throw error }
        guard let assigned = listener.port?.rawValue else { throw VTSError.notConnected }
        return assigned
    }

    public func stop() {
        queue.sync {
            listener?.cancel()
            listener = nil
            for peer in connections.values { peer.connection.cancel() }
            connections.removeAll()
        }
    }

    /// Drop every connection, as if VTube Studio had quit (the listener stays up).
    public func dropConnections() {
        queue.sync {
            for peer in connections.values { peer.connection.cancel() }
            connections.removeAll()
            waiting.removeAll()
        }
    }

    // MARK: - Controls for tests and the command line

    public func setTokenPolicy(_ policy: TokenPolicy) { queue.sync { self.policy = policy } }
    public func setLog(_ log: (@Sendable (String) -> Void)?) { queue.sync { self.log = log } }
    /// Answer a request type late (to put replies out of order).
    public func setDelay(_ seconds: TimeInterval, for messageType: String) { queue.sync { delays[messageType] = seconds } }

    /// Answer the token requests that are waiting on the user.
    public func answerTokenRequests(allow: Bool) {
        queue.sync {
            let pending = waiting
            waiting.removeAll()
            for request in pending { answerToken(request, allow: allow) }
        }
    }

    public var waitingTokenRequests: Int { queue.sync { waiting.count } }

    /// Take a plugin's permission away, as the user can in VTube Studio: its tokens stop working and its custom parameters go.
    public func revoke(plugin: String) {
        queue.sync {
            tokens = tokens.filter { $0.value != plugin }
            customs = customs.filter { $0.value.addedBy != plugin }
            for peer in connections.values where peer.plugin == plugin { peer.plugin = nil }
        }
    }

    public func loadModel(name: String?) {
        queue.sync {
            model = VTSModelLoaded(modelLoaded: name != nil, modelName: name ?? "", modelID: name == nil ? "" : "fedcba9876543210fedcba9876543210")
            for peer in connections.values where peer.subscribedToModel {
                send(peer, type: "ModelLoadedEvent", id: UUID().uuidString, data: model)
            }
        }
    }

    /// Add a custom parameter as if another plugin had made it.
    public func addForeignParameter(_ name: String, plugin: String = "Another Plugin") {
        queue.sync { customs[name] = Custom(spec: VTSParameterSpec(parameterName: name, explanation: "", min: 0, max: 1, defaultValue: 0), addedBy: plugin) }
    }

    /// As if VTube Studio had been quit and another copy started that knows none of the plugins:
    /// every connection drops, and tokens and custom parameters are gone.
    public func forgetEverything() {
        queue.sync {
            for peer in connections.values { peer.connection.cancel() }
            connections.removeAll()
            waiting.removeAll()
            tokens.removeAll()
            customs.removeAll()
            injected.removeAll()
        }
    }

    /// Delete a custom parameter behind the plugins' backs (as the user can in VTube Studio).
    public func removeParameter(_ name: String) {
        queue.sync { customs[name] = nil; injected[name] = nil }
    }

    public func count(of messageType: String) -> Int { queue.sync { counts[messageType] ?? 0 } }
    public var customParameterNames: [String] { queue.sync { customs.keys.sorted() } }
    public var lastInjection: [VTSParameterValue] { queue.sync { lastInject } }
    public var connectionCount: Int { queue.sync { connections.count } }

    /// A parameter's value now: what was last injected, or its default once a second has passed without a message.
    public func value(of name: String, now: Date = .now) -> Double? {
        queue.sync { currentValue(name, now: now) }
    }

    private func currentValue(_ name: String, now: Date) -> Double? {
        let fallback = customs[name]?.spec.defaultValue ?? Self.defaultParameters.first { $0.name == name }?.defaultValue
        guard let fallback else { return nil }
        if let live = injected[name], now.timeIntervalSince(live.at) <= 1 { return live.value }
        return fallback
    }

    // MARK: - Connections

    private func accept(_ connection: NWConnection) {
        let peer = Peer(connection)
        connections[ObjectIdentifier(peer)] = peer
        connection.stateUpdateHandler = { [weak self, weak peer] state in
            guard let self, let peer else { return }
            switch state {
            case .failed, .cancelled:
                self.connections[ObjectIdentifier(peer)] = nil
                self.waiting.removeAll { $0.peer === peer }
            default: break
            }
        }
        connection.start(queue: queue)
        receive(peer)
    }

    private func receive(_ peer: Peer) {
        peer.connection.receiveMessage { [weak self, weak peer] data, context, _, error in
            guard let self, let peer else { return }
            if error != nil { peer.connection.cancel(); return }
            let metadata = context?.protocolMetadata(definition: NWProtocolWebSocket.definition) as? NWProtocolWebSocket.Metadata
            if metadata?.opcode == .close { peer.connection.cancel(); return }
            if let data, !data.isEmpty, metadata?.opcode == .text || metadata?.opcode == .binary {
                self.handle(String(decoding: data, as: UTF8.self), from: peer)
            }
            self.receive(peer)
        }
    }

    private func send<D: Encodable>(_ peer: Peer, type: String, id: String, data: D) {
        guard let text = try? VTSCoding.encode(messageType: type, requestID: id, data: data, timestamp: Int64(Date().timeIntervalSince1970 * 1000)) else { return }
        let deliver: @Sendable () -> Void = {
            let metadata = NWProtocolWebSocket.Metadata(opcode: .text)
            let context = NWConnection.ContentContext(identifier: "text", metadata: [metadata])
            peer.connection.send(content: Data(text.utf8), contentContext: context, isComplete: true, completion: .contentProcessed { _ in })
        }
        let requestType = type.replacingOccurrences(of: "Response", with: "Request")
        if let delay = delays[requestType], delay > 0 {
            queue.asyncAfter(deadline: .now() + delay, execute: deliver)
        } else {
            deliver()
        }
    }

    private func fail(_ peer: Peer, id: String, _ errorID: Int, _ message: String) {
        send(peer, type: "APIError", id: id, data: VTSAPIErrorData(errorID: errorID, message: message))
    }

    private func answerToken(_ request: WaitingToken, allow: Bool) {
        if allow {
            let token = UUID().uuidString.replacingOccurrences(of: "-", with: "") + UUID().uuidString.replacingOccurrences(of: "-", with: "").prefix(32)
            tokens[String(token)] = request.name
            send(request.peer, type: "AuthenticationTokenResponse", id: request.requestID, data: VTSTokenResponse(authenticationToken: String(token)))
        } else {
            fail(request.peer, id: request.requestID, VTS.ErrorID.tokenRequestDenied, "User has denied API access for your plugin.")
        }
    }

    // MARK: - Requests

    private func handle(_ text: String, from peer: Peer) {
        guard let header = try? VTSCoding.header(of: text) else {
            fail(peer, id: "", 2, "JSON invalid.")
            return
        }
        let id = header.requestID ?? UUID().uuidString
        guard header.apiName == VTS.apiName else { fail(peer, id: id, 3, "API name invalid."); return }
        guard header.apiVersion == VTS.apiVersion else { fail(peer, id: id, 4, "API version invalid."); return }
        guard (1...64).contains(id.count), id.allSatisfy(\.isASCII) else { fail(peer, id: "", 5, "Request ID invalid."); return }
        counts[header.messageType, default: 0] += 1
        log?(header.messageType)

        switch header.messageType {
        case "APIStateRequest":
            send(peer, type: "APIStateResponse", id: id, data: VTSAPIState(active: true, vTubeStudioVersion: "1.32.0 (mock)", currentSessionAuthenticated: peer.plugin != nil))

        case "AuthenticationTokenRequest":
            guard let request: VTSTokenRequest = try? VTSCoding.data(of: text) else { fail(peer, id: id, 52, "Plugin name missing."); return }
            guard (3...32).contains(request.pluginName.count) else { fail(peer, id: id, 52, "Plugin name must be 3 to 32 characters."); return }
            guard (3...32).contains(request.pluginDeveloper.count) else { fail(peer, id: id, 53, "Developer name must be 3 to 32 characters."); return }
            guard !waiting.contains(where: { $0.peer === peer }) else { fail(peer, id: id, VTS.ErrorID.tokenRequestCurrentlyOngoing, "A token request is already showing."); return }
            let asked = WaitingToken(peer: peer, requestID: id, name: request.pluginName, developer: request.pluginDeveloper)
            switch policy {
            case .allow: answerToken(asked, allow: true)
            case .deny: answerToken(asked, allow: false)
            case .wait: waiting.append(asked)
            }

        case "AuthenticationRequest":
            guard let request: VTSAuthenticationRequest = try? VTSCoding.data(of: text) else { fail(peer, id: id, 100, "Authentication token missing."); return }
            if tokens[request.authenticationToken] == request.pluginName {
                peer.plugin = request.pluginName
                send(peer, type: "AuthenticationResponse", id: id, data: VTSAuthenticationResponse(authenticated: true, reason: "Token valid. The plugin is authenticated for the duration of this session."))
            } else {
                peer.plugin = nil
                send(peer, type: "AuthenticationResponse", id: id, data: VTSAuthenticationResponse(authenticated: false, reason: "Token invalid or revoked."))
            }

        default:
            guard let plugin = peer.plugin else {
                fail(peer, id: id, VTS.ErrorID.requestRequiresAuthentication, "This request requires authentication.")
                return
            }
            handleAuthenticated(header.messageType, text: text, id: id, peer: peer, plugin: plugin)
        }
    }

    private func handleAuthenticated(_ type: String, text: String, id: String, peer: Peer, plugin: String) {
        let now = Date()
        switch type {
        case "InputParameterListRequest":
            let custom = customs.values.sorted { $0.spec.parameterName < $1.spec.parameterName }.map {
                VTSParameter(name: $0.spec.parameterName, addedBy: $0.addedBy, value: currentValue($0.spec.parameterName, now: now) ?? 0,
                             min: $0.spec.min, max: $0.spec.max, defaultValue: $0.spec.defaultValue)
            }
            let defaults = Self.defaultParameters.map { parameter -> VTSParameter in
                var copy = parameter
                copy.value = currentValue(parameter.name, now: now) ?? 0
                return copy
            }
            send(peer, type: "InputParameterListResponse", id: id,
                 data: VTSParameterList(modelLoaded: model.modelLoaded, modelName: model.modelName, modelID: model.modelID, customParameters: custom, defaultParameters: defaults))

        case "ParameterCreationRequest":
            guard let spec: VTSParameterSpec = try? VTSCoding.data(of: text), VTS.isValidParameterName(spec.parameterName) else {
                fail(peer, id: id, VTS.ErrorID.customParamNameInvalid, "Parameter names are 4 to 32 alphanumeric characters.")
                return
            }
            guard [spec.min, spec.max, spec.defaultValue].allSatisfy({ $0.isFinite && abs($0) <= VTS.valueLimit }) else {
                fail(peer, id: id, VTS.ErrorID.customParamValuesInvalid, "Values must be between -1000000 and 1000000.")
                return
            }
            guard !Self.defaultParameters.contains(where: { $0.name == spec.parameterName }) else {
                fail(peer, id: id, VTS.ErrorID.customParamDefaultParamNameNotAllowed, "That is the name of a default parameter.")
                return
            }
            if let existing = customs[spec.parameterName], existing.addedBy != plugin {
                fail(peer, id: id, VTS.ErrorID.customParamAlreadyCreatedByOtherPlugin, "Parameter already created by \(existing.addedBy).")
                return
            }
            if customs[spec.parameterName] == nil, customs.values.filter({ $0.addedBy == plugin }).count >= VTS.customParametersPerPlugin {
                fail(peer, id: id, VTS.ErrorID.customParamLimitPerPluginExceeded, "A plugin can create 100 custom parameters.")
                return
            }
            customs[spec.parameterName] = Custom(spec: spec, addedBy: plugin)
            send(peer, type: "ParameterCreationResponse", id: id, data: VTSParameterNameResponse(parameterName: spec.parameterName))

        case "ParameterDeletionRequest":
            guard let request: VTSParameterNameResponse = try? VTSCoding.data(of: text) else { fail(peer, id: id, 400, "Name invalid."); return }
            guard !Self.defaultParameters.contains(where: { $0.name == request.parameterName }) else { fail(peer, id: id, 403, "Default parameters cannot be deleted."); return }
            guard let existing = customs[request.parameterName] else { fail(peer, id: id, 401, "No such parameter."); return }
            guard existing.addedBy == plugin else { fail(peer, id: id, 402, "Created by another plugin."); return }
            customs[request.parameterName] = nil
            injected[request.parameterName] = nil
            send(peer, type: "ParameterDeletionResponse", id: id, data: request)

        case "InjectParameterDataRequest":
            guard let request: VTSInjectRequest = try? VTSCoding.data(of: text), !request.parameterValues.isEmpty else {
                fail(peer, id: id, VTS.ErrorID.injectDataNoDataProvided, "No data provided.")
                return
            }
            guard request.mode == "set" || request.mode == "add" else { fail(peer, id: id, VTS.ErrorID.injectDataModeUnknown, "Mode must be set or add."); return }
            for value in request.parameterValues {
                guard value.value.isFinite, abs(value.value) <= VTS.valueLimit else { fail(peer, id: id, VTS.ErrorID.injectDataValueInvalid, "Value out of range for \(value.id)."); return }
                if let weight = value.weight, !(0...1).contains(weight) { fail(peer, id: id, VTS.ErrorID.injectDataWeightInvalid, "Weight must be 0 to 1."); return }
                guard currentValue(value.id, now: now) != nil else { fail(peer, id: id, VTS.ErrorID.injectDataParamNameNotFound, "Parameter \(value.id) not found."); return }
                if request.mode == "set", let holder = injected[value.id], holder.by != plugin, now.timeIntervalSince(holder.at) <= 1 {
                    fail(peer, id: id, VTS.ErrorID.injectDataParamControlledByOtherPlugin, "\(value.id) is controlled by \(holder.by).")
                    return
                }
            }
            for value in request.parameterValues {
                let base = request.mode == "add" ? (currentValue(value.id, now: now) ?? 0) : 0
                injected[value.id] = Injected(value: base + value.value, at: now, by: plugin)
            }
            lastInject = request.parameterValues
            send(peer, type: "InjectParameterDataResponse", id: id, data: VTSEmpty())

        case "EventSubscriptionRequest":
            guard let request: VTSEventSubscriptionRequest = try? VTSCoding.data(of: text) else { fail(peer, id: id, VTS.ErrorID.eventTypeUnknown, "Unknown event."); return }
            guard request.eventName == "ModelLoadedEvent" || (request.eventName.isEmpty && !request.subscribe) else {
                fail(peer, id: id, VTS.ErrorID.eventTypeUnknown, "Unknown event type \(request.eventName).")
                return
            }
            peer.subscribedToModel = request.subscribe && !request.eventName.isEmpty
            send(peer, type: "EventSubscriptionResponse", id: id,
                 data: VTSEventSubscriptionResponse(subscribedEventCount: peer.subscribedToModel ? 1 : 0, subscribedEvents: peer.subscribedToModel ? ["ModelLoadedEvent"] : []))

        default:
            fail(peer, id: id, 7, "Request type unknown: \(type).")
        }
    }
}
