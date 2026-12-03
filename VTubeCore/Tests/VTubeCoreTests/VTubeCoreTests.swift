//
//  VTubeCoreTests.swift
//  VTubeCoreTests
//
//  The client and the session against the mock VTube Studio on a local
//  socket, and the pure parts (messages, the send scheduler, the lossy
//  array) on their own.
//

import Foundation
import Testing
@testable import VTubeCore
import VTubeMock

/// A mock server on a free port, stopped when the test lets go of it.
final class Mock: Sendable {
    let server = MockVTSServer()
    let url: URL
    init(policy: MockVTSServer.TokenPolicy = .allow) throws {
        server.setTokenPolicy(policy)
        let port = try server.start()
        url = URL(string: "ws://127.0.0.1:\(port)")!
    }
    deinit { server.stop() }
}

/// Wait until something is true (or give up after `seconds`).
func eventually(_ seconds: Double = 5, _ condition: () async -> Bool) async -> Bool {
    let deadline = Date().addingTimeInterval(seconds)
    while Date() < deadline {
        if await condition() { return true }
        try? await Task.sleep(for: .milliseconds(20))
    }
    return await condition()
}

let testSpecs = [
    VTSParameterSpec(parameterName: "TrackOSCNoseX", explanation: "Nose, across", min: -1, max: 1, defaultValue: 0),
    VTSParameterSpec(parameterName: "TrackOSCMouthOpen", explanation: "Mouth", min: 0, max: 1, defaultValue: 0),
]

@Suite struct MessageTests {
    @Test func requestsHaveTheEnvelope() throws {
        let text = try VTSCoding.encode(messageType: "InjectParameterDataRequest", requestID: "abc",
                                        data: VTSInjectRequest(faceFound: true, parameterValues: [VTSParameterValue(id: "FaceAngleX", value: 12.5), VTSParameterValue(id: "Mine", value: 1, weight: 0.5)]))
        let object = try #require(JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any])
        #expect(object["apiName"] as? String == "VTubeStudioPublicAPI")
        #expect(object["apiVersion"] as? String == "1.0")
        #expect(object["requestID"] as? String == "abc")
        #expect(object["messageType"] as? String == "InjectParameterDataRequest")
        #expect(object["timestamp"] == nil)
        let data = try #require(object["data"] as? [String: Any])
        #expect(data["faceFound"] as? Bool == true)
        #expect(data["mode"] as? String == "set")
        let values = try #require(data["parameterValues"] as? [[String: Any]])
        #expect(values[0]["id"] as? String == "FaceAngleX")
        #expect(values[0]["value"] as? Double == 12.5)
        #expect(values[0]["weight"] == nil)
        #expect(values[1]["weight"] as? Double == 0.5)
        // A request without data has no data field at all.
        let bare = try VTSCoding.encode(messageType: "APIStateRequest", requestID: "1")
        #expect(!bare.contains("\"data\""))
    }

    @Test func repliesDecodeAndErrorsThrow() throws {
        // As in VTube Studio's documentation, with a field this client does not know.
        let reply = #"{"apiName":"VTubeStudioPublicAPI","apiVersion":"1.0","timestamp":1625405710728,"requestID":"SomeID","messageType":"InputParameterListResponse","data":{"modelLoaded":true,"modelName":"My Currently Loaded Model","modelID":"UniqueIDOfModel","somethingNew":7,"customParameters":[{"name":"MyCustomParamName1","addedBy":"My Plugin Name","value":12.4,"min":-30,"max":30,"defaultValue":0}],"defaultParameters":[{"name":"FaceAngleX","addedBy":"VTube Studio","value":45.78,"min":-30,"max":30,"defaultValue":0}]}}"#
        let list: VTSParameterList = try VTSCoding.reply(reply)
        #expect(list.modelName == "My Currently Loaded Model")
        #expect(list.customParameters.first?.value == 12.4)
        #expect(list.defaultParameters.first?.name == "FaceAngleX")
        #expect(try VTSCoding.header(of: reply).requestID == "SomeID")

        let failure = #"{"apiName":"VTubeStudioPublicAPI","apiVersion":"1.0","timestamp":1,"requestID":"x","messageType":"APIError","data":{"errorID":50,"message":"User has denied API access for your plugin."}}"#
        #expect(throws: VTSError.api(id: 50, message: "User has denied API access for your plugin.")) { let _: VTSTokenResponse = try VTSCoding.reply(failure) }
        #expect(throws: VTSError.self) { let _: VTSTokenResponse = try VTSCoding.reply("not json") }
    }

