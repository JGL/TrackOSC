//
//  CharacterTests.swift
//  CostumeCoreTests
//
//  Animated Drawings characters: the YAML reader, folders, the mesh, skin
//  weights that respect the gap between the legs, the rig, the rasteriser
//  and making a mask from a drawing on paper.
//

import CoreGraphics
import Foundation
import Testing
@testable import CostumeCore

/// As PyYAML writes it (Meta's own files look like this).
let blockConfig = """
height: 602
skeleton:
- loc:
  - 254
  - 348
  name: root
  parent: null
- loc:
  - 254
  - 348
  name: hip
  parent: root
- loc:
  - 252
  - 196
  name: torso
  parent: hip
- loc:
  - 246
  - 100
  name: neck
  parent: torso
- loc:
  - 170
  - 196
  name: right_shoulder
  parent: torso
- loc:
  - 103
  - 247
  name: right_elbow
  parent: right_shoulder
- loc:
  - 52
  - 300
  name: right_hand
  parent: right_elbow
- loc:
  - 334
  - 196
  name: left_shoulder
  parent: torso
- loc:
  - 401
  - 247
  name: left_elbow
  parent: left_shoulder
- loc:
  - 452
  - 300
  name: left_hand
  parent: left_elbow
- loc:
  - 204
  - 348
  name: right_hip
  parent: root
- loc:
  - 188
  - 450
  name: right_knee
  parent: right_hip
- loc:
  - 180
  - 560
  name: right_foot
  parent: right_knee
- loc:
  - 304
  - 348
  name: left_hip
  parent: root
- loc:
  - 320
  - 450
  name: left_knee
  parent: left_hip
- loc:
  - 328
  - 560
  name: left_foot
  parent: left_knee
width: 508

"""

/// The same character written by hand: flow lists and maps, comments, quotes, indented sequences.
let flowConfig = """
# A hand-written config
width: 508   # pixels
height: 602
skeleton:
  - {name: root, parent: null, loc: [254, 348]}
  - {name: hip, parent: root, loc: [254, 348]}
  - name: torso
    parent: hip
    loc: [252, 196]
  - name: "neck"
    parent: 'torso'
    loc: [246.0, 100.0]
  - {name: right_shoulder, parent: torso, loc: [170, 196]}
  - {name: right_elbow, parent: right_shoulder, loc: [103, 247]}
  - {name: right_hand, parent: right_elbow, loc: [52, 300]}
  - {name: left_shoulder, parent: torso, loc: [334, 196]}
  - {name: left_elbow, parent: left_shoulder, loc: [401, 247]}
  - {name: left_hand, parent: left_elbow, loc: [452, 300]}
  - {name: right_hip, parent: root, loc: [204, 348]}
  - {name: right_knee, parent: right_hip, loc: [188, 450]}
  - {name: right_foot, parent: right_knee, loc: [180, 560]}
  - {name: left_hip, parent: root, loc: [304, 348]}
  - {name: left_knee, parent: left_hip, loc: [320, 450]}
  - {name: left_foot, parent: left_knee, loc: [328, 560]}
""".replacingOccurrences(of: "\n", with: "\r\n")

/// A Π: a bar across the top and two legs. `gap` is the space between the legs.
func piMask(width: Int = 200, height: Int = 400, gap: Int) -> GrayBitmap {
    var mask = GrayBitmap(width: width, height: height)
    let inner0 = (width - gap) / 2, inner1 = (width + gap) / 2
    for y in 20..<(height - 40) {
        for x in 20..<(width - 20) where y < 60 || x < inner0 || x >= inner1 { mask.pixels[y * width + x] = 255 }
    }
    return mask
}

