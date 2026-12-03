//
//  costume-examples
//
//  Writes the bundled example character in Pose Animator's SVG format
//  (github.com/yemount/pose-animator): a `skeleton` group of named joint
//  circles and an `illustration` group of plain paths. The art is our
//  own; the skeleton's face points are placed by the same mapping the app
//  uses for Vision's landmarks, so the file is exact by construction.
//
//  With `--character` it writes the example Animated Drawings character
//  instead: a folder `Doodle` holding texture.png, mask.png and
//  char_cfg.yaml.
//
//  Usage: swift run costume-examples <output folder>               (writes blob.svg)
//         swift run costume-examples --character <output folder>   (writes Doodle/)
//

import CoreGraphics
import CostumeCore
import Foundation

let arguments = CommandLine.arguments.dropFirst().filter { $0 != "--character" }
let folder = arguments.first ?? "."

if CommandLine.arguments.contains("--character") {
    let destination = URL(fileURLWithPath: folder).appendingPathComponent("Doodle")
    do {
        try ExampleCharacter.write(to: destination)
        print("Wrote \(destination.path)")
        exit(0)
    } catch {
        FileHandle.standardError.write(Data("costume-examples: \(error.localizedDescription)\n".utf8))
        exit(1)
    }
}

func f(_ v: CGFloat) -> String {
    let rounded = (v * 10).rounded() / 10
    return rounded == rounded.rounded() ? String(Int(rounded)) : String(format: "%.1f", rounded)
}
func pt(_ p: CGPoint) -> String { "\(f(p.x)),\(f(p.y))" }

/// A smooth closed curve through points (Catmull-Rom as cubic Béziers).
func blob(_ points: [CGPoint]) -> String {
    let n = points.count
    var d = "M\(pt(points[0]))"
    for i in 0..<n {
        let p0 = points[(i + n - 1) % n], p1 = points[i], p2 = points[(i + 1) % n], p3 = points[(i + 2) % n]
        let c1 = CGPoint(x: p1.x + (p2.x - p0.x) / 6, y: p1.y + (p2.y - p0.y) / 6)
        let c2 = CGPoint(x: p2.x - (p3.x - p1.x) / 6, y: p2.y - (p3.y - p1.y) / 6)
        d += " C\(pt(c1)) \(pt(c2)) \(pt(p2))"
    }
    return d + " Z"
}

/// A smooth open curve through points.
func curve(_ points: [CGPoint]) -> String {
    var d = "M\(pt(points[0]))"
    for i in 0..<(points.count - 1) {
        let p0 = points[max(i - 1, 0)], p1 = points[i], p2 = points[i + 1], p3 = points[min(i + 2, points.count - 1)]
        let c1 = CGPoint(x: p1.x + (p2.x - p0.x) / 6, y: p1.y + (p2.y - p0.y) / 6)
        let c2 = CGPoint(x: p2.x - (p3.x - p1.x) / 6, y: p2.y - (p3.y - p1.y) / 6)
        d += " C\(pt(c1)) \(pt(c2)) \(pt(p2))"
    }
    return d
}

/// A soft-edged limb along a centre line, with a half-width at each point and rounded ends.
func ribbon(_ line: [CGPoint], _ widths: [CGFloat]) -> String {
    var left: [CGPoint] = [], right: [CGPoint] = []
    for i in line.indices {
        let a = line[max(i - 1, 0)], b = line[min(i + 1, line.count - 1)]
        let l = max(1e-6, hypot(b.x - a.x, b.y - a.y))
        let n = CGPoint(x: -(b.y - a.y) / l, y: (b.x - a.x) / l)
        left.append(CGPoint(x: line[i].x + n.x * widths[i], y: line[i].y + n.y * widths[i]))
        right.append(CGPoint(x: line[i].x - n.x * widths[i], y: line[i].y - n.y * widths[i]))
    }
    func cap(_ from: CGPoint, _ towards: CGPoint, _ w: CGFloat) -> CGPoint {
        let l = max(1e-6, hypot(towards.x - from.x, towards.y - from.y))
        return CGPoint(x: towards.x + (towards.x - from.x) / l * w * 0.8, y: towards.y + (towards.y - from.y) / l * w * 0.8)
    }
    let tip = cap(line[line.count - 2], line[line.count - 1], widths[widths.count - 1])
    let root = cap(line[1], line[0], widths[0])
    return blob(left + [tip] + right.reversed() + [root])
}

