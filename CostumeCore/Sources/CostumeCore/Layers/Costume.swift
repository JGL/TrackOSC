//
//  Costume.swift
//  CostumeCore
//
//  A parsed SVG turned into rig layers: each named top-level layer (or
//  named group anywhere) with its shapes in document space, bounding box,
//  art axis (from a `pivot` child or the box) and role.
//

import CoreGraphics
import Foundation

public struct CostumeLayer: @unchecked Sendable, Identifiable {
    public var id: Int
    public var name: LayerName
    public var shapes: [SVGShape]
    public var boundingBox: CGRect
    /// Explicit axis from a `pivot` child (start, end), in document space.
    public var pivot: (CGPoint, CGPoint)?
    /// Every point of the `pivot` line (limbs use three: root, joint, tip).
    public var pivotPoints: [CGPoint] = []
    public var label: String
    /// For whole-limb layers: the art bound to its bending chain.
    public var limb: LimbSkin?
    /// For `.dangle` layers: the art bound to the chain it hangs on.
    public var dangle: DangleSkin?

    /// The art axis: the pivot, else the box's vertical (top→bottom) or horizontal (left→right) midline.
    public func axis(horizontal: Bool) -> (CGPoint, CGPoint) {
        if let pivot { return pivot }
        let b = boundingBox
        return horizontal
            ? (CGPoint(x: b.minX, y: b.midY), CGPoint(x: b.maxX, y: b.midY))
            : (CGPoint(x: b.midX, y: b.minY), CGPoint(x: b.midX, y: b.maxY))
    }
}

public struct Costume: @unchecked Sendable {
    public var name: String
    public var document: SVGDocument
    public var layers: [CostumeLayer]
    public var warnings: [String]
    /// Guides by name (`guide:torso` → its axis), never drawn.
    public var guides: [String: (CGPoint, CGPoint)]

    public init(name: String, document: SVGDocument) {
        self.name = name
        self.document = document
        var layers: [CostumeLayer] = []
        var guides: [String: (CGPoint, CGPoint)] = [:]
        var warnings = document.warnings
        var nextID = 0

        func polyline(of node: SVGNode) -> [CGPoint]? {
            guard let path = node.allShapes.first?.path else { return nil }
            var points: [CGPoint] = []
            path.applyWithBlock { element in
                switch element.pointee.type {
                case .moveToPoint, .addLineToPoint: points.append(element.pointee.points[0])
                case .addQuadCurveToPoint: points.append(element.pointee.points[1])
                case .addCurveToPoint: points.append(element.pointee.points[2])
                default: break
                }
            }
            guard points.count >= 2 else { return nil }
            return points
        }
        func endpoints(of node: SVGNode) -> (CGPoint, CGPoint)? {
            polyline(of: node).map { ($0[0], $0[$0.count - 1]) }
        }

        func visit(_ node: SVGNode) {
            if let label = node.label, let name = LayerName.parse(label) {
                switch name.role {
                case .guide(let guideName):
                    // Guides are usually hidden in the drawing; read them anyway.
                    let wasHidden = node.isHidden
                    node.isHidden = false
                    if let e = endpoints(of: node) { guides[guideName] = e } else { warnings.append("guide:\(guideName) needs a two-point line.") }
                    node.isHidden = wasHidden
                    return
                case .pivot:
                    return   // handled by its parent
                default:
                    if node.isHidden { return }
                    // Shapes of this layer, excluding pivot children; pivot from a child named pivot.
                    var pivot: (CGPoint, CGPoint)?
                    var pivotPoints: [CGPoint] = []
                    var shapes: [SVGShape] = []
                    func collect(_ n: SVGNode, opacity: CGFloat) {
                        if n.isHidden { return }
                        if let l = n.label, let child = LayerName.parse(l), child.role == .pivot {
                            if let line = polyline(of: n) {
                                pivot = (line[0], line[line.count - 1])
                                pivotPoints = line
                            } else { warnings.append("pivot in \u{201C}\(label)\u{201D} needs a two-point line.") }
                            return
                        }
                        if let shape = n.shape {
                            var s = shape
                            s.style.opacity *= opacity
                            shapes.append(s)
                        }
                        for c in n.children { collect(c, opacity: opacity * n.opacity) }
                    }
                    collect(node, opacity: 1)
                    let box = shapes.reduce(CGRect.null) { $0.union($1.path.boundingBoxOfPath) }
                    if shapes.isEmpty { warnings.append("\u{201C}\(label)\u{201D} has no drawable shapes.") ; return }
                    var layer = CostumeLayer(id: nextID, name: name, shapes: shapes, boundingBox: box, pivot: pivot, pivotPoints: pivotPoints, label: label)
                    if case .limb(_, let side) = name.role {
                        let (skin, notes) = LimbSkin.build(shapes: shapes, boundingBox: box, pivotPoints: pivotPoints, side: side, label: label)
                        layer.limb = skin
                        warnings.append(contentsOf: notes)
                        if name.isAttachment {
                            warnings.append("\u{201C}\(label)\u{201D}: a whole limb cannot dangle or spring. Hang things on bone:upperArm, bone:forearm, bone:thigh or bone:shin instead.")
                        }
                    } else if name.flags.contains(.dangle) {
                        layer.dangle = DangleSkin.build(shapes: shapes, boundingBox: box, pivotPoints: pivotPoints, tuning: name.tuning)
                    }
                    layers.append(layer)
                    nextID += 1
                    return
                }
            }
            if node.isHidden { return }
            // Not a rig layer: a group keeps looking inside for named children;
            // shapes (and groups without any named descendants) are scenery.
            if node.kind == .group, node.children.contains(where: { hasNamedDescendant($0) }) {
                for child in node.children { visit(child) }
            } else {
                let shapes = node.allShapes
                guard !shapes.isEmpty else { return }
                let box = shapes.reduce(CGRect.null) { $0.union($1.path.boundingBoxOfPath) }
                layers.append(CostumeLayer(id: nextID, name: LayerName(role: .scenery, flags: [], original: node.label ?? ""), shapes: shapes, boundingBox: box, pivot: nil, label: node.label ?? "scenery"))
                nextID += 1
            }
        }
        func hasNamedDescendant(_ node: SVGNode) -> Bool {
            if let label = node.label, LayerName.parse(label) != nil { return true }
            return node.children.contains { hasNamedDescendant($0) }
        }
        for child in document.root.children { visit(child) }
        // Attachments ride on the main layer of their role; say so when there is none.
        for layer in layers where layer.name.isAttachment {
            if case .limb = layer.name.role { continue }
            if !layers.contains(where: { $0.name.role == layer.name.role && !$0.name.isAttachment }) {
                warnings.append("\u{201C}\(layer.label)\u{201D} has no plain layer of the same name to ride on, so it is placed on its own.")
            }
        }
        self.layers = layers
        self.guides = guides
        self.warnings = warnings
    }