/// The wearer standing exactly as the drawing does, moved and scaled.
func wearer(matching rest: [ADJoint: CGPoint], scale: CGFloat = 1, offset: CGPoint = .zero, swapSides: Bool = false) -> RigInput {
    var body = [CGPoint](repeating: .zero, count: 17)
    func place(_ joint: ADJoint) -> CGPoint { CGPoint(x: rest[joint]!.x * scale + offset.x, y: rest[joint]!.y * scale + offset.y) }
    let pairs: [(Int, Int, ADJoint, ADJoint)] = [
        (BodyJoint.leftShoulder, BodyJoint.rightShoulder, .left_shoulder, .right_shoulder), (BodyJoint.leftElbow, BodyJoint.rightElbow, .left_elbow, .right_elbow),
        (BodyJoint.leftWrist, BodyJoint.rightWrist, .left_hand, .right_hand), (BodyJoint.leftHip, BodyJoint.rightHip, .left_hip, .right_hip),
        (BodyJoint.leftKnee, BodyJoint.rightKnee, .left_knee, .right_knee), (BodyJoint.leftAnkle, BodyJoint.rightAnkle, .left_foot, .right_foot),
    ]
    for (left, right, drawnLeft, drawnRight) in pairs {
        body[left] = place(swapSides ? drawnRight : drawnLeft)
        body[right] = place(swapSides ? drawnLeft : drawnRight)
    }
    let head = place(.neck)
    body[BodyJoint.nose] = head
    for (joint, dx) in [(BodyJoint.leftEye, 10.0), (BodyJoint.rightEye, -10.0), (BodyJoint.leftEar, 30.0), (BodyJoint.rightEar, -30.0)] {
        body[joint] = CGPoint(x: head.x + CGFloat(dx) * scale * (swapSides ? -1 : 1), y: head.y)
    }
    return RigInput(body: body, bodyVisible: [Bool](repeating: true, count: 17))
}

func meshPoints(_ items: [DrawItem]) -> [CGPoint] {
    guard case .mesh(let mesh)? = items.first else { return [] }
    return mesh.positions.map { CGPoint(x: CGFloat($0.x), y: CGFloat($0.y)) }
}

/// Mean absolute difference per channel (0…255) of two pictures drawn at the same size.
func meanDifference(_ a: CGImage, _ b: CGImage, width: Int, height: Int) -> Double {
    guard let x = MaskTools.rgbaBytes(a, width: width, height: height), let y = MaskTools.rgbaBytes(b, width: width, height: height) else { return .infinity }
    var total = 0
    for i in x.indices { total += abs(Int(x[i]) - Int(y[i])) }
    return Double(total) / Double(x.count)
}

@Suite struct MiniYAMLTests {
    @Test func blockAndFlowConfigsAgree() throws {
        let block = try ADCharacterConfig(yaml: blockConfig)
        let flow = try ADCharacterConfig(yaml: flowConfig)
        #expect(block.width == 508)
        #expect(block.height == 602)
        #expect(block.skeleton.count == 16)
        #expect(block.skeleton.first?.parent == nil)
        #expect(block.location(.left_hand) == CGPoint(x: 452, y: 300))
        #expect(Set(block.skeleton.map(\.name)) == Set(ADJoint.allCases.map(\.rawValue)))
        #expect(flow == block)
    }

    @Test func writesWhatPyYAMLWrites() throws {
        let config = try ADCharacterConfig(yaml: blockConfig)
        #expect(config.yamlString() == blockConfig)
        #expect(try ADCharacterConfig(yaml: config.yamlString()) == config)
    }

    @Test func scalarsAndNesting() throws {
        let value = try MiniYAML.parse("a: 1\nb: -2.5\nc: yes it is\nd: true\ne: ~\nf: [1, [2, 3], {g: h}]\ni:\n  j:\n    - k\n    - l: m\n      n: 'o: p'\n")
        #expect(value["a"] == .int(1))
        #expect(value["b"] == .double(-2.5))
        #expect(value["c"]?.text == "yes it is")
        #expect(value["d"] == .bool(true))
        #expect(value["e"] == .null)
        #expect(value["f"]?.items?[1].items?.count == 2)
        #expect(value["f"]?.items?[2]["g"]?.text == "h")
        #expect(value["i"]?["j"]?.items?[0].text == "k")
        #expect(value["i"]?["j"]?.items?[1]["n"]?.text == "o: p")
    }

