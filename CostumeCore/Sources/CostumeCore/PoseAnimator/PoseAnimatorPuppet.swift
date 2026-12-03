//
//  PoseAnimatorPuppet.swift
//  CostumeCore
//
//  A character in Pose Animator's SVG format, loaded as it is: a group
//  whose name starts with `skeleton` holds the named joint circles, a
//  group whose name starts with `illustration` holds the art. Every point
//  of every path (anchors and curve handles) is bound to the bones of the
//  nearest bone group with 1/d² weights, exactly as their
//  illustrationGen/illustration.js does. Sub-groups that carry their own
//  copies of keypoints bind to "secondary" bones that ride on the main
//  ones. Three small departures, all on the side of drawing more:
//  sub-groups without keypoints are drawn (theirs drops them), weights
//  under 0.2 % are pruned, and stroke widths follow the figure's scale.
//

import CoreGraphics
import Foundation

public struct PoseAnimatorPuppet: @unchecked Sendable {
    public struct Bone: Sendable {
        public var a: Int            // keypoint indices (primary, then secondary)
        public var b: Int
        public var group: PoseAnimatorSkeleton.Group
        public var isSecondary: Bool
    }

    /// A keypoint copied into a sub-group: it rides on its namesake and the nose tip.
    public struct SecondaryKeypoint: Sendable {
        public var parent: Int       // primary keypoint index
        public var map: RelativeMap  // relative to (parent, nose4) at rest
    }

    public struct Shape: @unchecked Sendable {
        public var skinned: SkinnedShape
        /// (bone, mean weight) for the bones this shape leans on.
        public var boneWeights: [(bone: Int, weight: CGFloat)]
        /// Share of the shape's weight on face bones (for stroke scale).
        public var faceShare: CGFloat
        public var group: PoseAnimatorSkeleton.Group
    }

    public var name: String
    public var viewBox: CGRect
    public var warnings: [String]
    /// Rest positions of the primary keypoints (`PoseAnimatorSkeleton.allPoints` order); nil when the file lacks one.
    public var restPoints: [CGPoint?]
    public var secondary: [SecondaryKeypoint]
    public var secondaryRest: [CGPoint]
    public var bones: [Bone]
    public var restBones: [BoneSegment]
    public var shapes: [Shape]
    public var scenery: [SVGShape]

    public var primaryCount: Int { PoseAnimatorSkeleton.allPoints.count }

    public func restPoint(_ name: String) -> CGPoint? {
        PoseAnimatorSkeleton.indexByName[name].flatMap { restPoints[$0] }
    }

    public var hasFace: Bool { bones.contains { $0.group == .face && !$0.isSecondary } }

    public var summary: String {
        let body = shapes.filter { $0.group != .face }.count, face = shapes.filter { $0.group == .face }.count
        return "Pose Animator character: \(body) body \(body == 1 ? "path" : "paths"), \(face) face \(face == 1 ? "path" : "paths"), \(bones.count) bones"
    }

    /// The skeleton and illustration groups of a document, if it is a Pose Animator character.
    static func groups(in document: SVGDocument) -> (skeleton: SVGNode, illustration: SVGNode)? {
        var skeleton: SVGNode?, illustration: SVGNode?
        func walk(_ node: SVGNode) {
            if node.kind == .group, let label = node.label?.lowercased() {
                if skeleton == nil, label.hasPrefix("skeleton") { skeleton = node; return }
                if illustration == nil, label.hasPrefix("illustration") { illustration = node; return }
            }
            for child in node.children { walk(child) }
        }
        walk(document.root)
        guard let skeleton, let illustration else { return nil }
        let names = Set(keypoints(under: skeleton).keys)
        guard PoseAnimatorSkeleton.bodyJoints.allSatisfy(names.contains) else { return nil }
        return (skeleton, illustration)
    }

    /// Named keypoints below a node: name → centre of the element's box (hidden elements included).
    static func keypoints(under node: SVGNode) -> [String: CGPoint] {
        var out: [String: CGPoint] = [:]
        func walk(_ n: SVGNode) {
            if let shape = n.shape, let label = n.label, let name = PoseAnimatorSkeleton.pointName(for: label), out[name] == nil {
                let box = shape.path.boundingBoxOfPath
                if !box.isNull { out[name] = CGPoint(x: box.midX, y: box.midY) }
            }
            for child in n.children { walk(child) }
        }
        walk(node)
        return out
    }