    @Test func parameterNames() {
        #expect(VTS.isValidParameterName("TrackOSCNoseX"))
        #expect(VTS.isValidParameterName("abcd"))
        #expect(!VTS.isValidParameterName("abc"))
        #expect(!VTS.isValidParameterName("Nose X"))
        #expect(!VTS.isValidParameterName("Nose_X"))
        #expect(!VTS.isValidParameterName(String(repeating: "a", count: 33)))
        #expect(!VTS.isValidParameterName("Trwyn\u{00E9}"))
        #expect(VTSClient.url(host: " localhost ", port: 8001)?.absoluteString == "ws://localhost:8001")
        #expect(VTSClient.url(host: "::1", port: 8001)?.absoluteString == "ws://[::1]:8001")
        #expect(VTSClient.url(host: "", port: 8001) == nil)
        #expect(VTSClient.url(host: "localhost", port: 0) == nil)
    }

    @Test func lossyArrayKeepsWhatItCanRead() throws {
        struct Thing: Decodable, Equatable { var name: String; var kind: Kind }
        enum Kind: String, Decodable { case old }
        let json = #"[{"name":"a","kind":"old"},{"name":"b","kind":"from the future","extra":{"deep":[1,2,{"x":null}]}},7,{"name":"c","kind":"old"}]"#
        let array = try LossyArray<Thing>.decode(Data(json.utf8))
        #expect(array.elements == [Thing(name: "a", kind: .old), Thing(name: "c", kind: .old)])
        #expect(array.skipped == 2)
        #expect(try LossyArray<Thing>.decode(Data("[]".utf8)).elements.isEmpty)
        #expect(throws: (any Error).self) { try LossyArray<Thing>.decode(Data(#"{"not":"an array"}"#.utf8)) }
    }
}

@Suite struct SenderTests {
    @Test func oneMessageAThirtiethOfASecondWithEverything() {
        var sender = VTSSender()
        sender.set([VTSParameterValue(id: "B", value: 2), VTSParameterValue(id: "A", value: 1, weight: 0.5)], now: 0)
        #expect(sender.due(now: 0) == [VTSParameterValue(id: "A", value: 1, weight: 0.5), VTSParameterValue(id: "B", value: 2)])
        // Too soon: nothing, however often it is asked.
        sender.set([VTSParameterValue(id: "A", value: 3)], now: 0.01)
        #expect(sender.due(now: 0.01) == nil)
        #expect(sender.due(now: 0.02) == nil)
        // In time: the latest values, and B still with them though only A was set again.
        #expect(sender.due(now: 1.0 / 30) == [VTSParameterValue(id: "A", value: 3), VTSParameterValue(id: "B", value: 2)])
    }

    @Test func tenToTwentyMessagesInHalfASecondAtDisplayRate() {
        var sender = VTSSender()
        var messages = 0
        var last: [VTSParameterValue] = []
        for frame in 0..<30 {   // 60 frames a second for half a second
            let now = Double(frame) / 60
            sender.set([VTSParameterValue(id: "A", value: Double(frame))], now: now)
            if let message = sender.due(now: now) { messages += 1; last = message }
        }
        #expect((10...20).contains(messages))
        #expect(last.first?.value ?? 0 >= 28)
    }

