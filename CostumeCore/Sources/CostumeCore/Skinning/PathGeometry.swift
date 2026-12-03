//
//  PathGeometry.swift
//  CostumeCore
//
//  A CGPath opened up into verbs over one point array, so the points can
//  be bound to bones, moved and put back together. Quadratic curves are
//  raised to cubics (exactly); the implicit closing edge of a subpath is
//  kept implicit until something needs to subdivide it.
//

import CoreGraphics
import Foundation

public struct FlatPath: Sendable, Equatable {
    public enum Verb: UInt8, Sendable { case move, line, cubic, close }

    public var verbs: [Verb] = []
    /// move: 1 point, line: 1, cubic: 3 (control 1, control 2, end), close: 0.
    public var points: [CGPoint] = []

    public init() {}

    public init(_ path: CGPath) {
        var verbs: [Verb] = []
        var points: [CGPoint] = []
        var current = CGPoint.zero
        var start = CGPoint.zero
        path.applyWithBlock { element in
            let e = element.pointee
            switch e.type {
            case .moveToPoint:
                verbs.append(.move); points.append(e.points[0])
                current = e.points[0]; start = current
            case .addLineToPoint:
                verbs.append(.line); points.append(e.points[0])
                current = e.points[0]
            case .addQuadCurveToPoint:
                let c = e.points[0], p = e.points[1]
                verbs.append(.cubic)
                points.append(CGPoint(x: current.x + (c.x - current.x) * 2 / 3, y: current.y + (c.y - current.y) * 2 / 3))
                points.append(CGPoint(x: p.x + (c.x - p.x) * 2 / 3, y: p.y + (c.y - p.y) * 2 / 3))
                points.append(p)
                current = p
            case .addCurveToPoint:
                verbs.append(.cubic)
                points.append(e.points[0]); points.append(e.points[1]); points.append(e.points[2])
                current = e.points[2]
            case .closeSubpath:
                verbs.append(.close)
                current = start
            @unknown default:
                break
            }
        }
        self.verbs = verbs
        self.points = points
    }

    /// The path again, optionally with every point replaced (same count and order).
    public func cgPath(points replacement: [CGPoint]? = nil) -> CGPath {
        let pts = replacement ?? points
        let path = CGMutablePath()
        var i = 0
        for verb in verbs {
            switch verb {
            case .move: path.move(to: pts[i]); i += 1
            case .line: path.addLine(to: pts[i]); i += 1
            case .cubic: path.addCurve(to: pts[i + 2], control1: pts[i], control2: pts[i + 1]); i += 3
            case .close: path.closeSubpath()
            }
        }
        return path
    }

    /// For every point, the index (into `points`) of the on-curve point it
    /// belongs to: anchors are their own; a cubic's first control belongs
    /// to the point the curve starts from, its second to the curve's end.
    public var anchorIndices: [Int] {
        var out = [Int](repeating: 0, count: points.count)
        var i = 0
        var currentAnchor = 0
        var startAnchor = 0
        for verb in verbs {
            switch verb {
            case .move:
                out[i] = i; currentAnchor = i; startAnchor = i; i += 1
            case .line:
                out[i] = i; currentAnchor = i; i += 1
            case .cubic:
                out[i] = currentAnchor; out[i + 1] = i + 2; out[i + 2] = i + 2
                currentAnchor = i + 2; i += 3
            case .close:
                currentAnchor = startAnchor
            }
        }
        return out
    }

    /// Indices of the on-curve points, in order.
    public var anchors: [Int] {
        var out: [Int] = []
        var i = 0
        for verb in verbs {
            switch verb {
            case .move, .line: out.append(i); i += 1
            case .cubic: out.append(i + 2); i += 3
            case .close: break
            }
        }
        return out
    }

    /// Splits segments at their middles, recursively, wherever `needsSplit`
    /// says the piece between two on-curve points must be finer, down to
    /// `minChord` or `maxDepth`. Closing edges are made explicit when they
    /// need splitting. The shape drawn is unchanged.
    public func subdivided(minChord: CGFloat, maxDepth: Int, needsSplit: (CGPoint, CGPoint) -> Bool) -> FlatPath {
        var out = FlatPath()
        var i = 0
        var current = CGPoint.zero
        var start = CGPoint.zero

        func chord(_ a: CGPoint, _ b: CGPoint) -> CGFloat { hypot(a.x - b.x, a.y - b.y) }
        func mid(_ a: CGPoint, _ b: CGPoint) -> CGPoint { CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2) }

        func addLine(_ a: CGPoint, _ b: CGPoint, _ depth: Int) {
            if depth < maxDepth, chord(a, b) > minChord, needsSplit(a, b) {
                let m = mid(a, b)
                addLine(a, m, depth + 1)
                addLine(m, b, depth + 1)
            } else {
                out.verbs.append(.line); out.points.append(b)
            }
        }
        func addCubic(_ p0: CGPoint, _ c1: CGPoint, _ c2: CGPoint, _ p3: CGPoint, _ depth: Int) {
            if depth < maxDepth, chord(p0, p3) > minChord, needsSplit(p0, p3) {
                let a = mid(p0, c1), b = mid(c1, c2), c = mid(c2, p3)
                let d = mid(a, b), e = mid(b, c)
                let m = mid(d, e)
                addCubic(p0, a, d, m, depth + 1)
                addCubic(m, e, c, p3, depth + 1)
            } else {
                out.verbs.append(.cubic); out.points.append(c1); out.points.append(c2); out.points.append(p3)
            }
        }

        for verb in verbs {
            switch verb {
            case .move:
                out.verbs.append(.move); out.points.append(points[i])
                current = points[i]; start = current; i += 1
            case .line:
                addLine(current, points[i], 0)
                current = points[i]; i += 1
            case .cubic:
                addCubic(current, points[i], points[i + 1], points[i + 2], 0)
                current = points[i + 2]; i += 3
            case .close:
                if chord(current, start) > minChord, needsSplit(current, start) {
                    addLine(current, start, 0)
                }
                out.verbs.append(.close)
                current = start
            }
        }
        return out
    }
}
