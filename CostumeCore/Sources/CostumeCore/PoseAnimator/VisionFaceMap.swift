//
//  VisionFaceMap.swift
//  CostumeCore
//
//  Pose Animator's face points come from MediaPipe FaceMesh (468 points);
//  TrackOSC carries Apple Vision's 76. This derives the named points from
//  Vision's regions by geometry, in a face frame built from the pupils and
//  the lips, so the order of points inside a region does not matter.
//  Which Vision eye is the subject's left is one switch (`swapSides`),
//  set by the caller from the body when it can see one.
//
//  The five forehead points (topMid, leftTop0/1, rightTop0/1) have no
//  Vision source; the rig extrapolates them from the character's rest pose.
//

import CoreGraphics
import Foundation

public enum VisionFaceMap {
    // The 76-point layout (as PoseioscShared.FaceLandmarks; duplicated so the package stands alone).
    static let leftEye = 0..<6, leftPupil = 6, rightEye = 7..<13, rightPupil = 13
    static let leftBrow = 14..<20, rightBrow = 20..<26
    static let outerLips = 26..<40, innerLips = 40..<46
    static let nose = 46..<54, noseCrest = 54..<59, contour = 59..<76

    /// Vision reports left and right as the subject's own. Flip this if a
    /// device check shows otherwise; the rig also corrects it per frame
    /// from the body's ears or shoulders when they are visible.
    public static let visionLeftIsSubjectLeft = true

    /// The subject's left and right pupils (after `swapSides`).
    public static func pupils(_ landmarks: [CGPoint], swapSides: Bool) -> (left: CGPoint, right: CGPoint)? {
        guard landmarks.count >= 76 else { return nil }
        return swapSides ? (landmarks[rightPupil], landmarks[leftPupil]) : (landmarks[leftPupil], landmarks[rightPupil])
    }