func ellipse(_ c: CGPoint, _ rx: CGFloat, _ ry: CGFloat) -> String {
    let k: CGFloat = 0.5523
    return "M\(pt(CGPoint(x: c.x + rx, y: c.y)))"
        + " C\(pt(CGPoint(x: c.x + rx, y: c.y + ry * k))) \(pt(CGPoint(x: c.x + rx * k, y: c.y + ry))) \(pt(CGPoint(x: c.x, y: c.y + ry)))"
        + " C\(pt(CGPoint(x: c.x - rx * k, y: c.y + ry))) \(pt(CGPoint(x: c.x - rx, y: c.y + ry * k))) \(pt(CGPoint(x: c.x - rx, y: c.y)))"
        + " C\(pt(CGPoint(x: c.x - rx, y: c.y - ry * k))) \(pt(CGPoint(x: c.x - rx * k, y: c.y - ry))) \(pt(CGPoint(x: c.x, y: c.y - ry)))"
        + " C\(pt(CGPoint(x: c.x + rx * k, y: c.y - ry))) \(pt(CGPoint(x: c.x + rx, y: c.y - ry * k))) \(pt(CGPoint(x: c.x + rx, y: c.y))) Z"
}

// MARK: - Skeleton (a 1200 × 1200 drawing, like Pose Animator's template; the character's left is on the right)

func P(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y) }
let body: [(String, CGPoint)] = [
    ("leftShoulder", P(700, 480)), ("rightShoulder", P(500, 480)),
    ("leftElbow", P(770, 620)), ("rightElbow", P(430, 620)),
    ("leftWrist", P(800, 760)), ("rightWrist", P(400, 760)),
    ("leftHip", P(655, 770)), ("rightHip", P(545, 770)),
    ("leftKnee", P(662, 930)), ("rightKnee", P(538, 930)),
    ("leftAnkle", P(665, 1090)), ("rightAnkle", P(535, 1090)),
]
let J = Dictionary(uniqueKeysWithValues: body)

let faceCentre = P(600, 290), unit: CGFloat = 70
let landmarks = CanonicalFace.points(mouthOpen: 0.12).map { P(faceCentre.x + $0.x * unit, faceCentre.y + $0.y * unit) }
var face = VisionFaceMap.derive(landmarks)
// The points Vision has no source for: the forehead arc and the two jaw points above the ears.
face["topMid"] = P(600, 190)
face["leftTop0"] = P(640, 196); face["rightTop0"] = P(560, 196)
face["leftTop1"] = P(668, 222); face["rightTop1"] = P(532, 222)
face["leftJaw1"] = P(675, 262); face["rightJaw1"] = P(525, 262)
face["leftJaw0"] = P(672, 240); face["rightJaw0"] = P(528, 240)
let F = face

// MARK: - Art

struct Piece { var d: String; var style: String }
var art: [Piece] = []
let skin = "#FFD9A8", shade = "#F2B880", jumper = "#3D7DD8", jumperDark = "#2F62AD", trousers = "#4A4E69", shoe = "#22223B"

// Legs and shoes first (behind the body).
for side in ["right", "left"] {
    let hip = J["\(side)Hip"]!, knee = J["\(side)Knee"]!, ankle = J["\(side)Ankle"]!
    art.append(Piece(d: ribbon([hip, knee, ankle], [34, 28, 22]), style: "fill:\(trousers);"))
    let out: CGFloat = side == "left" ? 1 : -1
    art.append(Piece(d: blob([P(ankle.x - 24 * out, ankle.y - 6), P(ankle.x + 30 * out, ankle.y - 4), P(ankle.x + 52 * out, ankle.y + 22),
                              P(ankle.x + 30 * out, ankle.y + 34), P(ankle.x - 26 * out, ankle.y + 32)]), style: "fill:\(shoe);"))
}
// Arms behind the jumper's body, hands at their ends.
for side in ["right", "left"] {
    let s = J["\(side)Shoulder"]!, e = J["\(side)Elbow"]!, w = J["\(side)Wrist"]!
    art.append(Piece(d: ribbon([s, e, w], [30, 25, 20]), style: "fill:\(jumperDark);"))
    let out: CGFloat = side == "left" ? 1 : -1
    art.append(Piece(d: ellipse(P(w.x + 6 * out, w.y + 24), 24, 28), style: "fill:\(skin);"))
}
// Body.
art.append(Piece(d: blob([P(486, 470), P(545, 448), P(655, 448), P(714, 470), P(706, 620), P(690, 780), P(600, 800), P(510, 780), P(494, 620)]),
                 style: "fill:\(jumper);"))
art.append(Piece(d: curve([P(540, 560), P(600, 580), P(660, 560)]), style: "fill:none;stroke:\(jumperDark);stroke-width:8;stroke-linecap:round;"))
// Neck and head.
art.append(Piece(d: ribbon([P(600, 400), P(600, 430), P(600, 462)], [26, 24, 26]), style: "fill:\(shade);"))
let headOutline: [CGPoint] = (0..<12).map { i in
    let a = CGFloat(i) / 12 * 2 * .pi
    return P(600 + cos(a) * 92, 300 + sin(a) * 112)
}
art.append(Piece(d: blob(headOutline), style: "fill:\(skin);"))
// Hair: a cap over the forehead.
art.append(Piece(d: blob([P(506, 270), P(520, 210), P(570, 176), P(630, 176), P(680, 210), P(694, 270), P(660, 232), P(600, 218), P(540, 232)]),
                 style: "fill:#5E3B2E;"))
