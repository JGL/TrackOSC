//
//  BendingTests.swift
//  CostumeCoreTests
//
//  The skinning core, whole-limb layers, the puppet wrapper and Pose
//  Animator characters.
//

import CoreGraphics
import Foundation
import Testing
@testable import CostumeCore

private func close(_ a: CGPoint, _ b: CGPoint, _ tolerance: CGFloat = 1e-6) -> Bool {
    abs(a.x - b.x) <= tolerance && abs(a.y - b.y) <= tolerance
}

/// A limb drawn as a plain rectangle, 20 wide and 200 tall, with no pivot: joints at (100, 100), (100, 200), (100, 300).
let limbSVG = """
<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 400 800">
  <g id="guide:torso" style="display:none"><line x1="200" y1="100" x2="200" y2="340"/></g>
  <g id="bone:torso"><rect x="170" y="100" width="60" height="240" fill="#888"/></g>
  <g id="bone:arm:left"><rect x="90" y="100" width="20" height="200" fill="#c33" stroke="#000" stroke-width="2"/></g>
  <g id="bone:leg:right.stretch">
    <path d="M290 100 C300 100 310 110 310 120 L310 300 L290 300 Z" fill="#33c"/>
    <polyline id="pivot" points="300,100 300,190 300,300" fill="none"/>
  </g>
</svg>
"""

private func bitmap(_ width: Int, _ height: Int, _ draw: (CGContext) -> Void) -> [UInt8] {
    let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    draw(context)
    return Array(UnsafeBufferPointer(start: context.data!.bindMemory(to: UInt8.self, capacity: width * height * 4), count: width * height * 4))
}

@Suite("Skinning core")
struct SkinningTests {
    @Test func flatPathRoundTripsAndSubdividesWithoutChangingTheShape() {
        let path = CGMutablePath()
        path.move(to: CGPoint(x: 0, y: 0))
        path.addLine(to: CGPoint(x: 100, y: 0))
        path.addQuadCurve(to: CGPoint(x: 100, y: 100), control: CGPoint(x: 150, y: 50))
        path.addCurve(to: CGPoint(x: 0, y: 100), control1: CGPoint(x: 60, y: 140), control2: CGPoint(x: 30, y: 60))
        path.closeSubpath()
        let flat = FlatPath(path)
        #expect(flat.verbs == [.move, .line, .cubic, .cubic, .close])
        #expect(flat.points.count == 8)
        #expect(flat.anchors == [0, 1, 4, 7])
        #expect(flat.anchorIndices == [0, 1, 1, 4, 4, 4, 7, 7])
        #expect(flat.cgPath().boundingBoxOfPath == path.boundingBoxOfPath)
        // Split everything down to 8 units: more points, same outline (compare filled bitmaps).
        let fine = flat.subdivided(minChord: 8, maxDepth: 6) { _, _ in true }
        #expect(fine.points.count > flat.points.count * 4)
        func render(_ p: CGPath) -> [UInt8] {
            bitmap(160, 160) { c in c.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1)); c.addPath(p); c.fillPath() }
        }
        let a = render(path), b = render(fine.cgPath())
        let different = zip(a, b).filter { abs(Int($0) - Int($1)) > 8 }.count
        #expect(different < 40, "\(different) bytes differ")
    }

    @Test func chainWeightsAreSmoothAndSumToOne() {
        let bones = ChainBinder.bones([CGPoint(x: 0, y: 0), CGPoint(x: 0, y: 100), CGPoint(x: 0, y: 200)])
        // Far from the joint: one bone. At the joint: half and half. Continuous across it.
        #expect(ChainBinder.weights(for: CGPoint(x: 5, y: 20), bones: bones, maxBlend: 10).map(\.bone) == [0])
        let at = ChainBinder.weights(for: CGPoint(x: 5, y: 100), bones: bones, maxBlend: 10)
        #expect(at.count == 2 && abs(at[0].weight - 0.5) < 1e-9)
        let before = ChainBinder.weights(for: CGPoint(x: 5, y: 99.9), bones: bones, maxBlend: 10)
        let after = ChainBinder.weights(for: CGPoint(x: 5, y: 100.1), bones: bones, maxBlend: 10)
        let w0Before = before.first { $0.bone == 0 }!.weight, w0After = after.first { $0.bone == 0 }!.weight
        #expect(abs(w0Before - w0After) < 0.01)
        for y in stride(from: CGFloat(0), through: 200, by: 7) {
            let total = ChainBinder.weights(for: CGPoint(x: 3, y: y), bones: bones, maxBlend: 10).reduce(0) { $0 + $1.weight }
            #expect(abs(total - 1) < 1e-9)
        }
    }

    @Test func proximityWeightsFollowInverseSquareAndGuardZero() {
        let bones = [BoneSegment(CGPoint(x: 0, y: 0), CGPoint(x: 100, y: 0)), BoneSegment(CGPoint(x: 0, y: 30), CGPoint(x: 100, y: 30))]
        let w = ProximityBinder.weights(for: CGPoint(x: 50, y: 10), candidates: [0, 1], bones: bones, pruneBelow: 0)
        // d = 10 and 20 → 1/100 and 1/400 → 0.8 and 0.2.
        #expect(abs(w[0].weight - 0.8) < 1e-9 && abs(w[1].weight - 0.2) < 1e-9)
        let on = ProximityBinder.weights(for: CGPoint(x: 50, y: 0), candidates: [0, 1], bones: bones)
        #expect(on.count == 1 && on[0].bone == 0 && on[0].weight == 1)
        let pruned = ProximityBinder.weights(for: CGPoint(x: 50, y: 0.5), candidates: [0, 1], bones: bones)
        #expect(pruned.count == 1)   // the far bone's 0.03 % is dropped
    }

    @Test func relativeMapReplaysAPointOnAnotherSegment() {
        let map = RelativeMap(from: CGPoint(x: 0, y: 0), to: CGPoint(x: 10, y: 0), point: CGPoint(x: 5, y: 2))
        // Twice as long and turned a quarter turn.
        #expect(close(map.apply(from: CGPoint(x: 100, y: 100), to: CGPoint(x: 100, y: 120)), CGPoint(x: 96, y: 110)))
        #expect(close(map.apply(from: CGPoint(x: 100, y: 100), to: CGPoint(x: 100, y: 120), mirror: -1), CGPoint(x: 104, y: 110)))
    }
}

