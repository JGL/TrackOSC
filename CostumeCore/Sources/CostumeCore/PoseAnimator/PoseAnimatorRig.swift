//
//  PoseAnimatorRig.swift
//  CostumeCore
//
//  Drives a Pose Animator character from one tracked person: body
//  keypoints from the 17 joints, face keypoints from Vision's landmarks
//  (or, without them, laid out from the ears as Pose Animator does when
//  its face model is unsure), the live bones from those, and every path
//  rebuilt from its bones. Paths whose bones are mostly unseen fade out.
//

import CoreGraphics
import Foundation

/// A point worth showing on the debug overlay (derived face points and joints).
public struct DebugPoint: Sendable, Equatable {
    public enum Kind: Sendable { case left, right, centre }
    public var position: CGPoint
    public var kind: Kind
    /// Index 0 of its feature (outer eye corner, outer brow end…), drawn ringed.
    public var isFirst: Bool
}

public struct PoseAnimatorRig {
    public var fadeSeconds: CGFloat = 0.3
    /// Chirality hysteresis, as the layered rig's facing threshold.
    public var facingThreshold: CGFloat = 0.12

    private var lastPoints: [CGPoint?] = []
    private var boneScores: [CGFloat] = []
    private var shapeOpacities: [CGFloat] = []
    private var mirror: CGFloat = 1
    private var hasMirror = false
    private var bodyScale: CGFloat = 1
    private var faceScale: CGFloat = 1
    private var hasBodyScale = false, hasFaceScale = false
    private var faceSwapped = !VisionFaceMap.visionLeftIsSubjectLeft

    public init() {}

    /// True when the live skeleton is the mirror image of the drawn one (the art is drawn reflected).
    public var isMirrored: Bool { mirror < 0 }

    public mutating func reset() { self = PoseAnimatorRig(fadeSeconds: fadeSeconds, facingThreshold: facingThreshold) }

    private init(fadeSeconds: CGFloat, facingThreshold: CGFloat) {
        self.fadeSeconds = fadeSeconds
        self.facingThreshold = facingThreshold
    }

    public mutating func solve(puppet: PoseAnimatorPuppet, input: RigInput, deltaTime: CGFloat) -> (items: [DrawItem], liveGroups: Set<Int>, debug: [DebugPoint]) {
        let names = PoseAnimatorSkeleton.allPoints
        let index = PoseAnimatorSkeleton.indexByName
        let primary = names.count
        let total = primary + puppet.secondary.count
        if lastPoints.count != total { lastPoints = [CGPoint?](repeating: nil, count: total) }
        if boneScores.count != puppet.bones.count { boneScores = [CGFloat](repeating: 0, count: puppet.bones.count) }
        if shapeOpacities.count != puppet.shapes.count { shapeOpacities = [CGFloat](repeating: 0, count: puppet.shapes.count) }

        func joint(_ i: Int) -> CGPoint? { input.bodyVisible.indices.contains(i) && input.bodyVisible[i] ? input.body[i] : nil }
        func cross(_ a: CGPoint, _ b: CGPoint) -> CGFloat { a.x * b.y - a.y * b.x }
        func sub(_ a: CGPoint, _ b: CGPoint) -> CGPoint { CGPoint(x: a.x - b.x, y: a.y - b.y) }
        func mid(_ a: CGPoint, _ b: CGPoint) -> CGPoint { CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2) }
        func rest(_ name: String) -> CGPoint? { puppet.restPoint(name) }

        // Face landmarks, with left and right settled against the body when it shows.
        var landmarks: [CGPoint]? = (input.face?.landmarks.count ?? 0) >= 76 ? input.face!.landmarks : nil
        if let lm = landmarks {
            let l = lm[VisionFaceMap.leftPupil], r = lm[VisionFaceMap.rightPupil]
            let faceSide = sub(l, r)
            var bodySide: CGPoint?
            if let le = joint(BodyJoint.leftEar), let re = joint(BodyJoint.rightEar) { bodySide = sub(le, re) }
            else if let ls = joint(BodyJoint.leftShoulder), let rs = joint(BodyJoint.rightShoulder) { bodySide = sub(ls, rs) }
            if let bodySide, hypot(bodySide.x, bodySide.y) > 1, hypot(faceSide.x, faceSide.y) > 1 {
                let agreement = (faceSide.x * bodySide.x + faceSide.y * bodySide.y) / (hypot(faceSide.x, faceSide.y) * hypot(bodySide.x, bodySide.y))
                if agreement < -0.5 { faceSwapped = true } else if agreement > 0.5 { faceSwapped = false }
            }
            if hypot(faceSide.x, faceSide.y) < 1 { landmarks = nil }
        }

