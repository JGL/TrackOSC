//
//  VTSMessages.swift
//  VTubeCore
//
//  The messages of VTube Studio's public plugin API
//  (github.com/DenchiSoft/VTubeStudio): JSON text frames over a WebSocket,
//  by default at ws://localhost:8001. Every message carries the API's name
//  and version, a request ID that the reply echoes, a message type and a
//  `data` object. A failed request comes back as an `APIError`.
//

import Foundation

public enum VTS {
    public static let apiName = "VTubeStudioPublicAPI"
    public static let apiVersion = "1.0"
    public static let defaultPort = 8001

    /// Error IDs this client acts on (the full list is in VTube Studio's `ErrorID.cs`).
    public enum ErrorID {
        public static let apiAccessDeactivated = 1
        public static let requestRequiresAuthentication = 8
        public static let tokenRequestDenied = 50
        public static let tokenRequestCurrentlyOngoing = 51
        public static let customParamNameInvalid = 350
        public static let customParamValuesInvalid = 351
        public static let customParamAlreadyCreatedByOtherPlugin = 352
        public static let customParamDefaultParamNameNotAllowed = 354
        public static let customParamLimitPerPluginExceeded = 355
        public static let injectDataNoDataProvided = 450
        public static let injectDataValueInvalid = 451
        public static let injectDataWeightInvalid = 452
        public static let injectDataParamNameNotFound = 453
        public static let injectDataParamControlledByOtherPlugin = 454
        public static let injectDataModeUnknown = 455
        public static let eventTypeUnknown = 950
    }

    /// Custom parameter names: letters and digits only, 4 to 32 of them.
    public static func isValidParameterName(_ name: String) -> Bool {
        (4...32).contains(name.unicodeScalars.count) && name.unicodeScalars.allSatisfy { $0.isASCII && (CharacterSet.alphanumerics.contains($0)) }
    }

    /// Values, and a parameter's minimum, maximum and default, must lie within this.
    public static let valueLimit = 1_000_000.0
    public static let customParametersPerPlugin = 100
}

public enum VTSError: Error, LocalizedError, Equatable, Sendable {
    case notConnected
    case closed(String)
    case timedOut(String)
    case badResponse(String)
    case api(id: Int, message: String)

    public var errorDescription: String? {
        switch self {
        case .notConnected: "not connected to VTube Studio"
        case .closed(let why): why.isEmpty ? "the connection to VTube Studio closed" : "the connection to VTube Studio closed: \(why)"
        case .timedOut(let what): "VTube Studio did not answer \(what)"
        case .badResponse(let what): "VTube Studio sent something unexpected: \(what)"
        case .api(let id, let message): "VTube Studio error \(id): \(message)"
        }
    }

    public var apiID: Int? { if case .api(let id, _) = self { return id } else { return nil } }
}

// MARK: - Payloads

public struct VTSEmpty: Codable, Sendable, Equatable { public init() {} }

public struct VTSAPIState: Codable, Sendable, Equatable {
    public var active: Bool
    public var vTubeStudioVersion: String
    public var currentSessionAuthenticated: Bool
    public init(active: Bool, vTubeStudioVersion: String, currentSessionAuthenticated: Bool) {
        self.active = active; self.vTubeStudioVersion = vTubeStudioVersion; self.currentSessionAuthenticated = currentSessionAuthenticated
    }
}

public struct VTSTokenRequest: Codable, Sendable, Equatable {
    public var pluginName: String
    public var pluginDeveloper: String
    public init(pluginName: String, pluginDeveloper: String) { self.pluginName = pluginName; self.pluginDeveloper = pluginDeveloper }
}

public struct VTSTokenResponse: Codable, Sendable, Equatable {
    public var authenticationToken: String
    public init(authenticationToken: String) { self.authenticationToken = authenticationToken }
}

public struct VTSAuthenticationRequest: Codable, Sendable, Equatable {
    public var pluginName: String
    public var pluginDeveloper: String
    public var authenticationToken: String
    public init(pluginName: String, pluginDeveloper: String, authenticationToken: String) {
        self.pluginName = pluginName; self.pluginDeveloper = pluginDeveloper; self.authenticationToken = authenticationToken
    }
}

public struct VTSAuthenticationResponse: Codable, Sendable, Equatable {
    public var authenticated: Bool
    public var reason: String
    public init(authenticated: Bool, reason: String) { self.authenticated = authenticated; self.reason = reason }
}

public struct VTSAPIErrorData: Codable, Sendable, Equatable {
    public var errorID: Int
    public var message: String
    public init(errorID: Int, message: String) { self.errorID = errorID; self.message = message }
}

/// A tracking parameter as VTube Studio lists it.
public struct VTSParameter: Codable, Sendable, Equatable, Identifiable {
    public var name: String
    public var addedBy: String
    public var value: Double
    public var min: Double
    public var max: Double
    public var defaultValue: Double
    public var id: String { name }
    public init(name: String, addedBy: String, value: Double, min: Double, max: Double, defaultValue: Double) {
        self.name = name; self.addedBy = addedBy; self.value = value; self.min = min; self.max = max; self.defaultValue = defaultValue
    }
}

public struct VTSParameterList: Codable, Sendable, Equatable {
    public var modelLoaded: Bool
    public var modelName: String
    public var modelID: String
    public var customParameters: [VTSParameter]
    public var defaultParameters: [VTSParameter]
    public init(modelLoaded: Bool, modelName: String, modelID: String, customParameters: [VTSParameter], defaultParameters: [VTSParameter]) {
        self.modelLoaded = modelLoaded; self.modelName = modelName; self.modelID = modelID
        self.customParameters = customParameters; self.defaultParameters = defaultParameters
    }
}