    public init?(name: String, document: SVGDocument) {
        guard let (skeletonNode, illustrationNode) = Self.groups(in: document) else { return nil }
        self.name = name
        viewBox = document.viewBox
        var warnings = document.warnings

        // Primary keypoints and bones.
        let found = Self.keypoints(under: skeletonNode)
        let all = PoseAnimatorSkeleton.allPoints
        var restPoints = all.map { found[$0] }
        var bones: [Bone] = []
        var restBones: [BoneSegment] = []
        var groupBones: [PoseAnimatorSkeleton.Group: [Int]] = [:]
        var primaryBoneByNames: [String: Int] = [:]
        for definition in PoseAnimatorSkeleton.bones {
            guard let ia = PoseAnimatorSkeleton.indexByName[definition.a], let ib = PoseAnimatorSkeleton.indexByName[definition.b],
                  let pa = restPoints[ia], let pb = restPoints[ib] else { continue }
            primaryBoneByNames[definition.a + "-" + definition.b] = bones.count
            groupBones[definition.group, default: []].append(bones.count)
            bones.append(Bone(a: ia, b: ib, group: definition.group, isSecondary: false))
            restBones.append(BoneSegment(pa, pb))
        }
        if groupBones[.face] == nil { warnings.append("This character's skeleton has no face points, so its face will not move on its own.") }
        let nose4 = PoseAnimatorSkeleton.indexByName["nose4"].flatMap { restPoints[$0] }

        /// The bones of the group (or groups, on a tie) nearest to a point.
        func nearestGroupBones(_ p: CGPoint, _ rest: [BoneSegment]) -> [Int] {
            var best = CGFloat.greatestFiniteMagnitude
            var distances: [(PoseAnimatorSkeleton.Group, CGFloat)] = []
            for group in PoseAnimatorSkeleton.Group.allCases {
                guard let indices = groupBones[group], !indices.isEmpty else { continue }
                let d = indices.map { rest[$0].distance(to: p) }.min()!
                distances.append((group, d))
                best = min(best, d)
            }
            return distances.filter { $0.1 <= best }.flatMap { groupBones[$0.0] ?? [] }
        }

        var secondary: [SecondaryKeypoint] = []
        var secondaryRest: [CGPoint] = []
        var shapes: [Shape] = []

        func addShape(_ shape: SVGShape, candidates: (CGPoint, [BoneSegment]) -> [Int]) {
            guard shape.style.fill != nil || (shape.style.stroke != nil && shape.style.strokeWidth > 0) else { return }
            let flat = FlatPath(shape.path)
            guard !flat.points.isEmpty else { return }
            let rest = restBones
            let binding = ProximityBinder.bind(flat, bones: rest) { candidates($0, rest) }
            let means = binding.meanWeights(boneCount: rest.count, points: flat.anchors)
            let weights = means.enumerated().filter { $0.element > 1e-4 }.map { (bone: $0.offset, weight: $0.element) }
            guard !weights.isEmpty else { return }
            let faceShare = weights.filter { bones[$0.bone].group == .face }.reduce(0) { $0 + $1.weight }
            let group = bones[weights.max { $0.weight < $1.weight }!.bone].group
            shapes.append(Shape(skinned: SkinnedShape(flat: flat, style: shape.style, binding: binding), boneWeights: weights, faceShare: faceShare, group: group))
        }

        func isKeypoint(_ node: SVGNode) -> String? {
            guard node.shape != nil, let label = node.label else { return nil }
            return PoseAnimatorSkeleton.pointName(for: label)
        }

        /// Shapes below a group (not keypoints), with group opacity folded in.
        func art(under node: SVGNode) -> [SVGShape] {
            var out: [SVGShape] = []
            func walk(_ n: SVGNode, _ opacity: CGFloat) {
                if n.isHidden { return }
                if isKeypoint(n) != nil { return }
                if var shape = n.shape {
                    shape.style.opacity *= opacity
                    out.append(shape)
                }
                for child in n.children { walk(child, opacity * n.opacity) }
            }
            walk(node, 1)
            return out
        }

        for child in illustrationNode.children where !child.isHidden {
            if child.kind == .shape {
                if isKeypoint(child) != nil { continue }
                if let shape = child.shape { addShape(shape, candidates: nearestGroupBones) }
                continue
            }
            // A sub-group: its own keypoints make secondary bones for its paths.
            let own = Self.keypoints(under: child)
            var localIndex: [String: Int] = [:]
            var localBones: [Int] = []
            if !own.isEmpty, let nose4 {
                for definition in PoseAnimatorSkeleton.bones {
                    guard let pa = own[definition.a], let pb = own[definition.b],
                          let parentA = PoseAnimatorSkeleton.indexByName[definition.a], let parentB = PoseAnimatorSkeleton.indexByName[definition.b],
                          let restA = restPoints[parentA], let restB = restPoints[parentB] else { continue }
                    func keypoint(_ name: String, _ p: CGPoint, _ parent: Int, _ parentRest: CGPoint) -> Int {
                        if let existing = localIndex[name] { return existing }
                        let index = all.count + secondary.count
                        // A copy of the nose tip itself has no segment to ride on: use the jaw line instead (handled in the rig).
                        secondary.append(SecondaryKeypoint(parent: parent, map: RelativeMap(from: parentRest, to: nose4, point: p)))
                        secondaryRest.append(p)
                        localIndex[name] = index
                        return index
                    }
                    let ia = keypoint(definition.a, pa, parentA, restA), ib = keypoint(definition.b, pb, parentB, restB)
                    localBones.append(bones.count)
                    bones.append(Bone(a: ia, b: ib, group: definition.group, isSecondary: true))
                    restBones.append(BoneSegment(pa, pb))
                }
            }
            let shapesHere = art(under: child)
            if localBones.isEmpty {
                for shape in shapesHere { addShape(shape, candidates: nearestGroupBones) }
            } else {
                let pool = localBones
                for shape in shapesHere { addShape(shape) { _, _ in pool } }
            }
        }

        // Everything outside the two groups stays where it was drawn.
        var scenery: [SVGShape] = []
        func collectScenery(_ node: SVGNode, _ opacity: CGFloat) {
            if node === skeletonNode || node === illustrationNode || node.isHidden { return }
            if var shape = node.shape {
                shape.style.opacity *= opacity
                scenery.append(shape)
            }
            for child in node.children { collectScenery(child, opacity * node.opacity) }
        }
        collectScenery(document.root, 1)

        if shapes.isEmpty { warnings.append("The illustration group has nothing to draw.") }
        _ = primaryBoneByNames
        restPoints = restPoints.map { $0 }
        self.warnings = warnings
        self.restPoints = restPoints
        self.secondary = secondary
        self.secondaryRest = secondaryRest
        self.bones = bones
        self.restBones = restBones
        self.shapes = shapes
        self.scenery = scenery
    }
}
