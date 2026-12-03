//
//  vts-mock
//
//  A stand-in for VTube Studio's plugin API, for trying TrackOSC Router's
//  VTube Studio tab on a Mac without VTube Studio (or without disturbing
//  it). It prints what it is asked and, once a second, the values it holds.
//
//  Usage: swift run vts-mock [--port 8001] [--deny] [--wait] [--quiet]
//    --deny   refuse the request to allow the plugin
//    --wait   leave that request waiting; press Return to allow it
//

import Foundation
import VTubeCore
import VTubeMock

setvbuf(stdout, nil, _IOLBF, 0)   // so the lines appear as they happen when the output is a file or a pipe

var port: UInt16 = UInt16(VTS.defaultPort)
var policy = MockVTSServer.TokenPolicy.allow
var quiet = false
var arguments = Array(CommandLine.arguments.dropFirst())
while !arguments.isEmpty {
    let argument = arguments.removeFirst()
    switch argument {
    case "--port": if let value = arguments.first.flatMap({ UInt16($0) }) { port = value; arguments.removeFirst() }
    case "--deny": policy = .deny
    case "--wait": policy = .wait
    case "--quiet": quiet = true
    default:
        FileHandle.standardError.write(Data("vts-mock: unknown argument \(argument)\nUsage: vts-mock [--port 8001] [--deny] [--wait] [--quiet]\n".utf8))
        exit(2)
    }
}

let server = MockVTSServer()
server.setTokenPolicy(policy)
if !quiet {
    server.setLog { type in
        if type != "InjectParameterDataRequest" { print("← \(type)") }
    }
}
do {
    let used = try server.start(port: port)
    print("vts-mock: a pretend VTube Studio API at ws://127.0.0.1:\(used) (Ctrl-C to stop)")
} catch {
    FileHandle.standardError.write(Data("vts-mock: could not listen on port \(port): \(error.localizedDescription)\n".utf8))
    exit(1)
}

if policy == .wait {
    Thread.detachNewThread {
        while readLine() != nil {
            let waiting = server.waitingTokenRequests
            server.answerTokenRequests(allow: true)
            print(waiting > 0 ? "allowed \(waiting) waiting request\(waiting == 1 ? "" : "s")" : "nothing was waiting")
        }
    }
}

let timer = DispatchSource.makeTimerSource(queue: .main)
timer.schedule(deadline: .now() + 1, repeating: 1)
var lastLine = ""
var lastCount = 0
timer.setEventHandler {
    guard !quiet else { return }
    let count = server.count(of: "InjectParameterDataRequest")
    let names = server.customParameterNames
    let values = names.compactMap { name in server.value(of: name).map { "\(name.replacingOccurrences(of: "TrackOSC", with: ""))=\(String(format: "%.2f", $0))" } }
    let line = "\(count - lastCount) messages/s  " + values.joined(separator: " ")
    lastCount = count
    if line != lastLine, !names.isEmpty { print(line) }
    lastLine = line
}
timer.resume()
dispatchMain()
