//
//  CanonicalFace.swift
//  CostumeCore
//
//  A plausible face in Vision's 76-point layout (the same one
//  PoseioscShared.FaceLandmarks.canonical gives the test sender), for
//  tests and for generating example characters: interocular units, origin
//  at the midpoint of the pupils, y down, the subject's left at +x.
//

import CoreGraphics
import Foundation

public enum CanonicalFace {
    public static func points(mouthOpen: CGFloat = 0.1) -> [CGPoint] {
        var p: [CGPoint] = []
        func eye(_ cx: CGFloat, _ outer: CGFloat) {
            let hw: CGFloat = 0.22, hh: CGFloat = 0.09
            p += [CGPoint(x: cx + outer * hw, y: 0), CGPoint(x: cx + outer * hw * 0.45, y: -hh), CGPoint(x: cx - outer * hw * 0.45, y: -hh),
                  CGPoint(x: cx - outer * hw, y: 0), CGPoint(x: cx - outer * hw * 0.45, y: hh), CGPoint(x: cx + outer * hw * 0.45, y: hh)]
            p.append(CGPoint(x: cx, y: 0))
        }
        eye(0.5, 1); eye(-0.5, -1)
        func brow(_ cx: CGFloat, _ outer: CGFloat) {
            for i in 0..<6 { let f = CGFloat(i) / 5; p.append(CGPoint(x: cx + outer * (0.32 - 0.64 * f), y: -0.30 - sin(f * .pi) * 0.07)) }
        }
        brow(0.5, 1); brow(-0.5, -1)
        let my: CGFloat = 1.05, mw: CGFloat = 0.42
        p.append(CGPoint(x: mw, y: my))
        for i in 1...6 { let f = CGFloat(i) / 7; p.append(CGPoint(x: mw * (1 - 2 * f), y: my - (0.12 + mouthOpen * 0.15) * sin(f * .pi))) }
        p.append(CGPoint(x: -mw, y: my))
        for i in 1...6 { let f = CGFloat(i) / 7; p.append(CGPoint(x: -mw * (1 - 2 * f), y: my + (0.16 + mouthOpen * 0.85) * sin(f * .pi))) }
        p += [CGPoint(x: mw * 0.7, y: my), CGPoint(x: 0, y: my - mouthOpen * 0.1), CGPoint(x: -mw * 0.7, y: my),
              CGPoint(x: -mw * 0.35, y: my + mouthOpen * 0.75), CGPoint(x: 0, y: my + mouthOpen * 0.9), CGPoint(x: mw * 0.35, y: my + mouthOpen * 0.75)]
        p += [CGPoint(x: 0.10, y: 0.15), CGPoint(x: 0.16, y: 0.50), CGPoint(x: 0.26, y: 0.62), CGPoint(x: 0.12, y: 0.72),
              CGPoint(x: -0.12, y: 0.72), CGPoint(x: -0.26, y: 0.62), CGPoint(x: -0.16, y: 0.50), CGPoint(x: -0.10, y: 0.15)]
        p += [CGPoint(x: 0, y: 0.05), CGPoint(x: 0, y: 0.20), CGPoint(x: 0, y: 0.35), CGPoint(x: 0, y: 0.50), CGPoint(x: 0, y: 0.62)]
        for i in 0..<17 { let a = CGFloat(i) / 16 * .pi; p.append(CGPoint(x: cos(a) * 1.05, y: 0.10 + sin(a) * (1.45 + mouthOpen * 0.3))) }
        return p
    }
}