        // Chirality: is the live figure the mirror image of the drawing?
        let ls = joint(BodyJoint.leftShoulder), rs = joint(BodyJoint.rightShoulder)
        func chirality(_ left: CGPoint, _ right: CGPoint, _ down: CGPoint) -> CGFloat {
            let side = sub(right, left)
            let l = hypot(side.x, side.y) * hypot(down.x, down.y)
            return l > 1e-9 ? cross(side, down) / l : 0
        }
        var liveSign: CGFloat?, restSign: CGFloat?
        if let ls, let rs, let rls = rest("leftShoulder"), let rrs = rest("rightShoulder") {
            var down = CGPoint(x: 0, y: 1)
            if let lh = joint(BodyJoint.leftHip), let rh = joint(BodyJoint.rightHip) { down = sub(mid(lh, rh), mid(ls, rs)) }
            var restDown = CGPoint(x: 0, y: 1)
            if let rlh = rest("leftHip"), let rrh = rest("rightHip") { restDown = sub(mid(rlh, rrh), mid(rls, rrs)) }
            liveSign = chirality(ls, rs, down)
            restSign = chirality(rls, rrs, restDown)
        } else if let lm = landmarks, let (lp, rp) = VisionFaceMap.pupils(lm, swapSides: faceSwapped),
                  let rle = rest("leftEye0"), let rre = rest("rightEye0"), let chin = rest("jawMid") {
            let liveChin = lm[VisionFaceMap.contour.lowerBound + 8]
            liveSign = chirality(lp, rp, sub(liveChin, mid(lp, rp)))
            restSign = chirality(rle, rre, sub(chin, mid(rle, rre)))
        }
        if let liveSign, let restSign, abs(liveSign) > facingThreshold, abs(restSign) > 1e-6 {
            mirror = (liveSign > 0) == (restSign > 0) ? 1 : -1
            hasMirror = true
        }

        // Body keypoints: seen → live; lost → held; never seen → laid out from the shoulder line.
        var points = [CGPoint?](repeating: nil, count: total)
        var seen = [Bool](repeating: false, count: total)
        for (k, name) in PoseAnimatorSkeleton.bodyJoints.enumerated() {
            let i = index[name]!
            if let p = joint(PoseAnimatorSkeleton.bodyJointIndices[k]) {
                points[i] = p; seen[i] = true
            } else if let held = lastPoints[i] {
                points[i] = held
            } else if let ls, let rs, let rls = rest("leftShoulder"), let rrs = rest("rightShoulder"), let r = puppet.restPoints[i] {
                points[i] = RelativeMap(from: rls, to: rrs, point: r).apply(from: ls, to: rs, mirror: mirror)
            }
        }

        // Face keypoints.
        var faceLive = false
        var debug: [DebugPoint] = []
        let restJawL = rest("leftJaw2"), restJawR = rest("rightJaw2")
        if puppet.hasFace, let restJawL, let restJawR {
            if let lm = landmarks {
                let derived = VisionFaceMap.derive(lm, swapSides: faceSwapped)
                for (name, p) in derived {
                    if let i = index[name] { points[i] = p; seen[i] = true }
                }
                if let jl = derived["leftJaw2"], let jr = derived["rightJaw2"] {
                    faceLive = true
                    // Points Vision cannot give (the forehead, the two top jaw points): from the rest pose on the jaw line.
                    for name in PoseAnimatorSkeleton.facePoints where derived[name] == nil {
                        guard let i = index[name], let r = puppet.restPoints[i] else { continue }
                        points[i] = RelativeMap(from: restJawL, to: restJawR, point: r).apply(from: jl, to: jr, mirror: mirror)
                        seen[i] = true
                    }
                }
                for (name, p) in derived {
                    let kind: DebugPoint.Kind = name.hasPrefix("left") ? .left : name.hasPrefix("right") ? .right : .centre
                    debug.append(DebugPoint(position: p, kind: kind, isFirst: name.hasSuffix("0") || name.hasSuffix("Corner")))
                }
            } else if let le = joint(BodyJoint.leftEar), let re = joint(BodyJoint.rightEar) {
                // No landmarks: the whole face rides on the ear line, as Pose Animator falls back to.
                faceLive = true
                for name in PoseAnimatorSkeleton.facePoints {
                    guard let i = index[name], let r = puppet.restPoints[i] else { continue }
                    points[i] = RelativeMap(from: restJawL, to: restJawR, point: r).apply(from: le, to: re, mirror: mirror)
                    seen[i] = true
                }
            }
            if !faceLive {
                for name in PoseAnimatorSkeleton.facePoints {
                    if let i = index[name] { points[i] = lastPoints[i] }
                }
            }
        }