    @Test func aQuietSourceLetsGo() {
        var sender = VTSSender()
        sender.set([VTSParameterValue(id: "A", value: 1), VTSParameterValue(id: "B", value: 1)], now: 0)
        _ = sender.due(now: 0)
        // A keeps arriving, B does not.
        for step in 1...12 { sender.set([VTSParameterValue(id: "A", value: 1)], now: Double(step) * 0.05) }
        #expect(sender.live(now: 0.6) == ["A"])
        #expect(sender.due(now: 0.6) == [VTSParameterValue(id: "A", value: 1)])
        // Nothing arrives at all: nothing is sent, so VTube Studio lets the parameters rest.
        #expect(sender.due(now: 2) == nil)
        // A value asked to be held for longer lasts, and is not cut short by a shorter-lived one after it.
        sender.set([VTSParameterValue(id: "C", value: 9)], now: 3, hold: 1.5)
        sender.set([VTSParameterValue(id: "C", value: 8)], now: 3.1)
        #expect(sender.due(now: 4.4) == [VTSParameterValue(id: "C", value: 8)])
        #expect(sender.due(now: 4.6) == nil)
    }

    @Test func valuesAreKeptInsideWhatVTubeStudioAccepts() {
        var sender = VTSSender()
        sender.set([VTSParameterValue(id: "A", value: 5e9, weight: 3), VTSParameterValue(id: "B", value: .nan), VTSParameterValue(id: "C", value: -.infinity)], now: 0)
        #expect(sender.due(now: 0) == [VTSParameterValue(id: "A", value: 1_000_000, weight: 1)])
    }
}

@Suite(.serialized) struct ClientTests {
    @Test func tokenAuthenticateListCreateInject() async throws {
        let mock = try Mock()
        let client = VTSClient(url: mock.url)
        let state = try await client.connect()
        #expect(state.active && !state.currentSessionAuthenticated)
        // Before authenticating, everything else is refused.
        await #expect(throws: VTSError.self) { _ = try await client.parameters() }

        let token = try await client.requestToken(pluginName: "Test Plugin", pluginDeveloper: "Tester")
        #expect(token.count == 64)
        #expect(try await client.authenticate(pluginName: "Test Plugin", pluginDeveloper: "Tester", token: token).authenticated)
        #expect(try await !client.authenticate(pluginName: "Test Plugin", pluginDeveloper: "Tester", token: "wrong").authenticated)
        _ = try await client.authenticate(pluginName: "Test Plugin", pluginDeveloper: "Tester", token: token)

        var list = try await client.parameters()
        #expect(list.modelLoaded && list.customParameters.isEmpty && list.defaultParameters.contains { $0.name == "FaceAngleX" })
        try await client.createParameter(testSpecs[0])
        try await client.createParameter(testSpecs[0])   // again: harmless
        list = try await client.parameters()
        #expect(list.customParameters.map(\.name) == ["TrackOSCNoseX"])
        #expect(list.customParameters.first?.addedBy == "Test Plugin")

        // The mock refuses what VTube Studio refuses.
        func errorID(_ work: () async throws -> Void) async -> Int? {
            do { try await work(); return nil } catch { return (error as? VTSError)?.apiID }
        }
        #expect(await errorID { try await client.createParameter(VTSParameterSpec(parameterName: "No", explanation: "", min: 0, max: 1, defaultValue: 0)) } == 350)
        #expect(await errorID { try await client.createParameter(VTSParameterSpec(parameterName: "TooBig", explanation: "", min: 0, max: 2e6, defaultValue: 0)) } == 351)
        #expect(await errorID { try await client.createParameter(VTSParameterSpec(parameterName: "FaceAngleX", explanation: "", min: 0, max: 1, defaultValue: 0)) } == 354)
        mock.server.addForeignParameter("TheirParam")
        #expect(await errorID { try await client.createParameter(VTSParameterSpec(parameterName: "TheirParam", explanation: "", min: 0, max: 1, defaultValue: 0)) } == 352)
        #expect(await errorID { try await client.inject([], faceFound: true) } == 450)
        #expect(await errorID { try await client.inject([VTSParameterValue(id: "Nothing", value: 1)], faceFound: true) } == 453)
        #expect(await errorID { try await client.inject([VTSParameterValue(id: "TrackOSCNoseX", value: 1, weight: 2)], faceFound: true) } == 452)
        #expect(await errorID { try await client.inject([VTSParameterValue(id: "TrackOSCNoseX", value: 1)], faceFound: true, mode: "multiply") } == 455)

        try await client.inject([VTSParameterValue(id: "TrackOSCNoseX", value: 0.25), VTSParameterValue(id: "FaceAngleX", value: -12)], faceFound: true)
        #expect(mock.server.value(of: "TrackOSCNoseX") == 0.25)
        #expect(mock.server.value(of: "FaceAngleX") == -12)
        try await client.deleteParameter("TrackOSCNoseX")
        #expect(mock.server.value(of: "TrackOSCNoseX") == nil)
        await client.close()
    }