    @Test func refusesWhatItDoesNotRead() {
        #expect(throws: YAMLError.self) { try MiniYAML.parse("a: &anchor 1\n") }
        #expect(throws: YAMLError.self) { try MiniYAML.parse("a:\n\tb: 1\n") }
        #expect(throws: YAMLError.self) { try MiniYAML.parse("a: |\n  text\n") }
        do {
            _ = try MiniYAML.parse("a: 1\nb: 2\nc: *alias\n")
            Issue.record("an alias should be refused")
        } catch let error as YAMLError {
            #expect(error.line == 3)
        } catch {
            Issue.record("unexpected error \(error)")
        }
        #expect(throws: CharacterError.self) { try ADCharacterConfig(yaml: "width: 10\nheight: 10\n") }
        #expect(throws: CharacterError.self) { try ADCharacterConfig(yaml: "width: 10\nheight: 10\nskeleton:\n- {name: a, parent: b, loc: [1, 2]}\n") }
    }
}

@Suite struct CharacterFolderTests {
    @Test func writeThenReadIsTheSame() throws {
        let source = try #require(ExampleCharacter.source())
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("costumecore-\(UUID().uuidString)").appendingPathComponent("Doodle")
        defer { try? FileManager.default.removeItem(at: folder.deletingLastPathComponent()) }
        #expect(!CharacterFolder.isCharacter(folder))
        try CharacterFolder.write(texture: source.texture, mask: source.mask, config: source.config, to: folder)
        #expect(CharacterFolder.isCharacter(folder))
        let back = try CharacterFolder.read(folder)
        #expect(back.config == source.config)
        #expect(back.mask == source.mask)
        #expect(back.texture.width == source.texture.width)
        #expect(back.warnings.isEmpty)
        #expect(meanDifference(back.texture, source.texture, width: ExampleCharacter.width, height: ExampleCharacter.height) < 0.5)
        // Writing again replaces the folder and leaves nothing behind.
        try CharacterFolder.write(texture: source.texture, mask: source.mask, config: source.config, to: folder)
        let siblings = try FileManager.default.contentsOfDirectory(atPath: folder.deletingLastPathComponent().path)
        #expect(siblings == ["Doodle"])
    }

