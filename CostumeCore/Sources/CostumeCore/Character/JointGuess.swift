//
//  JointGuess.swift
//  CostumeCore
//
//  A first guess at where a drawing's sixteen joints are, from the shape
//  of its mask alone: the hands are where the mask reaches furthest to
//  each side, the feet where it reaches furthest down, the hips just above
//  where the legs part, and the rest by proportion, each pulled to the
//  middle of the limb it sits in. It is only a starting point: the maker
//  shows the joints as handles to drag.
//

import CoreGraphics
import Foundation

public enum JointGuess {
    /// "left" is the figure's own left, the viewer's right, as Animated Drawings has it.
    public static func template(mask: GrayBitmap) -> [ADJoint: CGPoint] {
        guard let box = mask.insideBounds else { return [:] }
        let w = mask.width
        let x0 = CGFloat(box.minX), x1 = CGFloat(box.maxX), y0 = CGFloat(box.minY), y1 = CGFloat(box.maxY)
        let height = max(1, y1 - y0), width = max(1, x1 - x0)
        func row(_ fraction: CGFloat) -> Int { min(max(Int(y0 + fraction * height), box.minY), box.maxY) }
        func inside(_ x: Int, _ y: Int) -> Bool { mask.isInside(x, y) }

        /// The run of inside pixels on a row that holds `x` (or is nearest to it).
        func run(y: Int, near x: CGFloat) -> (lo: Int, hi: Int)? {
            var best: (lo: Int, hi: Int)?
            var bestGap = CGFloat.infinity
            var start: Int?
            for column in box.minX...(box.maxX + 1) {
                let on = column <= box.maxX && inside(column, y)
                if on, start == nil { start = column }
                if !on, let s = start {
                    let gap = x < CGFloat(s) ? CGFloat(s) - x : (x > CGFloat(column - 1) ? x - CGFloat(column - 1) : 0)
                    if gap < bestGap { bestGap = gap; best = (s, column - 1) }
                    start = nil
                }
            }
            return best
        }
        /// The same down a column.
        func column(x: Int, near y: CGFloat) -> (lo: Int, hi: Int)? {
            var best: (lo: Int, hi: Int)?
            var bestGap = CGFloat.infinity
            var start: Int?
            for r in box.minY...(box.maxY + 1) {
                let on = r <= box.maxY && inside(x, r)
                if on, start == nil { start = r }
                if !on, let s = start {
                    let gap = y < CGFloat(s) ? CGFloat(s) - y : (y > CGFloat(r - 1) ? y - CGFloat(r - 1) : 0)
                    if gap < bestGap { bestGap = gap; best = (s, r - 1) }
                    start = nil
                }
            }
            return best
        }

        // The middle of the body: the middle of the widest run across the chest and the waist.
        var centre = (x0 + x1) / 2
        var halfTorso = width * 0.14
        var widths: [(centre: CGFloat, half: CGFloat)] = []
        for fraction in stride(from: CGFloat(0.42), through: 0.56, by: 0.02) {
            if let r = run(y: row(fraction), near: (x0 + x1) / 2) { widths.append((CGFloat(r.lo + r.hi) / 2, CGFloat(r.hi - r.lo) / 2)) }
        }
        if !widths.isEmpty {
            let sorted = widths.sorted { $0.half < $1.half }
            let median = sorted[sorted.count / 2]
            centre = median.centre
            halfTorso = max(4, median.half)
        }

        // The hips sit just above where the legs part: the first row down the middle that is outside the mask.
        var hipY = y0 + 0.62 * height
        var crotch: Int?
        for y in row(0.45)...box.maxY where !inside(Int(centre), y) {
            crotch = y
            break
        }
        if let crotch, CGFloat(crotch) < y0 + 0.85 * height { hipY = CGFloat(crotch) - 0.03 * height }
        let shoulderY = y0 + (hipY - y0) * 0.5
        // The head sits above the neck, the narrowest place between the top and the shoulders;
        // with no neck to be found, it is taken by proportion.
        var headY = y0 + min(0.16 * height, (hipY - y0) * 0.26)
        var widest: CGFloat = 0, narrowest = CGFloat.infinity, neckRow: Int?
        let top = box.minY, bottom = max(box.minY + 1, Int(shoulderY))
        for y in top...bottom {
            guard let r = run(y: y, near: centre) else { continue }
            let span = CGFloat(r.hi - r.lo + 1)
            if y < top + (bottom - top) * 2 / 3 { widest = max(widest, span) }
            if y > top + (bottom - top) / 3, span < narrowest { narrowest = span; neckRow = y }
        }
        if let neckRow, narrowest < 0.7 * widest { headY = (y0 + CGFloat(neckRow)) / 2 }

        var joints: [ADJoint: CGPoint] = [:]
        joints[.root] = CGPoint(x: centre, y: hipY)
        joints[.hip] = CGPoint(x: centre, y: hipY)
        joints[.torso] = CGPoint(x: centre, y: shoulderY)
        // The head: the middle of the mask's run a little way down from the top.
        var headX = centre
        if let r = run(y: Int(headY), near: centre) { headX = CGFloat(r.lo + r.hi) / 2 }
        joints[.neck] = CGPoint(x: headX, y: headY)

        for (sign, shoulder, elbow, hand, hip, knee, foot) in [
            (CGFloat(-1), ADJoint.right_shoulder, ADJoint.right_elbow, ADJoint.right_hand, ADJoint.right_hip, ADJoint.right_knee, ADJoint.right_foot),
            (CGFloat(1), .left_shoulder, .left_elbow, .left_hand, .left_hip, .left_knee, .left_foot),
        ] {
            let shoulderPoint = CGPoint(x: centre + sign * halfTorso * 0.85, y: shoulderY)
            joints[shoulder] = shoulderPoint

            // The hand: the mask's furthest reach to this side, above the hips.
            var reach = centre, sumY: CGFloat = 0, count: CGFloat = 0
            for y in box.minY...max(box.minY, Int(hipY)) {
                if sign < 0 {
                    for x in box.minX...Int(centre) where inside(x, y) { reach = min(reach, CGFloat(x)); break }
                } else {
                    for x in stride(from: box.maxX, through: Int(centre), by: -1) where inside(x, y) { reach = max(reach, CGFloat(x)); break }
                }
            }
            let band = max(3, width * 0.05)
            for y in box.minY...max(box.minY, Int(hipY)) {
                for x in stride(from: Int(reach), through: Int(reach - sign * band), by: sign < 0 ? 1 : -1) where inside(x, y) { sumY += CGFloat(y); count += 1 }
            }
            var handPoint: CGPoint
            if abs(reach - centre) > halfTorso * 1.35, count > 0 {
                handPoint = CGPoint(x: reach - sign * band * 0.6, y: sumY / count)
            } else {
                // No arm to be seen: let it hang beside the body.
                handPoint = CGPoint(x: centre + sign * halfTorso * 0.95, y: hipY - 0.04 * height)
            }
            if !inside(Int(handPoint.x), Int(handPoint.y)), let r = column(x: Int(handPoint.x), near: handPoint.y) { handPoint.y = CGFloat(r.lo + r.hi) / 2 }
            joints[hand] = handPoint
            // The elbow: half-way, in the middle of the arm there.
            var elbowPoint = CGPoint(x: (shoulderPoint.x + handPoint.x) / 2, y: (shoulderPoint.y + handPoint.y) / 2)
            if abs(handPoint.x - shoulderPoint.x) >= abs(handPoint.y - shoulderPoint.y) {
                if let r = column(x: Int(elbowPoint.x), near: elbowPoint.y), CGFloat(r.hi - r.lo) < 0.3 * height { elbowPoint.y = CGFloat(r.lo + r.hi) / 2 }
            } else if let r = run(y: Int(elbowPoint.y), near: elbowPoint.x), CGFloat(r.hi - r.lo) < 0.3 * width {
                elbowPoint.x = CGFloat(r.lo + r.hi) / 2
            }
            joints[elbow] = elbowPoint

            // The foot: the middle of whatever the mask has on this side near the bottom.
            let hipPoint = CGPoint(x: centre + sign * halfTorso * 0.5, y: hipY)
            joints[hip] = hipPoint
            var sumX: CGFloat = 0, n: CGFloat = 0
            for y in row(0.93)...box.maxY {
                for x in box.minX...box.maxX where inside(x, y) && (CGFloat(x) - centre) * sign > 0 { sumX += CGFloat(x); n += 1 }
            }
            var footPoint = CGPoint(x: n > 0 ? sumX / n : centre + sign * halfTorso * 0.6, y: y1 - 0.04 * height)
            // Both feet on one side (a figure walking): fall back on the hip's side of the middle.
            if n == 0, let r = run(y: Int(footPoint.y), near: footPoint.x) { footPoint.x = CGFloat(r.lo + r.hi) / 2 }
            joints[foot] = footPoint
            var kneePoint = CGPoint(x: (hipPoint.x + footPoint.x) / 2, y: (hipPoint.y + footPoint.y) / 2)
            if let r = run(y: Int(kneePoint.y), near: kneePoint.x), CGFloat(r.hi - r.lo) < 0.3 * width { kneePoint.x = CGFloat(r.lo + r.hi) / 2 }
            joints[knee] = kneePoint
            // The hip itself, in the middle of the top of the leg when the legs are apart.
            if crotch != nil, let r = run(y: min(box.maxY, Int(hipY + 0.05 * height)), near: kneePoint.x), CGFloat(r.hi - r.lo) < 0.3 * width {
                joints[hip] = CGPoint(x: CGFloat(r.lo + r.hi) / 2, y: hipY)
            }
        }
        _ = w
        return joints
    }