// Cheeks.
art.append(Piece(d: ellipse(P(F["leftMouthCorner"]!.x + 34, F["leftMouthCorner"]!.y - 26), 15, 10), style: "fill:#FF9E9E;fill-opacity:0.7;"))
art.append(Piece(d: ellipse(P(F["rightMouthCorner"]!.x - 34, F["rightMouthCorner"]!.y - 26), 15, 10), style: "fill:#FF9E9E;fill-opacity:0.7;"))
// Eyes: whites through the lid points, pupils on top.
for side in ["left", "right"] {
    let lid = (0..<6).map { F["\(side)Eye\($0)"]! }
    let c = P(lid.map(\.x).reduce(0, +) / 6, lid.map(\.y).reduce(0, +) / 6)
    let grown = lid.map { P(c.x + ($0.x - c.x) * 1.35, c.y + ($0.y - c.y) * 2.2) }
    art.append(Piece(d: blob(grown), style: "fill:#FFFFFF;stroke:#3A2A22;stroke-width:3;"))
    art.append(Piece(d: ellipse(c, 6.5, 6.5), style: "fill:#2B2B2B;"))
    // Brows: a stroke through the brow points, lifted a little.
    let brow = (0..<5).map { P(F["\(side)Brow\($0)"]!.x, F["\(side)Brow\($0)"]!.y - 4) }
    art.append(Piece(d: curve(brow), style: "fill:none;stroke:#5E3B2E;stroke-width:7;stroke-linecap:round;"))
}
// Nose.
art.append(Piece(d: curve([F["nose2"]!, P(F["nose4"]!.x - 12, F["nose4"]!.y + 4), P(F["nose4"]!.x + 8, F["nose4"]!.y + 8)]),
                 style: "fill:none;stroke:\(shade);stroke-width:6;stroke-linecap:round;"))
// Mouth: through the outer lip points, so it opens and closes with the lips; teeth-less and friendly.
let mouth = ["rightMouthCorner", "rightUpperLipTop1", "upperLipTopMid", "leftUpperLipTop1", "leftMouthCorner",
             "leftLowerLipBottom1", "lowerLipBottomMid", "rightLowerLipBottom1"].map { F[$0]! }
art.append(Piece(d: blob(mouth), style: "fill:#9C2B2B;stroke:#5A1A1A;stroke-width:3;"))

// MARK: - Write

var svg = """
<?xml version="1.0" encoding="UTF-8"?>
<!--
  Blob: an example character in Pose Animator's SVG format
  (github.com/yemount/pose-animator). TrackOSC Costumes opens files like
  this unchanged: the "skeleton" group holds the named joints (move them
  to fit your drawing, never rename them), the "illustration" group holds
  the art as plain paths. Every point of every path follows the bones
  nearest to it, so the drawing bends. Written by `swift run
  costume-examples`; the art is TrackOSC's own.
-->
<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 1200 1200" width="1200px" height="1200px">
<g id="illustration">

"""
for piece in art { svg += "  <path style=\"\(piece.style)\" d=\"\(piece.d)\"/>\n" }
svg += "</g>\n<g id=\"skeleton\">\n"
// Guide lines (not read by anything; they make the skeleton readable in a drawing app).
let torso = ["leftShoulder", "rightShoulder", "rightHip", "leftHip"].map { pt(J[$0]!) }.joined(separator: " ")
svg += "  <polygon style=\"fill:none;stroke:#000000;\" points=\"\(torso)\"/>\n"
for chain in [["leftShoulder", "leftElbow", "leftWrist"], ["rightShoulder", "rightElbow", "rightWrist"],
              ["leftHip", "leftKnee", "leftAnkle"], ["rightHip", "rightKnee", "rightAnkle"]] {
    svg += "  <polyline style=\"fill:none;stroke:#000000;\" points=\"\(chain.map { pt(J[$0]!) }.joined(separator: " "))\"/>\n"
}
for (name, p) in body { svg += "  <circle id=\"\(name)\" cx=\"\(f(p.x))\" cy=\"\(f(p.y))\" r=\"8.2\"/>\n" }
for name in PoseAnimatorSkeleton.facePoints {
    guard let p = F[name] else { fatalError("missing face point \(name)") }
    svg += "  <circle id=\"\(name)\" cx=\"\(f(p.x))\" cy=\"\(f(p.y))\" r=\"0.8\"/>\n"
}
svg += "</g>\n</svg>\n"

let url = URL(fileURLWithPath: folder).appendingPathComponent("blob.svg")
try svg.write(to: url, atomically: true, encoding: .utf8)
print("wrote \(url.path)")