    @Test func missingAndMismatchedFiles() throws {
        let source = try #require(ExampleCharacter.source())
        let parent = FileManager.default.temporaryDirectory.appendingPathComponent("costumecore-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: parent) }
        let folder = parent.appendingPathComponent("Half")
        // A config that claims twice the size: the joints are scaled to the texture.
        var config = source.config
        config.width *= 2; config.height *= 2
        config.skeleton = config.skeleton.map { ADSkeletonJoint(name: $0.name, parent: $0.parent, loc: CGPoint(x: $0.loc.x * 2, y: $0.loc.y * 2)) }
        try CharacterFolder.write(texture: source.texture, mask: source.mask, config: config, to: folder)
        let back = try CharacterFolder.read(folder)
        #expect(back.config == source.config)
        #expect(back.warnings.count == 1)
        try FileManager.default.removeItem(at: folder.appendingPathComponent(CharacterFolder.maskName))
        #expect(throws: CharacterError.missingFile(CharacterFolder.maskName)) { try CharacterFolder.read(folder) }
    }
}

@Suite struct CharacterMeshTests {
    @Test func meshCoversTheMaskAndNotTheGap() {
        let mask = piMask(gap: 80)
        let mesh = CharacterMesh.build(mask: mask, divisions: 20)
        #expect(mesh.indices.count % 6 == 0)
        var covered = [Bool](repeating: false, count: mask.width * mask.height)
        var t = 0
        while t + 5 < mesh.indices.count {
            // The two triangles of a cell share its box.
            let corners = (0..<6).map { mesh.vertices[Int(mesh.indices[t + $0])] }
            let x0 = Int(corners.map(\.x).min()!), x1 = Int(corners.map(\.x).max()!), y0 = Int(corners.map(\.y).min()!), y1 = Int(corners.map(\.y).max()!)
            for y in y0..<min(y1, mask.height) { for x in x0..<min(x1, mask.width) { covered[y * mask.width + x] = true } }
            t += 6
        }
        for i in mask.pixels.indices where mask.pixels[i] >= 128 { #expect(covered[i], "inside pixel \(i % mask.width), \(i / mask.width) is not covered") ; if !covered[i] { break } }
        #expect(!covered[200 * mask.width + 100])
        #expect(!covered[330 * mask.width + 100])
        #expect(mesh.uvs.count == mesh.vertices.count)
        #expect(mesh.uvs.allSatisfy { $0.x >= 0 && $0.x <= 1 && $0.y >= 0 && $0.y <= 1 })
    }

    @Test func weightsGoRoundTheGapNotAcrossIt() {
        let mask = piMask(gap: 20)
        let bones = [BoneSegment(CGPoint(x: 55, y: 70), CGPoint(x: 55, y: 350)), BoneSegment(CGPoint(x: 145, y: 70), CGPoint(x: 145, y: 350)),
                     BoneSegment(CGPoint(x: 55, y: 40), CGPoint(x: 145, y: 40))]
        // On the inner edge of the left leg, near its foot: 33 px from its own bone, 57 px from the other leg's across the gap.
        let point = CGPoint(x: 88, y: 340)
        let rows = GeodesicWeights.weights(vertices: [point, CGPoint(x: 112, y: 340), CGPoint(x: 100, y: 40)], triangles: [], mask: mask, bones: bones, reach: 1000)
        #expect(rows.count == 3)
        for row in rows { #expect(abs(row.reduce(0, +) - 1) < 1e-9) }
        #expect(rows[0][1] < 0.02)
        #expect(rows[0][0] > 0.95)
        #expect(rows[1][0] < 0.02)
        #expect(rows[2][2] > 0.9)
        // Straight-line weights, for comparison, bleed across.
        let euclidean = ProximityBinder.weights(for: point, candidates: [0, 1, 2], bones: bones)
        #expect((euclidean.first { $0.bone == 1 }?.weight ?? 0) > 0.2)
    }

    @Test func maskTools() {
        var mask = GrayBitmap(width: 60, height: 40)
        for y in 5..<35 { for x in 5..<35 where !(12..<28).contains(x) || !(12..<28).contains(y) { mask.pixels[y * 60 + x] = 255 } }   // a ring
        for y in 10..<14 { for x in 50..<54 { mask.pixels[y * 60 + x] = 255 } }                                                    // a speck
        #expect(MaskTools.components(mask).count == 2)
        let largest = MaskTools.largestComponent(mask)
        #expect(MaskTools.components(largest).count == 1)
        #expect(!largest.isInside(51, 11))
        let filled = MaskTools.fillHoles(largest)
        #expect(filled.isInside(20, 20))
        #expect(filled.pixels.filter { $0 >= 128 }.count == 30 * 30)
        let grown = MaskTools.dilate(filled, radius: 2)
        #expect(grown.pixels.filter { $0 >= 128 }.count == 34 * 34)
        #expect(MaskTools.dilate(grown, radius: -2) == filled)
    }

    @Test func paperDrawingBecomesAMask() throws {
        let texture = try #require(ExampleCharacter.texture())
        let truth = try #require(ExampleCharacter.mask())
        let bytes = try #require(MaskTools.rgbaBytes(texture))
        let mask = MaskTools.fromDrawingOnPaper(rgba: bytes, width: texture.width, height: texture.height)
        var both = 0, either = 0
        for i in truth.pixels.indices {
            let a = truth.pixels[i] >= 128, b = mask.pixels[i] >= 128
            if a && b { both += 1 }
            if a || b { either += 1 }
        }
        #expect(Double(both) / Double(either) > 0.95)
        // The drawing has no transparency of its own.
        #expect(MaskTools.fromTransparency(rgba: bytes, width: texture.width, height: texture.height) == nil)
    }
}

@Suite struct JointGuessTests {
    @Test func guessIsCloseOnTheExample() throws {
        let mask = try #require(ExampleCharacter.mask())
        let guess = JointGuess.template(mask: mask)
        #expect(guess.count == 16)
        for joint in ADJoint.allCases {
            let truth = ExampleCharacter.joints[joint]!, p = guess[joint]!
            #expect(hypot(p.x - truth.x, p.y - truth.y) < 40, "\(joint.rawValue) guessed at \(Int(p.x)), \(Int(p.y)), drawn at \(Int(truth.x)), \(Int(truth.y))")
        }
        #expect(guess[.left_hand]!.x > guess[.right_hand]!.x)
        #expect(JointGuess.warnings(joints: guess, mask: mask).isEmpty)
        // A character built from the guess alone still stands up.
        let source = CharacterSource(config: ADCharacterConfig(width: mask.width, height: mask.height, joints: guess), texture: try #require(ExampleCharacter.texture()), mask: mask)
        let character = try DrawnCharacter.build(name: "Guess", source: source)
        #expect(character.bones.count == 14)
    }

    @Test func warningsAndSwapping() throws {
        let mask = try #require(ExampleCharacter.mask())
        var joints = ExampleCharacter.joints
        #expect(JointGuess.warnings(joints: joints, mask: mask).isEmpty)
        joints[.left_hand] = CGPoint(x: 460, y: 40)
        joints[.right_knee] = nil
        let warnings = JointGuess.warnings(joints: joints, mask: mask)
        #expect(warnings.count == 2)
        #expect(warnings[0].contains("Right knee"))
        #expect(warnings[1].contains("Left hand"))
        let swapped = JointGuess.swappingSides(ExampleCharacter.joints)
        #expect(swapped[.left_foot] == ExampleCharacter.joints[.right_foot])
        #expect(swapped[.neck] == ExampleCharacter.joints[.neck])
        #expect(JointGuess.warnings(joints: swapped, mask: mask).count == 1)
        // A square has no limbs, but every joint still gets a place inside it.
        var square = GrayBitmap(width: 100, height: 100)
        for y in 20..<80 { for x in 30..<70 { square.pixels[y * 100 + x] = 255 } }
        let guess = JointGuess.template(mask: square)
        #expect(guess.count == 16)
        #expect(guess.values.allSatisfy { $0.x >= 28 && $0.x <= 72 && $0.y >= 18 && $0.y <= 82 })
    }
}

@Suite struct CharacterRigTests {
    static let doodle: DrawnCharacter = {
        try! DrawnCharacter.build(name: "Doodle", source: ExampleCharacter.source()!)
    }()

    @Test func doodleBuilds() {
        let doodle = Self.doodle
        #expect(doodle.warnings.isEmpty)
        #expect(doodle.bones.count == 14)
        #expect(doodle.mesh.vertices.count > 300 && doodle.mesh.vertices.count < 2500)
        #expect(doodle.binding.pointCount == doodle.mesh.vertices.count)
        #expect(doodle.groupTriangles.reduce(0, +) * 3 == doodle.mesh.indices.count)
        #expect(doodle.groupTriangles.allSatisfy { $0 > 0 })
        for point in 0..<doodle.binding.pointCount {
            let influences = doodle.binding.influences(of: point)
            #expect(influences.count >= 1 && influences.count <= 4)
            #expect(abs(influences.reduce(0) { $0 + $1.weight } - 1) < 1e-9)
        }
        // A point on the left shin feels almost nothing from the right leg.
        let shin = doodle.mesh.vertices.indices.min { a, b in
            func d(_ i: Int) -> CGFloat { hypot(doodle.mesh.vertices[i].x - 292, doodle.mesh.vertices[i].y - 548) }
            return d(a) < d(b)
        }!
        let right = doodle.binding.influences(of: shin).filter { doodle.bones[Int($0.bone)].group == .rightLeg }.reduce(0) { $0 + $1.weight }
        #expect(right < 0.02)
    }

    @Test func standingAsDrawnReproducesTheDrawing() {
        let doodle = Self.doodle
        var rig = CharacterRig()
        let points = meshPoints(rig.solve(character: doodle, input: wearer(matching: doodle.rest), deltaTime: 1))
        #expect(points.count == doodle.mesh.vertices.count)
        for (p, q) in zip(points, doodle.mesh.vertices) { #expect(hypot(p.x - q.x, p.y - q.y) < 0.5) }
        #expect(!rig.sidesSwapped)

        // Twice the size and somewhere else: the same drawing, scaled and moved.
        var bigRig = CharacterRig()
        let big = meshPoints(bigRig.solve(character: doodle, input: wearer(matching: doodle.rest, scale: 2, offset: CGPoint(x: 300, y: -50)), deltaTime: 1))
        for (p, q) in zip(big, doodle.mesh.vertices) { #expect(hypot(p.x - (q.x * 2 + 300), p.y - (q.y * 2 - 50)) < 1) }
    }

    @Test func raisingAnArmLeavesTheLegsAlone() {
        let doodle = Self.doodle
        var rig = CharacterRig()
        var input = wearer(matching: doodle.rest)
        _ = rig.solve(character: doodle, input: input, deltaTime: 1)
        // The drawing's left arm straight up.
        let shoulder = doodle.rest[.left_shoulder]!
        input.body[BodyJoint.leftElbow] = CGPoint(x: shoulder.x + 10, y: shoulder.y - 88)
        input.body[BodyJoint.leftWrist] = CGPoint(x: shoulder.x + 14, y: shoulder.y - 160)
        let points = meshPoints(rig.solve(character: doodle, input: input, deltaTime: 1.0 / 60))
        var handMoved = false
        for (index, (p, q)) in zip(points, doodle.mesh.vertices).enumerated() {
            if q.y > 520 { #expect(hypot(p.x - q.x, p.y - q.y) < 0.5, "leg point \(index) moved") }
            if hypot(q.x - 438, q.y - 300) < 12 {
                // The hand keeps the drawing's arm lengths, so it ends up above the shoulder.
                #expect(p.y < shoulder.y - 120)
                handMoved = true
            }
        }
        #expect(handMoved)
    }

    @Test func jointsMapAndSidesSwap() {
        let doodle = Self.doodle
        let facing = wearer(matching: doodle.rest)
        let live = CharacterRig.liveJoints(facing, swapped: false)
        #expect(live.count == 16)
        for joint in ADJoint.allCases { #expect(hypot(live[joint]!.x - doodle.rest[joint]!.x, live[joint]!.y - doodle.rest[joint]!.y) < 1e-9) }
        let swappedJoints = CharacterRig.liveJoints(facing, swapped: true)
        #expect(swappedJoints[.left_hand] == doodle.rest[.right_hand])
        #expect(swappedJoints[.right_foot] == doodle.rest[.left_foot])

        // The wearer's sides the other way round on screen (their back to the camera, or a mirror):
        // the drawing is not mirrored; its left arm follows the arm on that side of the screen.
        var rig = CharacterRig()
        let turned = wearer(matching: doodle.rest, swapSides: true)
        let points = meshPoints(rig.solve(character: doodle, input: turned, deltaTime: 1))
        #expect(rig.sidesSwapped)
        for (p, q) in zip(points, doodle.mesh.vertices) { #expect(hypot(p.x - q.x, p.y - q.y) < 0.5) }

        // Edge-on, the shoulders say nothing: the last answer holds.
        var edgeOn = turned
        let middle = CGPoint(x: 240, y: 215)
        edgeOn.body[BodyJoint.leftShoulder] = CGPoint(x: middle.x + 2, y: middle.y)
        edgeOn.body[BodyJoint.rightShoulder] = CGPoint(x: middle.x - 2, y: middle.y)
        _ = rig.solve(character: doodle, input: edgeOn, deltaTime: 1.0 / 60)
        #expect(rig.sidesSwapped)
        _ = rig.solve(character: doodle, input: facing, deltaTime: 1.0 / 60)
        #expect(!rig.sidesSwapped)
    }

    @Test func fadesInAndOutAsAWhole() {
        let doodle = Self.doodle
        var rig = CharacterRig()
        rig.fadeSeconds = 0.3
        func opacity(_ items: [DrawItem]) -> CGFloat {
            if case .mesh(let mesh)? = items.first { return mesh.opacity }
            return 0
        }
        let input = wearer(matching: doodle.rest)
        #expect(abs(opacity(rig.solve(character: doodle, input: input, deltaTime: 0.15)) - 0.5) < 1e-6)
        #expect(opacity(rig.solve(character: doodle, input: input, deltaTime: 0.3)) == 1)
        // The legs go out of sight: the whole character stays, legs hanging as drawn.
        var upper = input
        for joint in [BodyJoint.leftKnee, BodyJoint.rightKnee, BodyJoint.leftAnkle, BodyJoint.rightAnkle] { upper.bodyVisible[joint] = false }
        let items = rig.solve(character: doodle, input: upper, deltaTime: 0.1)
        #expect(opacity(items) == 1)
        for (p, q) in zip(meshPoints(items), doodle.mesh.vertices) { #expect(hypot(p.x - q.x, p.y - q.y) < 0.5) }
        // Nobody there: it fades out and then draws nothing.
        let nobody = RigInput(body: input.body, bodyVisible: [Bool](repeating: false, count: 17))
        #expect(abs(opacity(rig.solve(character: doodle, input: nobody, deltaTime: 0.15)) - 0.5) < 1e-6)
        #expect(rig.solve(character: doodle, input: nobody, deltaTime: 0.3).isEmpty)
    }

    @Test func wearerProportionsStretchTheLimbs() {
        let doodle = Self.doodle
        var input = wearer(matching: doodle.rest)
        // An arm twice as long as drawn.
        let shoulder = doodle.rest[.left_shoulder]!, elbow = doodle.rest[.left_elbow]!, hand = doodle.rest[.left_hand]!
        input.body[BodyJoint.leftElbow] = CGPoint(x: shoulder.x + (elbow.x - shoulder.x) * 2, y: shoulder.y + (elbow.y - shoulder.y) * 2)
        input.body[BodyJoint.leftWrist] = CGPoint(x: input.body[BodyJoint.leftElbow].x + (hand.x - elbow.x) * 2, y: input.body[BodyJoint.leftElbow].y + (hand.y - elbow.y) * 2)
        let handPoint = doodle.mesh.vertices.indices.min { hypot(doodle.mesh.vertices[$0].x - hand.x, doodle.mesh.vertices[$0].y - hand.y) < hypot(doodle.mesh.vertices[$1].x - hand.x, doodle.mesh.vertices[$1].y - hand.y) }!
        var own = CharacterRig()
        let kept = meshPoints(own.solve(character: doodle, input: input, deltaTime: 1))[handPoint]
        #expect(hypot(kept.x - doodle.mesh.vertices[handPoint].x, kept.y - doodle.mesh.vertices[handPoint].y) < 1)
        var stretched = CharacterRig()
        stretched.proportions = .wearer
        let moved = meshPoints(stretched.solve(character: doodle, input: input, deltaTime: 1))[handPoint]
        #expect(hypot(moved.x - input.body[BodyJoint.leftWrist].x, moved.y - input.body[BodyJoint.leftWrist].y) < 16)
    }

    @Test func puppetWrapsACharacter() throws {
        let puppet = Puppet.drawn(Self.doodle)
        #expect(puppet.kindName == "Animated Drawings character")
        #expect(puppet.viewBox == CGRect(x: 0, y: 0, width: 480, height: 640))
        #expect(puppet.parts.count == 6)
        #expect(puppet.sceneryShapes.isEmpty)
        var rig = PuppetRig()
        let frame = rig.solve(puppet, input: wearer(matching: Self.doodle.rest), deltaTime: 1)
        #expect(frame.items.count == 1)
        #expect(frame.liveParts.count == 6)
        #expect(!frame.colliders.isEmpty)
        // A folder loads as a character, a file as a costume.
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("costumecore-\(UUID().uuidString)").appendingPathComponent("Doodle")
        defer { try? FileManager.default.removeItem(at: folder.deletingLastPathComponent()) }
        try ExampleCharacter.write(to: folder)
        guard case .drawn(let loaded) = try PuppetLoader.load(name: "Doodle", contentsOf: folder) else { Issue.record("not a character"); return }
        #expect(loaded.mesh.vertices.count == Self.doodle.mesh.vertices.count)
    }
}

@Suite struct MeshRenderingTests {
    static func restItem(_ doodle: DrawnCharacter) -> MeshDrawItem {
        MeshDrawItem(textureID: doodle.id, texture: doodle.texture, positions: doodle.mesh.vertices.map { SIMD2<Float>(Float($0.x), Float($0.y)) },
                     uvs: doodle.mesh.uvs, indices: doodle.mesh.indices, opacity: 1)
    }

    /// Draw items into a top-down context the size of the drawing.
    static func picture(_ items: [DrawItem]) -> CGImage? {
        let w = ExampleCharacter.width, h = ExampleCharacter.height
        guard let context = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.translateBy(x: 0, y: CGFloat(h))
        context.scaleBy(x: 1, y: -1)
        CostumeRenderer.draw(items, in: context)
        return context.makeImage()
    }

    @Test func cutOutIsTransparentOutsideTheMask() throws {
        let doodle = CharacterRigTests.doodle
        let bytes = try #require(MaskTools.rgbaBytes(doodle.texture))
        let w = ExampleCharacter.width
        #expect(bytes[(10 * w + 10) * 4 + 3] == 0)          // paper
        #expect(bytes[(300 * w + 240) * 4 + 3] == 255)      // jumper
        #expect(bytes[(300 * w + 240) * 4] > 200)           // and it is red
        #expect(bytes[(520 * w + 240) * 4 + 3] == 0)        // between the legs
    }

    @Test func slowDrawingAtRestIsTheDrawing() throws {
        let doodle = CharacterRigTests.doodle
        let drawn = try #require(Self.picture([.mesh(Self.restItem(doodle))]))
        #expect(meanDifference(drawn, doodle.texture, width: ExampleCharacter.width, height: ExampleCharacter.height) < 1.5)
    }

    @Test func rasteriserAtRestIsTheDrawing() throws {
        guard let rasteriser = MeshRasteriser() else { return }   // no Metal device here
        let doodle = CharacterRigTests.doodle
        let clip = CGRect(x: 0, y: 0, width: ExampleCharacter.width, height: ExampleCharacter.height)
        let items = rasteriser.rasterise([.mesh(Self.restItem(doodle))], clip: clip, scale: 1)
        guard case .image(let image, let rect, let opacity)? = items.first else { Issue.record("no picture"); return }
        #expect(opacity == 1)
        #expect(rect.minX >= 0 && rect.minY >= 0)
        #expect(image.width % 64 == 0)
        let drawn = try #require(Self.picture(items))
        #expect(meanDifference(drawn, doodle.texture, width: ExampleCharacter.width, height: ExampleCharacter.height) < 0.75)
        // Twice in a row gives the same picture, and a mesh off the stage gives none.
        let again = rasteriser.rasterise([.mesh(Self.restItem(doodle))], clip: clip, scale: 1)
        let second = try #require(Self.picture(again))
        #expect(meanDifference(drawn, second, width: ExampleCharacter.width, height: ExampleCharacter.height) == 0)
        #expect(rasteriser.rasterise(Self.restItem(doodle), clip: CGRect(x: 5000, y: 0, width: 100, height: 100)) == nil)
    }
}
