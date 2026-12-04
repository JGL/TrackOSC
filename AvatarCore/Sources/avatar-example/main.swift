//
//  avatar-example
//
//  Writes Springy, the example figure, in one of the formats TrackOSC
//  3D Costumes reads, for trying a format without needing anyone's
//  artwork. With no options it writes exactly the bundled Springy.vrm.
//
//  Usage: swift run avatar-example [options] <output>
//    --format vrm1|vrm0|glb|dae   VRM 1.0 (default), VRM 0.x, a plain GLB with Mixamo's
//                                 joint names, or Collada as Mixamo writes it
//    --obscure                    name the joints n0, n1 … (only a VRM's own bone list finds them)
//    --armature                   put the skeleton under a node in centimetres with Z up
//    --extra-joints <n>           add n joints bound to nothing, to try a large skeleton
//  Collada also writes the face picture beside the file.
//

import AvatarCore
import Foundation

var arguments = Array(CommandLine.arguments.dropFirst())
var avatar = ExampleAvatar()
var collada = false
var output: String?
func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data("avatar-example: \(message)\n".utf8))
    exit(2)
}
while !arguments.isEmpty {
    let argument = arguments.removeFirst()
    switch argument {
    case "--format":
        guard !arguments.isEmpty else { fail("--format needs a value") }
        switch arguments.removeFirst() {
        case "vrm1", "vrm": avatar.format = .vrm1
        case "vrm0": avatar.format = .vrm0
        case "glb": avatar.format = .plain
        case "dae": avatar.format = .plain; collada = true
        case let other: fail("unknown format \u{201C}\(other)\u{201D}")
        }
    case "--obscure": avatar.obscureNames = true
    case "--armature": avatar.scaledArmature = true
    case "--extra-joints":
        guard !arguments.isEmpty, let count = Int(arguments.removeFirst()), count >= 0 else { fail("--extra-joints needs a number") }
        avatar.extraJoints = count
    default:
        if argument.hasPrefix("--") { fail("unknown option \(argument)") }
        output = argument
    }
}
let url = URL(fileURLWithPath: output ?? (collada ? "Springy.dae" : avatar.format == .plain ? "Springy.glb" : "Springy.vrm"))
do {
    if collada {
        let written = avatar.collada(pictureName: url.deletingPathExtension().lastPathComponent + "_face.png")
        try written.text.write(to: url, atomically: true, encoding: .utf8)
        try written.picture.write(to: url.deletingLastPathComponent().appendingPathComponent(written.pictureName))
    } else {
        try avatar.glb().write(to: url)
    }
    print("wrote \(url.path)")
} catch {
    fail(error.localizedDescription)
}