    public func layers(with role: LayerRole) -> [CostumeLayer] { layers.filter { $0.name.role == role } }

    /// The layer of a role that others ride on: the first that is not itself an attachment.
    public func mainLayer(_ role: LayerRole) -> CostumeLayer? {
        layers.first { $0.name.role == role && !$0.name.isAttachment }
    }

    public var hasProps: Bool { layers.contains { if case .prop = $0.name.role { return true } else { return false } } }

    /// What the costume can do, for the library and the inspector.
    public var summary: String {
        var parts: [String] = []
        let limbs = layers.filter { if case .limb = $0.name.role { return true } else { return false } }.count
        if limbs > 0 { parts.append("\(limbs) bending \(limbs == 1 ? "limb" : "limbs")") }
        let bones = layers.filter { if case .bone = $0.name.role { return true } else { return false } }.count
        if bones > 0 { parts.append("\(bones) body \(bones == 1 ? "part" : "parts")") }
        if layers.contains(where: { $0.name.role == .head }) { parts.append("head") }
        let faces = layers.filter { if case .face = $0.name.role { return true } else { return false } }.count
        if faces > 0 { parts.append("\(faces) face \(faces == 1 ? "part" : "parts")") }
        let hands = layers.filter { if case .hand = $0.name.role { return true } else { return false } }.count
        if hands > 0 { parts.append("\(hands) hand \(hands == 1 ? "part" : "parts")") }
        let physical = layers.filter { !$0.name.flags.isDisjoint(with: [.dangle, .spring]) }.count
        if physical > 0 { parts.append("\(physical) swinging or springy") }
        let props = layers.filter { if case .prop = $0.name.role { return true } else { return false } }.count
        if props > 0 { parts.append("\(props) loose \(props == 1 ? "prop" : "props")") }
        let scenery = layers.filter { $0.name.role == .scenery }.count
        if scenery > 0 { parts.append("\(scenery) scenery") }
        return parts.isEmpty ? "no rig layers" : parts.joined(separator: ", ")
    }
}

/// A whole-limb layer's art, subdivided where it bends and bound to the limb's chain.
public struct LimbSkin: @unchecked Sendable {
    public var rest: LimbRest
    public var shapes: [SkinnedShape]