    /// Pose Animator face points by name, in the landmarks' own coordinates.
    public static func derive(_ landmarks: [CGPoint], swapSides: Bool = !visionLeftIsSubjectLeft) -> [String: CGPoint] {
        guard landmarks.count >= 76, let (leftP, rightP) = pupils(landmarks, swapSides: swapSides) else { return [:] }
        let mid = CGPoint(x: (leftP.x + rightP.x) / 2, y: (leftP.y + rightP.y) / 2)
        var sx = leftP.x - rightP.x, sy = leftP.y - rightP.y
        let sl = hypot(sx, sy)
        guard sl > 1e-6 else { return [:] }
        sx /= sl; sy /= sl
        // Down the face: perpendicular to the eye line, on the lips' side.
        var dx = -sy, dy = sx
        let lips = Array(landmarks[outerLips])
        let lipCentre = lips.reduce(CGPoint.zero) { CGPoint(x: $0.x + $1.x, y: $0.y + $1.y) }
        if (lipCentre.x / CGFloat(lips.count) - mid.x) * dx + (lipCentre.y / CGFloat(lips.count) - mid.y) * dy < 0 { dx = -dx; dy = -dy }
        func u(_ p: CGPoint) -> CGFloat { (p.x - mid.x) * sx + (p.y - mid.y) * sy }   // + towards the subject's left
        func v(_ p: CGPoint) -> CGFloat { (p.x - mid.x) * dx + (p.y - mid.y) * dy }   // + down the face

        var out: [String: CGPoint] = [:]
        let leftEyePoints = Array(landmarks[swapSides ? rightEye : leftEye])
        let rightEyePoints = Array(landmarks[swapSides ? leftEye : rightEye])
        let leftBrowPoints = Array(landmarks[swapSides ? rightBrow : leftBrow])
        let rightBrowPoints = Array(landmarks[swapSides ? leftBrow : rightBrow])

        // Eyes: 0 = outer corner, then over the upper lid to the inner corner (3), back along the lower lid.
        func eye(_ points: [CGPoint], _ side: String, outerIsMaxU: Bool) {
            guard points.count == 6 else { return }
            let outer = outerIsMaxU ? points.indices.max { u(points[$0]) < u(points[$1]) }! : points.indices.min { u(points[$0]) < u(points[$1]) }!
            let next = (outer + 1) % 6, previous = (outer + 5) % 6
            let step = v(points[next]) <= v(points[previous]) ? 1 : 5
            for k in 0..<6 { out["\(side)Eye\(k)"] = points[(outer + k * step) % 6] }
        }
        eye(leftEyePoints, "left", outerIsMaxU: true)
        eye(rightEyePoints, "right", outerIsMaxU: false)

        // Brows: five points from the outer end inwards.
        func brow(_ points: [CGPoint], _ side: String, outerIsMaxU: Bool) {
            let sorted = points.sorted { outerIsMaxU ? u($0) > u($1) : u($0) < u($1) }
            for (k, p) in resample(sorted, count: 5).enumerated() { out["\(side)Brow\(k)"] = p }
        }
        brow(leftBrowPoints, "left", outerIsMaxU: true)
        brow(rightBrowPoints, "right", outerIsMaxU: false)

        // Nose: crest from between the eyes to the tip; wings from the outline's extremes.
        let crest = landmarks[noseCrest].sorted { v($0) < v($1) }
        for (k, p) in crest.enumerated() where k < 5 { out["nose\(k)"] = p }
        let outline = Array(landmarks[nose])
        if let tip = out["nose4"], let leftWing = outline.max(by: { u($0) < u($1) }), let rightWing = outline.min(by: { u($0) < u($1) }) {
            out["leftNose0"] = leftWing
            out["rightNose0"] = rightWing
            out["leftNose1"] = CGPoint(x: (leftWing.x + tip.x) / 2, y: (leftWing.y + tip.y) / 2)
            out["rightNose1"] = CGPoint(x: (rightWing.x + tip.x) / 2, y: (rightWing.y + tip.y) / 2)
        }

        // Jaw: each half of the contour from the ear down, six points, then the chin.
        var jaw = Array(landmarks[contour])
        if let first = jaw.first, let last = jaw.last, u(first) < u(last) { jaw.reverse() }   // start at the subject's left
        if jaw.count == 17 {
            let leftHalf = Array(jaw[0...8]), rightHalf = Array(jaw[8...16].reversed())
            for k in 0..<6 {
                out["leftJaw\(k + 2)"] = sample(leftHalf, at: CGFloat(k) / 6)
                out["rightJaw\(k + 2)"] = sample(rightHalf, at: CGFloat(k) / 6)
            }
            out["jawMid"] = jaw[8]
        }

        // Lips: split each loop at its corners into an upper and a lower line, both run right → left.
        func lipLines(_ loop: [CGPoint]) -> (upper: [CGPoint], lower: [CGPoint])? {
            guard loop.count >= 4,
                  let leftCorner = loop.indices.max(by: { u(loop[$0]) < u(loop[$1]) }),
                  let rightCorner = loop.indices.min(by: { u(loop[$0]) < u(loop[$1]) }), leftCorner != rightCorner else { return nil }
            let n = loop.count
            var forward: [CGPoint] = [], backward: [CGPoint] = []
            var i = rightCorner
            while true { forward.append(loop[i]); if i == leftCorner { break }; i = (i + 1) % n }
            i = rightCorner
            while true { backward.append(loop[i]); if i == leftCorner { break }; i = (i + n - 1) % n }
            func meanV(_ line: [CGPoint]) -> CGFloat { line.reduce(0) { $0 + v($1) } / CGFloat(line.count) }
            return meanV(forward) <= meanV(backward) ? (forward, backward) : (backward, forward)
        }
        if let (upper, lower) = lipLines(lips) {
            let names = ["rightMouthCorner", "rightUpperLipTop0", "rightUpperLipTop1", "upperLipTopMid", "leftUpperLipTop1", "leftUpperLipTop0", "leftMouthCorner"]
            for (k, name) in names.enumerated() { out[name] = sample(upper, at: CGFloat(k) / 6) }
            let lowerNames = ["rightLowerLipBottom0", "rightLowerLipBottom1", "lowerLipBottomMid", "leftLowerLipBottom1", "leftLowerLipBottom0"]
            for (k, name) in lowerNames.enumerated() { out[name] = sample(lower, at: CGFloat(k + 1) / 6) }
        }
        if let (upper, lower) = lipLines(Array(landmarks[innerLips])) {
            let names = ["rightMiddleLip", "rightUpperLipBottom1", "upperLipBottomMid", "leftUpperLipBottom1", "leftMiddleLip"]
            for (k, name) in names.enumerated() { out[name] = sample(upper, at: CGFloat(k) / 4) }
            let lowerNames = ["rightLowerLipTop0", "lowerLipTopMid", "leftLowerLipTop0"]
            for (k, name) in lowerNames.enumerated() { out[name] = sample(lower, at: CGFloat(k + 1) / 4) }
        }
        return out
    }

    /// The point a fraction of the way along a polyline, by length.
    static func sample(_ line: [CGPoint], at fraction: CGFloat) -> CGPoint {
        guard line.count > 1 else { return line.first ?? .zero }
        var lengths: [CGFloat] = [0]
        for i in 1..<line.count { lengths.append(lengths[i - 1] + hypot(line[i].x - line[i - 1].x, line[i].y - line[i - 1].y)) }
        let target = min(max(fraction, 0), 1) * lengths[line.count - 1]
        for i in 1..<line.count where lengths[i] >= target {
            let span = lengths[i] - lengths[i - 1]
            let t = span > 1e-9 ? (target - lengths[i - 1]) / span : 0
            return CGPoint(x: line[i - 1].x + (line[i].x - line[i - 1].x) * t, y: line[i - 1].y + (line[i].y - line[i - 1].y) * t)
        }
        return line[line.count - 1]
    }

    static func resample(_ line: [CGPoint], count: Int) -> [CGPoint] {
        (0..<count).map { sample(line, at: CGFloat($0) / CGFloat(max(1, count - 1))) }
    }
}