/// A custom parameter to create. `min` and `max` are the range VTube Studio offers when the parameter is first mapped, not limits.
public struct VTSParameterSpec: Codable, Sendable, Equatable {
    public var parameterName: String
    public var explanation: String
    public var min: Double
    public var max: Double
    public var defaultValue: Double
    public init(parameterName: String, explanation: String, min: Double, max: Double, defaultValue: Double) {
        self.parameterName = parameterName; self.explanation = explanation; self.min = min; self.max = max; self.defaultValue = defaultValue
    }
}

public struct VTSParameterNameResponse: Codable, Sendable, Equatable {
    public var parameterName: String
    public init(parameterName: String) { self.parameterName = parameterName }
}

public struct VTSParameterValue: Codable, Sendable, Equatable {
    public var id: String
    public var value: Double
    /// 0 to 1: how much of the value replaces what face tracking set. Left out, VTube Studio takes it as 1.
    public var weight: Double?
    public init(id: String, value: Double, weight: Double? = nil) { self.id = id; self.value = value; self.weight = weight }
}

public struct VTSInjectRequest: Codable, Sendable, Equatable {
    public var faceFound: Bool
    public var mode: String
    public var parameterValues: [VTSParameterValue]
    public init(faceFound: Bool, mode: String = "set", parameterValues: [VTSParameterValue]) {
        self.faceFound = faceFound; self.mode = mode; self.parameterValues = parameterValues
    }
}

public struct VTSEventSubscriptionRequest: Codable, Sendable, Equatable {
    public var eventName: String
    public var subscribe: Bool
    public var config: VTSEmpty
    public init(eventName: String, subscribe: Bool) { self.eventName = eventName; self.subscribe = subscribe; self.config = VTSEmpty() }
}

public struct VTSEventSubscriptionResponse: Codable, Sendable, Equatable {
    public var subscribedEventCount: Int
    public var subscribedEvents: [String]
    public init(subscribedEventCount: Int, subscribedEvents: [String]) { self.subscribedEventCount = subscribedEventCount; self.subscribedEvents = subscribedEvents }
}

public struct VTSModelLoaded: Codable, Sendable, Equatable {
    public var modelLoaded: Bool
    public var modelName: String
    public var modelID: String
    public init(modelLoaded: Bool, modelName: String, modelID: String) { self.modelLoaded = modelLoaded; self.modelName = modelName; self.modelID = modelID }
}

// MARK: - The envelope

public enum VTSCoding {
    private struct Outgoing<D: Encodable>: Encodable {
        var apiName = VTS.apiName
        var apiVersion = VTS.apiVersion
        var requestID: String
        var messageType: String
        var timestamp: Int64?
        var data: D?
    }

    /// The parts of a message that say what it is.
    public struct Header: Decodable, Sendable, Equatable {
        public var apiName: String?
        public var apiVersion: String?
        public var requestID: String?
        public var messageType: String
    }

    private struct Body<D: Decodable>: Decodable { var data: D }

    /// A message as text. `timestamp` is for replies (VTube Studio stamps its own; it ignores ours).
    public static func encode<D: Encodable>(messageType: String, requestID: String, data: D?, timestamp: Int64? = nil) throws -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let bytes = try encoder.encode(Outgoing(requestID: requestID, messageType: messageType, timestamp: timestamp, data: data))
        return String(decoding: bytes, as: UTF8.self)
    }

    public static func encode(messageType: String, requestID: String) throws -> String {
        try encode(messageType: messageType, requestID: requestID, data: VTSEmpty?.none)
    }

    public static func header(of text: String) throws -> Header {
        do { return try JSONDecoder().decode(Header.self, from: Data(text.utf8)) } catch { throw VTSError.badResponse("not a message") }
    }

    /// The `data` of a message as a given type. Unknown fields are ignored, as the API asks of its clients.
    public static func data<D: Decodable>(of text: String, as type: D.Type = D.self) throws -> D {
        do { return try JSONDecoder().decode(Body<D>.self, from: Data(text.utf8)).data } catch { throw VTSError.badResponse("unreadable \(D.self)") }
    }

    /// The reply's data, or the error it carries.
    public static func reply<D: Decodable>(_ text: String, as type: D.Type = D.self) throws -> D {
        let header = try header(of: text)
        if header.messageType == "APIError" {
            let failure: VTSAPIErrorData = try data(of: text)
            throw VTSError.api(id: failure.errorID, message: failure.message)
        }
        return try data(of: text)
    }
}

/// An array that keeps what it can read: an entry written by a newer version (a trigger, an action or
/// a source this one does not know) is skipped and counted, instead of costing the whole file.
public struct LossyArray<Element: Decodable>: Decodable {
    public var elements: [Element] = []
    public var skipped = 0

    private struct Anything: Decodable { init(from decoder: any Decoder) throws {} }

    public init(from decoder: any Decoder) throws {
        var container = try decoder.unkeyedContainer()
        while !container.isAtEnd {
            do {
                elements.append(try container.decode(Element.self))
            } catch {
                // Step over the entry that would not decode.
                _ = try? container.decode(Anything.self)
                skipped += 1
            }
        }
    }

    /// Decode a JSON array, entry by entry.
    public static func decode(_ data: Data) throws -> LossyArray<Element> {
        try JSONDecoder().decode(LossyArray<Element>.self, from: data)
    }
}

extension LossyArray: Sendable where Element: Sendable {}