    /// Rest joints come from a three-point `pivot` (root, joint, tip), a
    /// two-point one (joint in the middle) or, failing that, the box's
    /// midline: top to bottom, or for a limb drawn sideways from the
    /// body outwards (the subject's left is on the picture's right).
    static func build(shapes: [SVGShape], boundingBox box: CGRect, pivotPoints: [CGPoint], side: Side, label: String) -> (LimbSkin, [String]) {
        var notes: [String] = []
        var joints: [CGPoint]
        func mid(_ a: CGPoint, _ b: CGPoint) -> CGPoint { CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2) }
        switch pivotPoints.count {
        case 3:
            joints = pivotPoints
        case 2:
            joints = [pivotPoints[0], mid(pivotPoints[0], pivotPoints[1]), pivotPoints[1]]
        case let n where n > 3:
            // First, the vertex nearest half way along, last.
            var lengths: [CGFloat] = [0]
            for i in 1..<n { lengths.append(lengths[i - 1] + hypot(pivotPoints[i].x - pivotPoints[i - 1].x, pivotPoints[i].y - pivotPoints[i - 1].y)) }
            let half = lengths[n - 1] / 2
            let middle = (1..<(n - 1)).min { abs(lengths[$0] - half) < abs(lengths[$1] - half) } ?? 1
            joints = [pivotPoints[0], pivotPoints[middle], pivotPoints[n - 1]]
            notes.append("pivot in \u{201C}\(label)\u{201D} has \(n) points; a limb uses three (root, joint, tip).")
        default:
            if box.width > box.height * 1.2 {
                let rootAtMinX = side == .left
                let a = CGPoint(x: rootAtMinX ? box.minX : box.maxX, y: box.midY)
                let b = CGPoint(x: rootAtMinX ? box.maxX : box.minX, y: box.midY)
                joints = [a, mid(a, b), b]
                notes.append("\u{201C}\(label)\u{201D} is drawn sideways with no pivot; its joints were guessed. Add a three-point pivot line (root, joint, tip).")
            } else {
                let a = CGPoint(x: box.midX, y: box.minY), b = CGPoint(x: box.midX, y: box.maxY)
                joints = [a, mid(a, b), b]
            }
        }
        let spine = [BoneSegment(joints[0], joints[1]), BoneSegment(joints[1], joints[2])]
        let flats = shapes.map { FlatPath($0.path) }
        var halfWidth: CGFloat = 0
        for flat in flats {
            for index in flat.anchors {
                let p = flat.points[index]
                halfWidth = max(halfWidth, min(spine[0].distance(to: p), spine[1].distance(to: p)))
            }
        }
        let rest = LimbRest(joints: joints, halfWidth: halfWidth)
        let minChord = max(1.5, rest.radius / 4)
        var skinned: [SkinnedShape] = []
        var pointCount = 0
        for (shape, flat) in zip(shapes, flats) {
            let bound = ChainBinder.bind(flat, nodes: rest.nodes, maxBlend: rest.radius, minChord: minChord)
            pointCount += bound.flat.points.count
            skinned.append(SkinnedShape(flat: bound.flat, style: shape.style, binding: bound.binding))
        }
        if pointCount > 6000 {
            notes.append("\u{201C}\(label)\u{201D} is very detailed (\(pointCount) points after subdividing); it may be slow to bend.")
        }
        return (LimbSkin(rest: rest, shapes: skinned), notes)
    }
}

/// A `.dangle` layer's art bound to the chain it hangs on. The chain is
/// the layer's `pivot` line (first point pinned), or the middle of its
/// box from top to bottom, resampled into evenly spaced points.
public struct DangleSkin: @unchecked Sendable {
    /// Chain points in document space, the pin first.
    public var nodes: [CGPoint]
    /// Distances between consecutive points (document space).
    public var lengths: [CGFloat]
    public var halfWidth: CGFloat
    public var shapes: [SkinnedShape]

    static func build(shapes: [SVGShape], boundingBox box: CGRect, pivotPoints: [CGPoint], tuning: LayerTuning) -> DangleSkin {
        let line = pivotPoints.count >= 2 ? pivotPoints : [CGPoint(x: box.midX, y: box.minY), CGPoint(x: box.midX, y: box.maxY)]
        var length: CGFloat = 0
        for i in 1..<line.count { length += hypot(line[i].x - line[i - 1].x, line[i].y - line[i - 1].y) }
        let spine = ChainBinder.bones(line)
        let flats = shapes.map { FlatPath($0.path) }
        var halfWidth: CGFloat = 0
        for flat in flats {
            for index in flat.anchors { halfWidth = max(halfWidth, spine.map { $0.distance(to: flat.points[index]) }.min() ?? 0) }
        }
        // About one point per half-width of art, between three and twelve, unless the name says.
        let natural = Int((length / max(halfWidth, length / 12, 1)).rounded())
        let count = min(max(tuning.nodes ?? natural, 3), 24)
        let nodes = DangleChain.resample(line, count: tuning.nodes == nil ? min(count, 12) : count)
        let lengths = zip(nodes, nodes.dropFirst()).map { hypot($1.x - $0.x, $1.y - $0.y) }
        let segment = max(lengths.min() ?? 1, 1e-3)
        let skinned = zip(shapes, flats).map { shape, flat -> SkinnedShape in
            let bound = ChainBinder.bind(flat, nodes: nodes, maxBlend: segment / 2, minChord: max(1.5, segment / 4))
            return SkinnedShape(flat: bound.flat, style: shape.style, binding: bound.binding)
        }
        return DangleSkin(nodes: nodes, lengths: lengths, halfWidth: halfWidth, shapes: skinned)
    }
}
