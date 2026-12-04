//
//  costume3d-blocky
//
//  Writes the bundled Blocky rigged model, or the same figure as other
//  tools would have rigged it, for trying a naming scheme, a rest pose, a
//  bone-axis convention or a unit without needing anyone's artwork.
//
//  Usage: swift run costume3d-blocky [options] <output.usda>
//    --scheme apple|mixamo|unreal|rigify|vroid   joint names (default apple)
//    --pose t|a                                  rest pose (default t)
//    --axes x|y|random                           which way each bone's own axes lie (default x)
//    --units m|cm                                the file's units (default m)
//    --up y|z                                    the file's up axis (default y)
//  With no options it writes exactly the bundled Blocky.usda.
//

import Costume3DCore
import Foundation

var arguments = Array(CommandLine.arguments.dropFirst())
var rig = ExampleRig(scheme: .apple)
var customised = false
var output = "Blocky.usda"
func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data("costume3d-blocky: \(message)\n".utf8))
    exit(2)
}
func choice<T: RawRepresentable>(_ raw: String, _ what: String) -> T where T.RawValue == String {
    guard let value = T(rawValue: raw) else { fail("unknown \(what) \u{201C}\(raw)\u{201D}") }
    return value
}
while !arguments.isEmpty {
    let argument = arguments.removeFirst()
    func value() -> String {
        guard !arguments.isEmpty else { fail("\(argument) needs a value") }
        return arguments.removeFirst()
    }
    switch argument {
    case "--scheme": rig.scheme = choice(value(), "scheme"); customised = true
    case "--pose": rig.pose = choice(value(), "pose"); customised = true
    case "--axes": rig.axes = choice(value(), "axes"); customised = true
    case "--units":
        switch value() { case "m": rig.unitsPerMetre = 1; case "cm": rig.unitsPerMetre = 100; default: fail("units are m or cm") }
        customised = true
    case "--up":
        switch value() { case "y": rig.zUp = false; case "z": rig.zUp = true; default: fail("up is y or z") }
        customised = true
    default:
        if argument.hasPrefix("--") { fail("unknown option \(argument)") }
        output = argument
    }
}
let url = URL(fileURLWithPath: output)
let name = url.deletingPathExtension().lastPathComponent.filter { $0.isLetter || $0.isNumber || $0 == "_" }
let text = customised ? rig.usda(name: name.isEmpty || name.first!.isNumber ? "Blocky" : name) : USDAWriter.blocky()
try text.write(to: url, atomically: true, encoding: .utf8)
print("wrote \(output)")