    @Test func aHundredParametersAndNoMore() async throws {
        let mock = try Mock()
        let client = VTSClient(url: mock.url)
        try await client.connect()
        let token = try await client.requestToken(pluginName: "Greedy", pluginDeveloper: "Tester")
        _ = try await client.authenticate(pluginName: "Greedy", pluginDeveloper: "Tester", token: token)
        for n in 0..<100 { try await client.createParameter(VTSParameterSpec(parameterName: "Param\(n)", explanation: "", min: 0, max: 1, defaultValue: 0)) }
        do {
            try await client.createParameter(VTSParameterSpec(parameterName: "OneTooMany", explanation: "", min: 0, max: 1, defaultValue: 0))
            Issue.record("the hundred-and-first should be refused")
        } catch { #expect((error as? VTSError)?.apiID == 355) }
        // One that exists can still be set again.
        try await client.createParameter(VTSParameterSpec(parameterName: "Param7", explanation: "", min: -5, max: 5, defaultValue: 1))
        await client.close()
    }

    @Test func repliesOutOfOrderGoToTheRightCallers() async throws {
        let mock = try Mock()
        let client = VTSClient(url: mock.url)
        try await client.connect()
        let token = try await client.requestToken(pluginName: "Order", pluginDeveloper: "Tester")
        _ = try await client.authenticate(pluginName: "Order", pluginDeveloper: "Tester", token: token)
        try await client.createParameter(testSpecs[0])
        // The list is answered late, so the state asked for after it comes back first.
        mock.server.setDelay(0.3, for: "InputParameterListRequest")
        async let slow = client.parameters()
        try await Task.sleep(for: .milliseconds(30))
        let started = Date()
        let quick = try await client.apiState()
        #expect(Date().timeIntervalSince(started) < 0.2)
        #expect(quick.currentSessionAuthenticated)
        #expect(try await slow.customParameters.map(\.name) == ["TrackOSCNoseX"])
        await client.close()
    }

    @Test func aClosedConnectionFailsWhatIsWaiting() async throws {
        let mock = try Mock(policy: .wait)
        let client = VTSClient(url: mock.url)
        try await client.connect()
        async let token = client.requestToken(pluginName: "Patient", pluginDeveloper: "Tester")
        #expect(await eventually { mock.server.waitingTokenRequests == 1 })
        mock.server.dropConnections()
        do { _ = try await token; Issue.record("should have failed") } catch { #expect(error is VTSError) }
        var closed = false
        for await event in client.events { if case .closed = event { closed = true } }
        #expect(closed)
        await #expect(throws: VTSError.notConnected) { _ = try await client.apiState() }
        // Nobody listening at all: connecting fails rather than hanging.
        let nobody = VTSClient(url: URL(string: "ws://127.0.0.1:9")!)
        await #expect(throws: VTSError.self) { try await nobody.connect(timeout: .seconds(2)) }
    }
}

@Suite(.serialized) struct SessionTests {
    func session(_ mock: Mock, tokens: VTSMemoryTokenStore = VTSMemoryTokenStore()) -> VTSSession {
        VTSSession(url: mock.url, tokens: tokens, backoff: 0.1...0.4)
    }

    func phase(_ session: VTSSession) async -> VTSStatus.Phase { await session.current.phase }

    @Test func firstConnectionWaitsForApprovalSecondNeverAsks() async throws {
        let mock = try Mock(policy: .wait)
        let tokens = VTSMemoryTokenStore()
        let first = session(mock, tokens: tokens)
        await first.setWanted(testSpecs)
        await first.start(mayAsk: true)
        #expect(await eventually { await phase(first) == .waitingForApproval })
        #expect(mock.server.waitingTokenRequests == 1)
        #expect(tokens.load() == nil)
        mock.server.answerTokenRequests(allow: true)
        #expect(await eventually { await first.current.isReady })
        #expect(tokens.load()?.count == 64)
        let status = await first.current
        #expect(status.modelName == "Mock Model")
        #expect(Set(status.customParameters.map(\.name)) == ["TrackOSCNoseX", "TrackOSCMouthOpen"])
        #expect(status.parameterProblems.isEmpty)
        #expect(status.defaultParameters.count == MockVTSServer.defaultParameters.count)
        await first.stop()
        #expect(await phase(first) == .off)

        // A new session with the saved token: straight in, no question asked, parameters not created twice.
        let creations = mock.server.count(of: "ParameterCreationRequest")
        let second = session(mock, tokens: tokens)
        await second.setWanted(testSpecs)
        await second.start(mayAsk: false)
        #expect(await eventually { await second.current.isReady })
        #expect(mock.server.count(of: "AuthenticationTokenRequest") == 1)
        #expect(mock.server.count(of: "ParameterCreationRequest") == creations)
        await second.stop()
    }

    @Test func withoutLeaveToAskItDoesNotAsk() async throws {
        let mock = try Mock()
        let quiet = session(mock)
        await quiet.start(mayAsk: false)
        #expect(await eventually { if case .denied = await phase(quiet) { true } else { false } })
        try await Task.sleep(for: .milliseconds(300))
        #expect(mock.server.count(of: "AuthenticationTokenRequest") == 0)
        await quiet.authorise()
        #expect(await eventually { await quiet.current.isReady })
        #expect(mock.server.count(of: "AuthenticationTokenRequest") == 1)
        await quiet.stop()
    }

    @Test func aRefusalIsNotAskedAgainUntilAuthorised() async throws {
        let mock = try Mock(policy: .deny)
        let refused = session(mock)
        await refused.start(mayAsk: true)
        #expect(await eventually { if case .denied = await phase(refused) { true } else { false } })
        // It sits there: no more pop-ups however long it waits.
        try await Task.sleep(for: .milliseconds(600))
        #expect(mock.server.count(of: "AuthenticationTokenRequest") == 1)
        mock.server.setTokenPolicy(.allow)
        await refused.authorise()
        #expect(await eventually { await refused.current.isReady })
        #expect(mock.server.count(of: "AuthenticationTokenRequest") == 2)
        await refused.stop()
    }

    @Test func aRevokedTokenShowsDenied() async throws {
        let mock = try Mock()
        let tokens = VTSMemoryTokenStore()
        let live = session(mock, tokens: tokens)
        await live.setWanted(testSpecs)
        await live.start(mayAsk: true)
        #expect(await eventually { await live.current.isReady })

        // Revoked while streaming: the next message is refused, the token is dropped and it waits to be authorised.
        mock.server.revoke(plugin: VTSSession.pluginName)
        var now = 100.0
        let deniedWhileLive = await eventually {
            now += 0.05
            await live.submit([VTSParameterValue(id: "TrackOSCNoseX", value: 0.5)], faceFound: true, now: now)
            if case .denied = await phase(live) { return true } else { return false }
        }
        #expect(deniedWhileLive)
        #expect(tokens.load() == nil)
        let asked = mock.server.count(of: "AuthenticationTokenRequest")
        try await Task.sleep(for: .milliseconds(400))
        #expect(mock.server.count(of: "AuthenticationTokenRequest") == asked)
        await live.authorise()
        #expect(await eventually { await live.current.isReady })
        // The parameters VTube Studio deleted with the permission are made again.
        #expect(Set(mock.server.customParameterNames) == ["TrackOSCNoseX", "TrackOSCMouthOpen"])
        await live.stop()

        // Revoked while away: the saved token is refused at the door.
        mock.server.revoke(plugin: VTSSession.pluginName)
        let later = session(mock, tokens: tokens)
        await later.start(mayAsk: false)
        #expect(await eventually { if case .denied = await phase(later) { true } else { false } })
        #expect(tokens.load() == nil)
        let askedByThen = mock.server.count(of: "AuthenticationTokenRequest")
        try await Task.sleep(for: .milliseconds(600))
        #expect(mock.server.count(of: "AuthenticationTokenRequest") == askedByThen)
        await later.stop()
    }

    /// As the app does it: values submitted thirty times a second throughout, by another task, while VTube Studio
    /// goes away and comes back knowing nothing of the plugin. It must end up denied, having asked for nothing.
    @Test func aRestartedVTubeStudioThatHasForgottenUsIsNotAskedUnprompted() async throws {
        let mock = try Mock()
        let tokens = VTSMemoryTokenStore()
        let first = session(mock, tokens: tokens)
        await first.setWanted(testSpecs)
        await first.start(mayAsk: true)
        #expect(await eventually { await first.current.isReady })
        await first.stop()

        // The app comes back up with the saved token and is not allowed to ask.
        let live = session(mock, tokens: tokens)
        await live.setWanted(testSpecs)
        await live.start(mayAsk: false)
        #expect(await eventually { await live.current.isReady })
        let streaming = Task {
            while !Task.isCancelled {
                await live.submit([VTSParameterValue(id: "TrackOSCNoseX", value: 0.5), VTSParameterValue(id: "TrackOSCMouthOpen", value: 0.5)], faceFound: true)
                await live.setWanted(testSpecs)
                try? await Task.sleep(for: .milliseconds(15))
            }
        }
        defer { streaming.cancel() }
        try await Task.sleep(for: .milliseconds(300))
        #expect(mock.server.count(of: "AuthenticationTokenRequest") == 1)
        mock.server.forgetEverything()
        #expect(await eventually { if case .denied = await phase(live) { true } else { false } })
        #expect(tokens.load() == nil)
        try await Task.sleep(for: .milliseconds(1200))
        #expect(mock.server.count(of: "AuthenticationTokenRequest") == 1)
        if case .denied = await phase(live) {} else { Issue.record("it left the denied state by itself") }
        // Authorised by the user, it asks once and comes back, parameters and all.
        await live.authorise()
        #expect(await eventually { await live.current.isReady })
        #expect(mock.server.count(of: "AuthenticationTokenRequest") == 2)
        #expect(Set(mock.server.customParameterNames) == ["TrackOSCNoseX", "TrackOSCMouthOpen"])
        streaming.cancel()
        await live.stop()
    }

    @Test func valuesStreamHoldAndRevert() async throws {
        let mock = try Mock()
        let live = session(mock)
        await live.setWanted(testSpecs)
        await live.start(mayAsk: true)
        #expect(await eventually { await live.current.isReady })

        // Half a second at display rate: ten to twenty messages, the last value right.
        let before = mock.server.count(of: "InjectParameterDataRequest")
        let start = ProcessInfo.processInfo.systemUptime
        var frame = 0
        while ProcessInfo.processInfo.systemUptime - start < 0.5 {
            frame += 1
            await live.submit([VTSParameterValue(id: "TrackOSCNoseX", value: Double(frame)), VTSParameterValue(id: "TrackOSCMouthOpen", value: 0.75)], faceFound: true)
            try await Task.sleep(for: .milliseconds(8))
        }
        let sent = mock.server.count(of: "InjectParameterDataRequest") - before
        #expect((10...20).contains(sent), "sent \(sent) messages in half a second")
        #expect(await live.sentCount == sent)
        #expect(mock.server.lastInjection.count == 2)
        #expect(abs((mock.server.value(of: "TrackOSCNoseX") ?? 0) - Double(frame)) <= 3)

        // A constant value held for a second and a half never falls back.
        let holdStart = ProcessInfo.processInfo.systemUptime
        var fellBack = false
        while ProcessInfo.processInfo.systemUptime - holdStart < 1.5 {
            await live.submit([VTSParameterValue(id: "TrackOSCMouthOpen", value: 0.75)], faceFound: true)
            if mock.server.value(of: "TrackOSCMouthOpen") != 0.75 { fellBack = true }
            try await Task.sleep(for: .milliseconds(16))
        }
        #expect(!fellBack)
        // Stop sending: back to its default within about a second.
        let stopped = Date()
        #expect(mock.server.value(of: "TrackOSCMouthOpen") == 0.75)
        #expect(await eventually(2) { mock.server.value(of: "TrackOSCMouthOpen") == 0 })
        #expect(Date().timeIntervalSince(stopped) < 1.2)
        await live.stop()
    }

    @Test func reconnectsAfterADropAndFollowsTheModel() async throws {
        let mock = try Mock()
        let live = session(mock)
        await live.setWanted(testSpecs)
        await live.start(mayAsk: true)
        #expect(await eventually { await live.current.isReady })

        mock.server.loadModel(name: "Another Model")
        #expect(await eventually { await live.current.modelName == "Another Model" })
        mock.server.loadModel(name: nil)
        #expect(await eventually { await !live.current.modelLoaded })

        mock.server.dropConnections()
        #expect(await eventually { if case .retrying = await phase(live) { true } else { false } })
        #expect(await eventually { await live.current.isReady })
        #expect(mock.server.count(of: "AuthenticationTokenRequest") == 1)   // the token was kept
        // And values flow again.
        let done = await eventually {
            await live.submit([VTSParameterValue(id: "TrackOSCNoseX", value: 0.5)], faceFound: true)
            return mock.server.value(of: "TrackOSCNoseX") == 0.5
        }
        #expect(done)
        await live.stop()
    }

    @Test func nothingListeningMeansRetryingWithLongerWaits() async throws {
        let nobody = VTSSession(url: URL(string: "ws://127.0.0.1:9")!, tokens: VTSMemoryTokenStore(), backoff: 0.1...0.4)
        await nobody.start(mayAsk: true)
        #expect(await eventually { if case .retrying = await phase(nobody) { true } else { false } })
        #expect(await nobody.lastError != nil)
        await nobody.stop()
        #expect(await phase(nobody) == .off)
    }

    @Test func aParameterThatCannotBeMadeIsReportedAndTheRestWork() async throws {
        let mock = try Mock()
        mock.server.addForeignParameter("TheirParam")
        let live = session(mock)
        await live.setWanted(testSpecs + [VTSParameterSpec(parameterName: "TheirParam", explanation: "", min: 0, max: 1, defaultValue: 0),
                                          VTSParameterSpec(parameterName: "bad name", explanation: "", min: 0, max: 1, defaultValue: 0)])
        await live.start(mayAsk: true)
        #expect(await eventually { await live.current.isReady })
        let status = await live.current
        // Another plugin's parameter of the same name is used as it is; only the name that cannot exist is a problem.
        #expect(Set(status.parameterProblems.keys) == ["bad name"])
        #expect(mock.server.count(of: "ParameterCreationRequest") == 2)
        #expect(status.customParameters.contains { $0.name == "TrackOSCNoseX" })
        // A value for a parameter VTube Studio does not have is left out, so the others keep flowing.
        var now = 10.0
        let flowing = await eventually {
            now += 0.05
            await live.submit([VTSParameterValue(id: "Nonexistent", value: 1), VTSParameterValue(id: "TrackOSCNoseX", value: 0.5)], faceFound: true, now: now)
            return mock.server.value(of: "TrackOSCNoseX") == 0.5
        }
        #expect(flowing)
        #expect(mock.server.lastInjection.map(\.id) == ["TrackOSCNoseX"])
        // One of ours is deleted behind its back: the refusal makes it list the parameters again and recreate it.
        let before = mock.server.count(of: "ParameterCreationRequest")
        mock.server.removeParameter("TrackOSCNoseX")
        let recreated = await eventually {
            now += 0.05
            await live.submit([VTSParameterValue(id: "TrackOSCNoseX", value: 0.25), VTSParameterValue(id: "TrackOSCMouthOpen", value: 1)], faceFound: true, now: now)
            return mock.server.value(of: "TrackOSCNoseX") == 0.25
        }
        #expect(recreated)
        #expect(mock.server.count(of: "ParameterCreationRequest") > before)
        await live.stop()
    }
}