    /// What a person should look at before saving: joints off the drawing, and so on.
    public static func warnings(joints: [ADJoint: CGPoint], mask: GrayBitmap) -> [String] {
        var out: [String] = []
        let missing = ADJoint.allCases.filter { joints[$0] == nil }
        if !missing.isEmpty { out.append("Missing joints: \(missing.map(\.label).joined(separator: ", ")).") }
        let reach = max(3, Int(0.03 * CGFloat(mask.height)))
        let area = CharacterMesh.Area(mask)
        let outside = ADJoint.allCases.filter { joint in
            guard joint != .root, let p = joints[joint] else { return false }
            return area.count(Int(p.x) - reach, Int(p.y) - reach, Int(p.x) + reach + 1, Int(p.y) + reach + 1) == 0
        }
        if !outside.isEmpty { out.append("Off the drawing: \(outside.map(\.label).joined(separator: ", ")).") }
        if let l = joints[.left_shoulder], let r = joints[.right_shoulder], l.x < r.x {
            out.append("The left shoulder is on the left of the picture. A figure facing you has its left on your right: try Swap Left and Right.")
        }
        if MaskTools.components(mask).count > 1 { out.append("The mask is in several pieces; only the largest will be used.") }
        return out
    }

    /// Exchange every left joint with its right.
    public static func swappingSides(_ joints: [ADJoint: CGPoint]) -> [ADJoint: CGPoint] {
        var out = joints
        for (l, r) in [(ADJoint.left_shoulder, ADJoint.right_shoulder), (.left_elbow, .right_elbow), (.left_hand, .right_hand),
                       (.left_hip, .right_hip), (.left_knee, .right_knee), (.left_foot, .right_foot)] {
            out[l] = joints[r]
            out[r] = joints[l]
        }
        return out
    }
}