@Suite("Whole-limb layers")
struct LimbTests {
    func limb(_ role: LayerRole) throws -> (Costume, CostumeLayer, LimbSkin) {
        let c = try costume(limbSVG)
        let layer = try #require(c.layers(with: role).first)
        return (c, layer, try #require(layer.limb))
    }

    @Test func grammar() {
        #expect(LayerName.parse("bone:arm:left")?.role == .limb(.arm, .left))
        #expect(LayerName.parse("Bone: Whole Leg: R")?.role == .limb(.leg, .right))
        #expect(LayerName.parse("bone:leg:right.stretch")?.flags == [.stretch])
        #expect(LayerName.parse("bone:arm") == nil)                       // a whole limb needs a side
        #expect(LayerName.parse("bone:upperArm:left")?.role == .bone(.upperArm, .left))
        #expect(LayerName.parse("bone:thigh:right")?.role == .bone(.thigh, .right))
    }

    @Test func restJointsFromTheBoxOrAThreePointPivot() throws {
        let (_, _, arm) = try limb(.limb(.arm, .left))
        #expect(arm.rest.joints == [CGPoint(x: 100, y: 100), CGPoint(x: 100, y: 200), CGPoint(x: 100, y: 300)])
        #expect(arm.rest.nodes.count == LimbRest.helperBones + 3)
        #expect(abs(arm.rest.radius - 15) < 1e-9)         // 1.5 × half-width 10
        let (c, layer, leg) = try limb(.limb(.leg, .right))
        #expect(leg.rest.joints[1] == CGPoint(x: 300, y: 190))
        #expect(layer.pivotPoints.count == 3)
        #expect(layer.shapes.count == 1)                   // the pivot is not drawn
        #expect(c.warnings.isEmpty, "\(c.warnings)")
        // A plain rectangle gains points only around the joint.
        let points = arm.shapes[0].flat.points.count
        #expect(points > 12 && points < 120, "\(points) points")
    }

    @Test func weightsSumToOneAndTheRestPoseIsReproduced() throws {
        let (_, _, arm) = try limb(.limb(.arm, .left))
        for shape in arm.shapes {
            for i in 0..<shape.binding.pointCount {
                #expect(abs(shape.binding.influences(of: i).reduce(0) { $0 + $1.weight } - 1) < 1e-9)
                #expect(shape.binding.influences(of: i).count <= 3)
            }
            let pose = SkinPose(bones: ChainBinder.bones(arm.rest.nodes), scale: 1)
            for (p, q) in zip(shape.binding.evaluate(pose), shape.flat.points) { #expect(close(p, q, 1e-6)) }
        }
    }

    @Test func aStraightLimbIsMovedExactlyAndAMirroredOneIsReflected() throws {
        let (_, _, arm) = try limb(.limb(.arm, .left))
        let shape = arm.shapes[0]
        // Rotate 30°, scale 1.5, translate: a similarity of the joints gives the same similarity of the art.
        let t = CGAffineTransform(translationX: 40, y: -20).rotated(by: .pi / 6).scaledBy(x: 1.5, y: 1.5)
        let live = arm.rest.joints.map { $0.applying(t) }
        let pose = SkinPose(bones: ChainBinder.bones(arm.rest.liveNodes(live)), scale: 1.5)
        for (p, q) in zip(shape.binding.evaluate(pose), shape.flat.points) { #expect(close(p, q.applying(t), 1e-6)) }
        // Reflect in a vertical line: with mirror −1 the art is the reflection.
        func flip(_ p: CGPoint) -> CGPoint { CGPoint(x: 500 - p.x, y: p.y) }
        let mirrored = SkinPose(bones: ChainBinder.bones(arm.rest.liveNodes(arm.rest.joints.map(flip))), scale: 1, mirror: -1)
        for (p, q) in zip(shape.binding.evaluate(mirrored), shape.flat.points) { #expect(close(p, flip(q), 1e-6)) }
    }

    @Test func aRightAngleBendKeepsTheWidthAndLandsOnTheJoints() throws {
        let (_, _, arm) = try limb(.limb(.arm, .left))
        let shape = arm.shapes[0]
        // Shoulder at (0, 0), elbow straight down, forearm out to the right.
        let live = [CGPoint(x: 0, y: 0), CGPoint(x: 0, y: 100), CGPoint(x: 100, y: 100)]
        let nodes = arm.rest.liveNodes(live)
        let bones = ChainBinder.bones(nodes)
        let out = shape.binding.evaluate(SkinPose(bones: bones, scale: 1))
        // Every outline point stays close to one half-width (10) from the bent spine.
        var smallest = CGFloat.greatestFiniteMagnitude, largest: CGFloat = 0
        for index in shape.flat.anchors {
            let d = bones.map { $0.distance(to: out[index]) }.min()!
            smallest = min(smallest, d); largest = max(largest, d)
        }
        #expect(smallest > 9.0 && largest < 10.6, "half-width ranges \(smallest)…\(largest)")
        // The ends sit square on the shoulder and the wrist.
        let ys = out.map(\.y), xs = out.map(\.x)
        #expect(abs(ys.min()! - 0) < 1e-6)
        #expect(abs(xs.max()! - 100) < 1e-6)
        // And the outline is still a simple loop of roughly the same area (no collapse at the elbow).
        func area(_ points: [CGPoint]) -> CGFloat {
            var a: CGFloat = 0
            for i in points.indices { let j = (i + 1) % points.count; a += points[i].x * points[j].y - points[j].x * points[i].y }
            return abs(a) / 2
        }
        let outline = shape.flat.anchors.map { out[$0] }
        #expect(abs(area(outline) - 4000) < 250, "area \(area(outline))")
    }

    @Test func theRigBendsFadesAndHoldsLimbs() throws {
        let c = try costume(limbSVG)
        var rig = Rig()
        rig.fadeSeconds = 0.5
        var input = RigTests.standing()
        let arm = try #require(c.layers(with: .limb(.arm, .left)).first)
        let first = try #require(rig.solve(costume: c, input: input, deltaTime: 1).first { $0.layerID == arm.id })
        #expect(first.opacity == 1)
        let shapes = try #require(first.deformed)
        #expect(shapes.count == 1)
        // The art spans shoulder to wrist.
        let box = shapes[0].path.boundingBoxOfPath
        let shoulder = input.body[BodyJoint.leftShoulder], wrist = input.body[BodyJoint.leftWrist]
        #expect(box.insetBy(dx: -1, dy: -1).contains(shoulder) && box.insetBy(dx: -1, dy: -1).contains(wrist))
        // Lose the wrist: it fades and keeps its last shape.
        input.bodyVisible[BodyJoint.leftWrist] = false
        let fading = try #require(rig.solve(costume: c, input: input, deltaTime: 0.25).first { $0.layerID == arm.id })
        #expect(abs(fading.opacity - 0.5) < 0.01)
        #expect(fading.deformed?.first?.path.boundingBoxOfPath == box)
        let gone = try #require(rig.solve(costume: c, input: input, deltaTime: 0.25).first { $0.layerID == arm.id })
        #expect(!gone.isVisible)
    }

    @Test func stretchKeepsTheWidthAtTheFigureScale() throws {
        let c = try costume(limbSVG)
        var rig = Rig()
        let input = RigTests.standing()   // torso 240 px over a 240 guide: figure scale 1
        let leg = try #require(c.layers(with: .limb(.leg, .right)).first)
        let placed = try #require(rig.solve(costume: c, input: input, deltaTime: 1).first { $0.layerID == leg.id })
        let box = try #require(placed.deformed?.first?.path.boundingBoxOfPath)
        // The live leg is 360 px (art 200), but the width stays about the art's 20.
        let hip = input.body[BodyJoint.rightHip], ankle = input.body[BodyJoint.rightAnkle]
        #expect(abs(box.height - (ankle.y - hip.y)) < 2)
        #expect(box.width > 19 && box.width < 36, "width \(box.width)")
    }
}

@Suite("Puppet wrapper")
struct PuppetTests {
    @Test func itemsDrawExactlyWhatThePlacementsDid() throws {
        let c = try costume(illustratorSVG)
        let input = RigTests.standing()
        var rig = Rig()
        let placements = rig.solve(costume: c, input: input, deltaTime: 1)
        var puppetRig = PuppetRig()
        let frame = puppetRig.solve(.layered(c), input: input, deltaTime: 1)
        #expect(frame.items.count == 3)            // torso, arm, head: the scenery is drawn separately
        #expect(!frame.isFlipped)
        let scale = CGAffineTransform(scaleX: 0.2, y: 0.2)
        let old = bitmap(220, 220) { ctx in
            ctx.concatenate(scale)
            CostumeRenderer.draw(costume: c, placements: placements, base: .identity, includeScenery: false, in: ctx)
        }
        let new = bitmap(220, 220) { ctx in
            ctx.concatenate(scale)
            CostumeRenderer.draw(frame.items, in: ctx)
        }
        #expect(old == new)
        #expect(old.contains { $0 != 0 })
        #expect(Puppet.layered(c).sceneryShapes.count == 1)
        #expect(Puppet.layered(c).parts.count == c.layers.count)
    }

    @Test func theLoaderTellsTheKindsApart() throws {
        for svg in [illustratorSVG, inkscapeSVG, figmaSVG, affinitySVG, limbSVG] {
            guard case .layered = try PuppetLoader.load(name: "x", data: Data(svg.utf8)) else {
                Issue.record("a layered costume was taken for a character")
                return
            }
        }
        guard case .poseAnimator = try PuppetLoader.load(name: "x", data: Data(poseAnimatorSVG().utf8)) else {
            Issue.record("the Pose Animator fixture was not recognised")
            return
        }
    }
}

@Suite("Bundled costumes")
struct BundledTests {
    static let folder = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().appendingPathComponent("Costumes/Resources/Costumes")

    @Test func everyBundledCostumeLoadsCleanly() throws {
        let files = try FileManager.default.contentsOfDirectory(at: Self.folder, includingPropertiesForKeys: nil).filter { $0.pathExtension == "svg" }
        #expect(files.count >= 5)
        for file in files {
            let puppet = try PuppetLoader.load(name: file.lastPathComponent, contentsOf: file)
            #expect(puppet.warnings.isEmpty, "\(file.lastPathComponent): \(puppet.warnings)")
            #expect(!puppet.parts.isEmpty)
        }
    }

    @Test func noodleBendsAndBlobIsACharacter() throws {
        guard case .layered(let noodle) = try PuppetLoader.load(name: "noodle", contentsOf: Self.folder.appendingPathComponent("noodle.svg")) else {
            Issue.record("noodle.svg should be a layered costume"); return
        }
        let limbs = noodle.layers.filter { $0.limb != nil }
        #expect(limbs.count == 4)
        #expect(limbs.allSatisfy { $0.pivotPoints.count == 3 })
        guard case .poseAnimator(let blob) = try PuppetLoader.load(name: "blob", contentsOf: Self.folder.appendingPathComponent("blob.svg")) else {
            Issue.record("blob.svg should be a Pose Animator character"); return
        }
        #expect(blob.restPoints.compactMap { $0 }.count == 85)
        #expect(blob.bones.count == 80)
        #expect(blob.shapes.count >= 20)
        // Standing as drawn reproduces the drawing.
        var rig = PoseAnimatorRig()
        var body = [CGPoint](repeating: .zero, count: 17), visible = [Bool](repeating: false, count: 17)
        for (k, name) in PoseAnimatorSkeleton.bodyJoints.enumerated() {
            body[PoseAnimatorSkeleton.bodyJointIndices[k]] = blob.restPoint(name)!
            visible[PoseAnimatorSkeleton.bodyJointIndices[k]] = true
        }
        body[BodyJoint.leftEar] = blob.restPoint("leftJaw2")!; visible[BodyJoint.leftEar] = true
        body[BodyJoint.rightEar] = blob.restPoint("rightJaw2")!; visible[BodyJoint.rightEar] = true
        let solved = rig.solve(puppet: blob, input: RigInput(body: body, bodyVisible: visible), deltaTime: 1)
        var drawn: [[CGPoint]] = []
        for item in solved.items { if case .paths(let shapes, _) = item { drawn += shapes.map { FlatPath($0.path).points } } }
        #expect(drawn.count == blob.shapes.count)
        for (a, shape) in zip(drawn, blob.shapes) {
            for (p, q) in zip(a, shape.skinned.flat.points) { #expect(close(p, q, 1e-5)) }
        }
    }
}