        // Secondary keypoints ride on their namesake and the nose tip.
        let noseIndex = index["nose4"]!
        for (k, s) in puppet.secondary.enumerated() {
            let i = primary + k
            guard let parent = points[s.parent], let nose = points[noseIndex] else { points[i] = lastPoints[i]; continue }
            if s.parent == noseIndex || s.map.length < 1e-6 {
                // No segment to ride on: keep the drawn offset, at the face's scale and angle, from the jaw line.
                if let jl = index["leftJaw2"].flatMap({ points[$0] }), let jr = index["rightJaw2"].flatMap({ points[$0] }), let restJawL, let restJawR {
                    points[i] = RelativeMap(from: restJawL, to: restJawR, point: puppet.secondaryRest[k]).apply(from: jl, to: jr, mirror: mirror)
                } else { points[i] = parent }
            } else {
                points[i] = s.map.apply(from: parent, to: nose, mirror: mirror)
            }
            seen[i] = seen[s.parent]
        }
        for i in 0..<total where points[i] != nil { lastPoints[i] = points[i] }

        // Live bones, scales and scores.
        var liveBones = [BoneSegment](repeating: BoneSegment(.zero, .zero), count: puppet.bones.count)
        var known = [Bool](repeating: false, count: puppet.bones.count)
        var bodyLive: CGFloat = 0, bodyRest: CGFloat = 0, faceLiveLength: CGFloat = 0, faceRest: CGFloat = 0
        let step = fadeSeconds <= 0 ? 1 : min(1, deltaTime / fadeSeconds)
        for (b, bone) in puppet.bones.enumerated() {
            if let pa = points[bone.a], let pb = points[bone.b] {
                liveBones[b] = BoneSegment(pa, pb)
                known[b] = true
            }
            // A bone counts while both its ends are seen; the paths that lean on it do the fading.
            let visible = known[b] && seen[bone.a] && seen[bone.b]
            boneScores[b] = visible ? 1 : 0
            guard visible, !bone.isSecondary else { continue }
            if bone.group == .face {
                faceLiveLength += liveBones[b].length; faceRest += puppet.restBones[b].length
            } else {
                bodyLive += liveBones[b].length; bodyRest += puppet.restBones[b].length
            }
        }
        let smooth = min(1, deltaTime * 8)
        if bodyRest > 1e-6 {
            let sample = bodyLive / bodyRest
            bodyScale = hasBodyScale ? bodyScale + (sample - bodyScale) * smooth : sample
            hasBodyScale = true
        }
        if faceRest > 1e-6 {
            let sample = faceLiveLength / faceRest
            faceScale = hasFaceScale ? faceScale + (sample - faceScale) * smooth : sample
            hasFaceScale = true
        }
        if !hasBodyScale, hasFaceScale { bodyScale = faceScale }
        if !hasFaceScale, hasBodyScale { faceScale = bodyScale }

        let pose = SkinPose(bones: liveBones, scales: puppet.bones.map { $0.group == .face ? faceScale : bodyScale }, mirror: mirror)

        // Paths, in document order; consecutive ones at the same opacity share a draw item.
        var items: [DrawItem] = []
        var liveGroups: Set<Int> = []
        var run: [DeformedShape] = []
        var runOpacity: CGFloat = -1
        func flush() {
            if !run.isEmpty { items.append(.paths(run, opacity: runOpacity)) }
            run.removeAll(keepingCapacity: true)
        }
        for (k, shape) in puppet.shapes.enumerated() {
            var confidence: CGFloat = 0
            var unknown: CGFloat = 0
            for entry in shape.boneWeights {
                confidence += entry.weight * boneScores[entry.bone]
                if !known[entry.bone] { unknown += entry.weight }
            }
            let visible = confidence >= 0.3 && unknown < 0.02
            shapeOpacities[k] = visible ? min(1, shapeOpacities[k] + step) : max(0, shapeOpacities[k] - step)
            guard shapeOpacities[k] > 0.005, unknown < 0.02 else { continue }
            liveGroups.insert(shape.group.rawValue)
            let strokeScale = shape.faceShare * faceScale + (1 - shape.faceShare) * bodyScale
            let deformed = shape.skinned.deform(pose, strokeScale: strokeScale)
            if abs(shapeOpacities[k] - runOpacity) > 1e-6 { flush(); runOpacity = shapeOpacities[k] }
            run.append(deformed)
        }
        flush()
        return (items, liveGroups, debug)
    }
}
