//
//  ExampleAvatar.swift
//  AvatarCore
//
//  Springy: a small figure made here, so there is a VRM, a GLB and a
//  Collada file to try and to test with that is nobody else's artwork.
//  Blocks on the bones, a ponytail on a chain of four joints (a spring
//  bone in the VRM versions), a face drawn on a small picture with a
//  cut-out fringe, a mouth that opens and eyelids that close as morph
//  targets, a see-through cape, a hat on a scaled node with no skin, and
//  a band on the left wrist so left can be told from right.
//
//  Metres, +Y up. The figure faces +Z with its left hand along +X, except
//  as VRM 0.x, which by that format's rule faces −Z.
//

import Foundation
import simd

public struct ExampleAvatar: Sendable {
    public enum Format: String, CaseIterable, Sendable {
        /// VRM 1.0 (VRMC_vrm, VRMC_springBone), VRoid's joint names.
        case vrm1
        /// VRM 0.x (the VRM extension), facing −Z.
        case vrm0
        /// A plain GLB with Mixamo's joint names and ordinary materials.
        case plain
    }

    public var format = Format.vrm1
    /// Joints called "n0", "n1" …, so that only the file's own bone list can say which is which.
    public var obscureNames = false
    /// Put the skeleton under an "Armature" node scaled to centimetres and turned on its side, as files converted from FBX often are.
    public var scaledArmature = false
    /// Extra joints strung out behind the head and bound to nothing, to try a skeleton as large as a long-haired model's.
    public var extraJoints = 0

    public init(format: Format = .vrm1, obscureNames: Bool = false, scaledArmature: Bool = false, extraJoints: Int = 0) {
        self.format = format
        self.obscureNames = obscureNames
        self.scaledArmature = scaledArmature
        self.extraJoints = extraJoints
    }

    // MARK: - The figure

    public struct Joint: Sendable {
        public var key: String
        public var name: String
        public var parent: Int
        public var position: SIMD3<Float>
        /// The VRM bone this is, if it is one.
        public var bone: String?
    }

    struct Part {
        var name: String
        var material: Int
        var positions: [SIMD3<Float>] = []
        var normals: [SIMD3<Float>] = []
        var uvs: [SIMD2<Float>] = []
        var indices: [UInt32] = []
        var joints: [SIMD4<UInt16>] = []
        var weights: [SIMD4<Float>] = []
        /// One list of offsets per morph target, in `Figure.targetNames` order.
        var targets: [[SIMD3<Float>]] = []

        mutating func add(_ position: SIMD3<Float>, _ normal: SIMD3<Float>, uv: SIMD2<Float> = SIMD2<Float>(0.04, 0.32), joint: Int, second: (joint: Int, weight: Float)? = nil) {
            positions.append(position)
            normals.append(normal)
            uvs.append(uv)
            if let second {
                joints.append(SIMD4<UInt16>(UInt16(joint), UInt16(second.joint), 0, 0))
                weights.append(SIMD4<Float>(1 - second.weight, second.weight, 0, 0))
            } else {
                joints.append(SIMD4<UInt16>(UInt16(joint), 0, 0, 0))
                weights.append(SIMD4<Float>(1, 0, 0, 0))
            }
        }

        /// A box from `a` to `b`, square in section, every corner on one joint.
        mutating func box(from a: SIMD3<Float>, to b: SIMD3<Float>, thickness: Float, depth: Float? = nil, joint: Int) {
            let along = b - a
            let length = simd_length(along)
            guard length > 1e-6 else { return }
            let z = along / length
            var x = simd_cross(abs(z.y) < 0.9 ? SIMD3<Float>(0, 1, 0) : SIMD3<Float>(0, 0, 1), z)
            x = simd_normalize(x)
            let y = simd_cross(z, x)
            let hx = x * (thickness / 2), hy = y * ((depth ?? thickness) / 2)
            let corners: [SIMD3<Float>] = [a - hx - hy, a + hx - hy, a + hx + hy, a - hx + hy, b - hx - hy, b + hx - hy, b + hx + hy, b - hx + hy]
            let faces: [([Int], SIMD3<Float>)] = [([0, 3, 2, 1], -z), ([4, 5, 6, 7], z), ([0, 1, 5, 4], -y), ([2, 3, 7, 6], y), ([1, 2, 6, 5], x), ([3, 0, 4, 7], -x)]
            for (face, normal) in faces {
                let base = UInt32(positions.count)
                for corner in face { add(corners[corner], normal, joint: joint) }
                indices += [base, base + 1, base + 2, base, base + 2, base + 3]
            }
        }

        /// A flat four-cornered piece, corners given anticlockwise as seen from the side its normal points to.
        mutating func quad(_ corners: [SIMD3<Float>], uvs quadUVs: [SIMD2<Float>]? = nil, joint: Int) {
            let normal = simd_normalize(simd_cross(corners[1] - corners[0], corners[2] - corners[0]))
            let base = UInt32(positions.count)
            for (k, corner) in corners.enumerated() { add(corner, normal, uv: quadUVs?[k] ?? SIMD2<Float>(0.04, 0.32), joint: joint) }
            indices += [base, base + 1, base + 2, base, base + 2, base + 3]
        }
    }

    struct Material {
        var name: String
        var colour: SIMD4<Float>
        var textured = false
        var alphaMode = "OPAQUE"
        var doubleSided = false
    }

    struct Figure {
        var joints: [Joint]
        var body: [Part]
        var face: [Part]
        var hat: Part
        var hatNode: (parent: Int, translation: SIMD3<Float>, scale: SIMD3<Float>)
        var materials: [Material]
        var picture: Data
        var targetNames = ["mouthOpen", "blinkLeft", "blinkRight"]
        func index(_ key: String) -> Int { joints.firstIndex { $0.key == key }! }
    }

    static let pictureSize = 64

    /// The face picture: a fringe with a zigzag cut out of it across the top quarter, then the face (eyes, and a mark on the figure's own left cheek).
    static func picture() -> Data {
        let size = pictureSize
        var pixels = [UInt8](repeating: 0, count: size * size * 4)
        func set(_ x: Int, _ y: Int, _ r: UInt8, _ g: UInt8, _ b: UInt8, _ a: UInt8 = 255) {
            let o = (y * size + x) * 4
            pixels[o] = r; pixels[o + 1] = g; pixels[o + 2] = b; pixels[o + 3] = a
        }
        for y in 0..<size {
            for x in 0..<size {
                if y < 16 {
                    let tooth = abs(x % 16 - 8)   // 0…8
                    set(x, y, 89, 51, 26, y < 7 + tooth ? 255 : 0)
                    continue
                }
                set(x, y, 237, 199, 158)
                for centre in [18, 46] {
                    let dx = Float(x - centre), dy = Float(y - 30)
                    if (dx / 7) * (dx / 7) + (dy / 5) * (dy / 5) <= 1 { set(x, y, 250, 250, 250) }
                    if dx * dx + dy * dy <= 9 { set(x, y, 40, 30, 60) }
                }
                let mx = Float(x - 52), my = Float(y - 46)
                if mx * mx + my * my <= 10 { set(x, y, 220, 60, 70) }
            }
        }
        return PNGWriter.png(width: size, height: size, pixels: pixels)
    }

    func jointName(_ key: String, index: Int) -> String {
        if obscureNames { return "n\(index)" }
        let vroid: [String: String] = [
            "root": "Root", "hips": "J_Bip_C_Hips", "spine": "J_Bip_C_Spine", "chest": "J_Bip_C_Chest", "upperChest": "J_Bip_C_UpperChest", "neck": "J_Bip_C_Neck", "head": "J_Bip_C_Head",
            "hair1": "J_Sec_Hair1_01", "hair2": "J_Sec_Hair2_01", "hair3": "J_Sec_Hair3_01", "hair4": "J_Sec_Hair4_01",
        ]
        let mixamo: [String: String] = [
            "root": "Root", "hips": "mixamorig:Hips", "spine": "mixamorig:Spine", "chest": "mixamorig:Spine1", "upperChest": "mixamorig:Spine2", "neck": "mixamorig:Neck", "head": "mixamorig:Head",
            "hair1": "Ponytail1", "hair2": "Ponytail2", "hair3": "Ponytail3", "hair4": "Ponytail4",
        ]
        if let name = (format == .plain ? mixamo : vroid)[key] { return name }
        let isLeft = key.hasPrefix("left")
        let part = String(key.dropFirst(isLeft ? 4 : 5))
        if format == .plain {
            let names = ["Eye": "Eye", "Shoulder": "Shoulder", "UpperArm": "Arm", "LowerArm": "ForeArm", "Hand": "Hand", "UpperLeg": "UpLeg", "LowerLeg": "Leg", "Foot": "Foot", "Toes": "ToeBase"]
            return "mixamorig:" + (isLeft ? "Left" : "Right") + (names[part] ?? part)
        }
        if part == "Eye" { return "J_Adj_\(isLeft ? "L" : "R")_FaceEye" }
        return "J_Bip_\(isLeft ? "L" : "R")_" + (part == "Toes" ? "ToeBase" : part)
    }

    func figure() -> Figure {
        var joints: [Joint] = []
        func add(_ key: String, _ parent: String?, _ position: SIMD3<Float>, bone: String? = nil) {
            joints.append(Joint(key: key, name: jointName(key, index: joints.count), parent: parent.map { p in joints.firstIndex { $0.key == p }! } ?? -1, position: position, bone: bone))
        }
        add("root", nil, .zero)
        add("hips", "root", SIMD3<Float>(0, 0.92, 0), bone: "hips")
        add("spine", "hips", SIMD3<Float>(0, 1.00, 0), bone: "spine")
        add("chest", "spine", SIMD3<Float>(0, 1.13, 0), bone: "chest")
        add("upperChest", "chest", SIMD3<Float>(0, 1.26, 0), bone: "upperChest")
        add("neck", "upperChest", SIMD3<Float>(0, 1.42, 0), bone: "neck")
        add("head", "neck", SIMD3<Float>(0, 1.52, 0), bone: "head")
        add("hair1", "head", SIMD3<Float>(0, 1.70, -0.13))
        add("hair2", "hair1", SIMD3<Float>(0, 1.60, -0.20))
        add("hair3", "hair2", SIMD3<Float>(0, 1.47, -0.22))
        add("hair4", "hair3", SIMD3<Float>(0, 1.34, -0.22))
        for (side, s) in [("left", Float(1)), ("right", Float(-1))] {
            add(side + "Eye", "head", SIMD3<Float>(0.044 * s, 1.67, 0.08), bone: side + "Eye")
            add(side + "Shoulder", "upperChest", SIMD3<Float>(0.06 * s, 1.38, 0), bone: side + "Shoulder")
            add(side + "UpperArm", side + "Shoulder", SIMD3<Float>(0.19 * s, 1.38, 0), bone: side + "UpperArm")
            add(side + "LowerArm", side + "UpperArm", SIMD3<Float>(0.46 * s, 1.38, 0), bone: side + "LowerArm")
            add(side + "Hand", side + "LowerArm", SIMD3<Float>(0.71 * s, 1.38, 0), bone: side + "Hand")
            add(side + "UpperLeg", "hips", SIMD3<Float>(0.09 * s, 0.88, 0), bone: side + "UpperLeg")
            add(side + "LowerLeg", side + "UpperLeg", SIMD3<Float>(0.09 * s, 0.48, 0), bone: side + "LowerLeg")
            add(side + "Foot", side + "LowerLeg", SIMD3<Float>(0.09 * s, 0.08, 0), bone: side + "Foot")
            add(side + "Toes", side + "Foot", SIMD3<Float>(0.09 * s, 0.02, 0.12), bone: side + "Toes")
        }
        // Strands of twenty, each hanging from the head.
        for k in 0..<max(0, extraJoints) {
            let strand = k / 20, link = k % 20
            let angle = Float(strand) * 0.4
            let position = SIMD3<Float>(sin(angle) * 0.1, 1.70 - Float(link) * 0.03, -0.1 - cos(angle) * 0.02)
            joints.append(Joint(key: "extra\(k)", name: obscureNames ? "x\(k)" : "J_Sec_Extra\(strand)_\(link)", parent: link == 0 ? joints.firstIndex { $0.key == "head" }! : joints.count - 1, position: position, bone: nil))
        }
        func index(_ key: String) -> Int { joints.firstIndex { $0.key == key }! }
        func at(_ key: String) -> SIMD3<Float> { joints[index(key)].position }

        let materials = [
            Material(name: "Skin", colour: SIMD4<Float>(0.93, 0.78, 0.62, 1)),                                              // 0
            Material(name: "Shirt", colour: SIMD4<Float>(0.95, 0.45, 0.35, 1)),                                             // 1
            Material(name: "Trousers", colour: SIMD4<Float>(0.25, 0.28, 0.45, 1)),                                          // 2
            Material(name: "Shoes", colour: SIMD4<Float>(0.15, 0.15, 0.17, 1)),                                             // 3
            Material(name: "Hair", colour: SIMD4<Float>(0.35, 0.20, 0.10, 1)),                                              // 4
            Material(name: "Face", colour: SIMD4<Float>(1, 1, 1, 1), textured: true),                                       // 5
            Material(name: "Mouth", colour: SIMD4<Float>(0.45, 0.10, 0.12, 1)),                                             // 6
            Material(name: "Fringe", colour: SIMD4<Float>(1, 1, 1, 1), textured: true, alphaMode: "MASK", doubleSided: true), // 7
            Material(name: "Cape", colour: SIMD4<Float>(0.30, 0.55, 0.95, 0.45), alphaMode: "BLEND", doubleSided: true),    // 8
            Material(name: "Band", colour: SIMD4<Float>(0.20, 0.65, 0.45, 1)),                                              // 9
        ]

        // The body: one part per material.
        var skin = Part(name: "Skin", material: 0), shirt = Part(name: "Shirt", material: 1), trousers = Part(name: "Trousers", material: 2)
        var shoes = Part(name: "Shoes", material: 3), hair = Part(name: "Hair", material: 4), cape = Part(name: "Cape", material: 8), band = Part(name: "Band", material: 9)
        trousers.box(from: at("hips") - SIMD3<Float>(0, 0.06, 0), to: at("spine"), thickness: 0.28, depth: 0.18, joint: index("hips"))
        shirt.box(from: at("spine"), to: at("chest"), thickness: 0.27, depth: 0.18, joint: index("spine"))
        shirt.box(from: at("chest"), to: at("upperChest"), thickness: 0.28, depth: 0.19, joint: index("chest"))
        shirt.box(from: at("upperChest"), to: at("neck"), thickness: 0.30, depth: 0.19, joint: index("upperChest"))
        skin.box(from: at("neck"), to: at("head"), thickness: 0.09, joint: index("neck"))
        for (side, s) in [("left", Float(1)), ("right", Float(-1))] {
            shirt.box(from: at(side + "UpperArm"), to: at(side + "LowerArm"), thickness: 0.09, joint: index(side + "UpperArm"))
            skin.box(from: at(side + "LowerArm"), to: at(side + "Hand"), thickness: 0.075, joint: index(side + "LowerArm"))
            skin.box(from: at(side + "Hand"), to: at(side + "Hand") + SIMD3<Float>(0.09 * s, 0, 0), thickness: 0.07, depth: 0.03, joint: index(side + "Hand"))
            trousers.box(from: at(side + "UpperLeg"), to: at(side + "LowerLeg"), thickness: 0.13, joint: index(side + "UpperLeg"))
            trousers.box(from: at(side + "LowerLeg"), to: at(side + "Foot"), thickness: 0.10, joint: index(side + "LowerLeg"))
            shoes.box(from: at(side + "Foot"), to: at(side + "Toes"), thickness: 0.09, joint: index(side + "Foot"))
            shoes.box(from: at(side + "Toes"), to: at(side + "Toes") + SIMD3<Float>(0, 0, 0.07), thickness: 0.08, depth: 0.04, joint: index(side + "Toes"))
        }
        band.box(from: at("leftLowerArm") + SIMD3<Float>(0.17, 0, 0), to: at("leftLowerArm") + SIMD3<Float>(0.21, 0, 0), thickness: 0.095, joint: index("leftLowerArm"))
        // Hair: a cap, a back, and the ponytail, a square tube with a ring at each joint and one half-way between,
        // shared between the two joints either side.
        hair.box(from: SIMD3<Float>(0, 1.74, -0.01), to: SIMD3<Float>(0, 1.775, -0.01), thickness: 0.22, depth: 0.23, joint: index("head"))
        hair.box(from: SIMD3<Float>(0, 1.56, -0.115), to: SIMD3<Float>(0, 1.74, -0.115), thickness: 0.22, depth: 0.03, joint: index("head"))
        let chain = ["hair1", "hair2", "hair3", "hair4"]
        var rings: [(centre: SIMD3<Float>, joint: Int, second: (joint: Int, weight: Float)?, width: Float)] = []
        for (k, key) in chain.enumerated() {
            rings.append((at(key), index(key), nil, 0.07 - Float(k) * 0.008))
            if k + 1 < chain.count { rings.append(((at(key) + at(chain[k + 1])) / 2, index(key), (index(chain[k + 1]), 0.5), 0.066 - Float(k) * 0.008)) }
        }
        rings.append((at("hair4") + SIMD3<Float>(0, -0.11, 0), index("hair4"), nil, 0.02))
        let ringBase = UInt32(hair.positions.count)
        for (r, ring) in rings.enumerated() {
            let next = rings[min(r + 1, rings.count - 1)].centre, previous = rings[max(r - 1, 0)].centre
            let along = simd_normalize(next - previous)
            let x = SIMD3<Float>(1, 0, 0), y = simd_normalize(simd_cross(along, x))
            for corner in 0..<4 {
                let angle = Float(corner) * .pi / 2 + .pi / 4
                let out = x * cos(angle) + y * sin(angle)
                hair.add(ring.centre + out * ring.width * 0.7071, out, joint: ring.joint, second: ring.second)
            }
        }
        for r in 0..<rings.count - 1 {
            for corner in 0..<4 {
                let a = ringBase + UInt32(r * 4 + corner), b = ringBase + UInt32(r * 4 + (corner + 1) % 4)
                let c = a + 4, d = b + 4
                hair.indices += [a, b, d, a, d, c]
            }
        }
        // The cape hangs from the shoulders down the back.
        cape.quad([SIMD3<Float>(-0.17, 1.40, -0.105), SIMD3<Float>(0.17, 1.40, -0.105), SIMD3<Float>(0.22, 0.75, -0.16), SIMD3<Float>(-0.22, 0.75, -0.16)], joint: index("upperChest"))

        // The face: the head as a box whose front carries the picture, the fringe, the mouth and the eyelids.
        let head = index("head")
        let w: Float = 0.10, top: Float = 1.74, bottom: Float = 1.50, front: Float = 0.10, back: Float = -0.10
        func faceUV(_ p: SIMD3<Float>) -> SIMD2<Float> { SIMD2<Float>((p.x + w) / (2 * w), 0.25 + (top - p.y) / (top - bottom) * 0.75) }
        var faceSkin = Part(name: "Face", material: 5), fringe = Part(name: "Fringe", material: 7), mouth = Part(name: "Mouth", material: 6), lids = Part(name: "Lids", material: 0)
        let frontCorners = [SIMD3<Float>(-w, bottom, front), SIMD3<Float>(w, bottom, front), SIMD3<Float>(w, top, front), SIMD3<Float>(-w, top, front)]
        faceSkin.quad(frontCorners, uvs: frontCorners.map(faceUV), joint: head)
        faceSkin.quad([SIMD3<Float>(w, bottom, back), SIMD3<Float>(-w, bottom, back), SIMD3<Float>(-w, top, back), SIMD3<Float>(w, top, back)], joint: head)
        faceSkin.quad([SIMD3<Float>(w, bottom, front), SIMD3<Float>(w, bottom, back), SIMD3<Float>(w, top, back), SIMD3<Float>(w, top, front)], joint: head)
        faceSkin.quad([SIMD3<Float>(-w, bottom, back), SIMD3<Float>(-w, bottom, front), SIMD3<Float>(-w, top, front), SIMD3<Float>(-w, top, back)], joint: head)
        faceSkin.quad([SIMD3<Float>(-w, top, front), SIMD3<Float>(w, top, front), SIMD3<Float>(w, top, back), SIMD3<Float>(-w, top, back)], joint: head)
        faceSkin.quad([SIMD3<Float>(-w, bottom, back), SIMD3<Float>(w, bottom, back), SIMD3<Float>(w, bottom, front), SIMD3<Float>(-w, bottom, front)], joint: head)
        fringe.quad([SIMD3<Float>(-w, 1.675, front + 0.004), SIMD3<Float>(w, 1.675, front + 0.004), SIMD3<Float>(w, top, front + 0.004), SIMD3<Float>(-w, top, front + 0.004)],
                    uvs: [SIMD2<Float>(0, 0.25), SIMD2<Float>(1, 0.25), SIMD2<Float>(1, 0), SIMD2<Float>(0, 0)], joint: head)
        mouth.quad([SIMD3<Float>(-0.03, 1.549, front + 0.001), SIMD3<Float>(0.03, 1.549, front + 0.001), SIMD3<Float>(0.03, 1.561, front + 0.001), SIMD3<Float>(-0.03, 1.561, front + 0.001)], joint: head)
        for s in [Float(1), Float(-1)] {   // left first
            let x = 0.044 * s
            lids.quad([SIMD3<Float>(x - 0.026, 1.693, front + 0.002), SIMD3<Float>(x + 0.026, 1.693, front + 0.002), SIMD3<Float>(x + 0.026, 1.698, front + 0.002), SIMD3<Float>(x - 0.026, 1.698, front + 0.002)], joint: head)
        }
        func zeros(_ part: Part) -> [SIMD3<Float>] { [SIMD3<Float>](repeating: .zero, count: part.positions.count) }
        faceSkin.targets = [zeros(faceSkin), zeros(faceSkin), zeros(faceSkin)]
        fringe.targets = [zeros(fringe), zeros(fringe), zeros(fringe)]
        var open = zeros(mouth)
        open[0] = SIMD3<Float>(0, -0.03, 0); open[1] = SIMD3<Float>(0, -0.03, 0); open[2] = SIMD3<Float>(0, 0.004, 0); open[3] = SIMD3<Float>(0, 0.004, 0)
        mouth.targets = [open, zeros(mouth), zeros(mouth)]
        var closeLeft = zeros(lids), closeRight = zeros(lids)
        closeLeft[0] = SIMD3<Float>(0, -0.052, 0); closeLeft[1] = SIMD3<Float>(0, -0.052, 0)
        closeRight[4] = SIMD3<Float>(0, -0.052, 0); closeRight[5] = SIMD3<Float>(0, -0.052, 0)
        lids.targets = [zeros(lids), closeLeft, closeRight]

        // The hat: its own node, with a scale, and no skin.
        var hat = Part(name: "Hat", material: 9)
        hat.box(from: SIMD3<Float>(0, 0, 0), to: SIMD3<Float>(0, 0.03, 0), thickness: 0.2, joint: 0)
        hat.box(from: SIMD3<Float>(0, 0.03, 0), to: SIMD3<Float>(0, 0.10, 0), thickness: 0.1, joint: 0)
        let hatNode = (parent: head, translation: SIMD3<Float>(0, 0.255, -0.01), scale: SIMD3<Float>(1.3, 1, 1.3))

        var figure = Figure(joints: joints, body: [skin, shirt, trousers, shoes, hair, cape, band], face: [faceSkin, fringe, mouth, lids], hat: hat, hatNode: hatNode,
                            materials: materials, picture: Self.picture())
        if format == .vrm0 {
            // VRM 0.x figures face −Z: the whole figure turned half round, its left still its left.
            func turned(_ v: SIMD3<Float>) -> SIMD3<Float> { SIMD3<Float>(-v.x, v.y, -v.z) }
            for i in figure.joints.indices { figure.joints[i].position = turned(figure.joints[i].position) }
            func turn(_ part: inout Part) {
                part.positions = part.positions.map(turned)
                part.normals = part.normals.map(turned)
                part.targets = part.targets.map { $0.map(turned) }
            }
            for i in figure.body.indices { turn(&figure.body[i]) }
            for i in figure.face.indices { turn(&figure.face[i]) }
            figure.hatNode.translation = turned(figure.hatNode.translation)
        }
        return figure
    }

    /// The joints (name, parent, where it is in metres) and which VRM bone each is: what a reader should find.
    public var joints: [Joint] { figure().joints }

    // MARK: - GLB

    public func glb() -> Data {
        let figure = figure()
        var builder = GLBBuilder()
        var nodes: [[String: JSONValue]] = []

        // With an armature, everything under it is in its turned, centimetre space.
        let armature = simd_float4x4(simd_quatf(angle: -.pi / 2, axis: SIMD3<Float>(1, 0, 0))) * simd_float4x4(diagonal: SIMD4<Float>(0.01, 0.01, 0.01, 1))
        let space = scaledArmature ? armature : matrix_identity_float4x4
        let intoSpace = simd_inverse(space)
        func local(_ v: SIMD3<Float>) -> SIMD3<Float> { let r = intoSpace * SIMD4<Float>(v, 0); return SIMD3<Float>(r.x, r.y, r.z) }

        var children = [[Int]](repeating: [], count: figure.joints.count)
        for (i, joint) in figure.joints.enumerated() where joint.parent >= 0 { children[joint.parent].append(i) }
        for (i, joint) in figure.joints.enumerated() {
            let offset = joint.parent >= 0 ? joint.position - figure.joints[joint.parent].position : joint.position
            let t = local(offset)
            var node: [String: JSONValue] = ["name": .string(joint.name), "translation": .numbers([t.x, t.y, t.z])]
            if !children[i].isEmpty { node["children"] = .numbers(children[i]) }
            nodes.append(node)
        }
        let jointCount = figure.joints.count
        var roots: [Int] = [0]
        if scaledArmature {
            let q = simd_quatf(angle: -.pi / 2, axis: SIMD3<Float>(1, 0, 0))
            nodes.append(["name": "Armature", "children": [0], "rotation": .numbers([q.imag.x, q.imag.y, q.imag.z, q.real]), "scale": .numbers([Float(0.01), 0.01, 0.01])])
            roots = [nodes.count - 1]
        }
        // The hat hangs from the head.
        let hatNodeIndex = nodes.count
        let hatTranslation = local(figure.hatNode.translation)
        nodes.append(["name": "Hat", "mesh": 2, "translation": .numbers([hatTranslation.x, hatTranslation.y, hatTranslation.z]),
                      "scale": .numbers([figure.hatNode.scale.x, figure.hatNode.scale.y, figure.hatNode.scale.z])])
        var headNode = nodes[figure.hatNode.parent]
        headNode["children"] = .numbers((headNode["children"]?.array?.compactMap(\.int) ?? []) + [hatNodeIndex])
        nodes[figure.hatNode.parent] = headNode
        if scaledArmature {
            // Under the armature the hat's box would come out a hundredth of the size and on its side: undo that on its node.
            let undo = simd_quatf(angle: .pi / 2, axis: SIMD3<Float>(1, 0, 0))
            nodes[hatNodeIndex]["rotation"] = .numbers([undo.imag.x, undo.imag.y, undo.imag.z, undo.real])
            nodes[hatNodeIndex]["scale"] = .numbers([figure.hatNode.scale.x * 100, figure.hatNode.scale.y * 100, figure.hatNode.scale.z * 100])
        }
        let bodyNode = nodes.count
        nodes.append(["name": "Body", "mesh": 0, "skin": 0])
        let faceNode = nodes.count
        nodes.append(["name": "Face", "mesh": 1, "skin": 0])
        roots += [bodyNode, faceNode]

        // One skin over every joint: the inverse of where each joint stands.
        let inverseBinds: [simd_float4x4] = figure.joints.map { joint in
            var world = space
            let p = joint.position
            world.columns.3 = SIMD4<Float>(p.x, p.y, p.z, 1)
            return simd_inverse(world)
        }
        let inverseBindAccessor = builder.accessor(inverseBinds)

        func primitive(_ part: Part, skinned: Bool) -> JSONValue {
            var attributes: [String: JSONValue] = [
                "POSITION": .number(Double(builder.accessor(part.positions, withBounds: true))),
                "NORMAL": .number(Double(builder.accessor(part.normals))),
                "TEXCOORD_0": .number(Double(builder.accessor(part.uvs))),
            ]
            if skinned {
                attributes["JOINTS_0"] = .number(Double(builder.accessor(joints: part.joints)))
                attributes["WEIGHTS_0"] = .number(Double(builder.accessor(part.weights)))
            }
            var primitive: [String: JSONValue] = ["attributes": .object(attributes), "indices": .number(Double(builder.accessor(indices: part.indices))), "material": .number(Double(part.material))]
            if !part.targets.isEmpty {
                primitive["targets"] = .array(part.targets.map { ["POSITION": .number(Double(builder.accessor($0, withBounds: true, target: nil)))] })
            }
            return .object(primitive)
        }
        let targetNames = JSONValue.array(figure.targetNames.map { .string($0) })
        let meshes: [JSONValue] = [
            ["name": "Body", "primitives": .array(figure.body.map { primitive($0, skinned: true) })],
            ["name": "Face", "primitives": .array(figure.face.map { primitive($0, skinned: true) }), "extras": ["targetNames": targetNames]],
            ["name": "Hat", "primitives": [primitive(figure.hat, skinned: false)]],
        ]

        let pictureView = builder.view(figure.picture)
        let materials: [JSONValue] = figure.materials.map { material in
            // The colours above are as they should look; glTF wants them linear.
            func linear(_ c: Float) -> Float { c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4) }
            var pbr: [String: JSONValue] = ["baseColorFactor": .numbers([linear(material.colour.x), linear(material.colour.y), linear(material.colour.z), material.colour.w]), "metallicFactor": 0, "roughnessFactor": 0.8]
            if material.textured { pbr["baseColorTexture"] = ["index": 0] }
            var out: [String: JSONValue] = ["name": .string(material.name), "pbrMetallicRoughness": .object(pbr)]
            if format == .plain, material.name == "Band" {
                // The wrist band stands in for the materials real files have: shine and bumps read from pictures.
                pbr["metallicFactor"] = 1
                pbr["roughnessFactor"] = 1
                pbr["metallicRoughnessTexture"] = ["index": 0]
                out["pbrMetallicRoughness"] = .object(pbr)
                out["normalTexture"] = ["index": 0, "scale": 1]
                out["emissiveFactor"] = .numbers([Float(0.02), 0.08, 0.05])
            }
            if material.alphaMode != "OPAQUE" { out["alphaMode"] = .string(material.alphaMode) }
            if material.alphaMode == "MASK" { out["alphaCutoff"] = 0.5 }
            if material.doubleSided { out["doubleSided"] = true }
            if format == .vrm1 { out["extensions"] = ["VRMC_materials_mtoon": ["specVersion": "1.0", "shadeColorFactor": .numbers([material.colour.x * 0.8, material.colour.y * 0.8, material.colour.z * 0.8])]] }
            return .object(out)
        }

        builder.root["scene"] = 0
        builder.root["scenes"] = [["name": "Springy", "nodes": .numbers(roots)]]
        builder.root["nodes"] = .array(nodes.map { .object($0) })
        builder.root["meshes"] = .array(meshes)
        builder.root["skins"] = [["name": "Skeleton", "joints": .numbers(Array(0..<jointCount)), "inverseBindMatrices": .number(Double(inverseBindAccessor)), "skeleton": 0]]
        builder.root["materials"] = .array(materials)
        builder.root["textures"] = [["source": 0, "sampler": 0]]
        builder.root["samplers"] = [["magFilter": 9728, "minFilter": 9728, "wrapS": 33071, "wrapT": 33071]]
        builder.root["images"] = [["name": "Springy face", "mimeType": "image/png", "bufferView": .number(Double(pictureView))]]

        let bones = figure.joints.enumerated().compactMap { index, joint in joint.bone.map { ($0, index) } }
        let hairNodes = ["hair1", "hair2", "hair3", "hair4"].map(figure.index)
        let chest = figure.index("upperChest"), head = figure.index("head")
        let meta = (name: "Springy", version: "1.0", author: "TrackOSC")
        switch format {
        case .plain:
            break
        case .vrm1:
            builder.root["extensionsUsed"] = ["VRMC_vrm", "VRMC_springBone", "VRMC_materials_mtoon"]
            var humanBones: [String: JSONValue] = [:]
            for (bone, node) in bones { humanBones[bone] = ["node": .number(Double(node))] }
            func bind(_ target: Int) -> JSONValue { ["node": .number(Double(faceNode)), "index": .number(Double(target)), "weight": 1] }
            let vrm: JSONValue = [
                "specVersion": "1.0",
                "meta": [
                    "name": .string(meta.name), "version": .string(meta.version), "authors": [.string(meta.author)],
                    "copyrightInformation": "Made by code in the TrackOSC project; no rights reserved.",
                    "licenseUrl": "https://vrm.dev/licenses/1.0/", "avatarPermission": "everyone",
                    "allowExcessivelyViolentUsage": false, "allowExcessivelySexualUsage": false, "commercialUsage": "corporation",
                    "allowPoliticalOrReligiousUsage": false, "allowAntisocialOrHateUsage": false,
                    "creditNotation": "unnecessary", "allowRedistribution": true, "modification": "allowModificationRedistribution",
                ],
                "humanoid": ["humanBones": .object(humanBones)],
                "expressions": ["preset": [
                    "aa": ["morphTargetBinds": [bind(0)], "isBinary": false],
                    "blink": ["morphTargetBinds": [bind(1), bind(2)], "isBinary": false],
                    "blinkLeft": ["morphTargetBinds": [bind(1)], "isBinary": false],
                    "blinkRight": ["morphTargetBinds": [bind(2)], "isBinary": false],
                ]],
                "lookAt": ["type": "bone", "offsetFromHeadBone": .numbers([Float(0), 0.15, 0.08])],
            ]
            let joints: [JSONValue] = hairNodes.map { ["node": .number(Double($0)), "hitRadius": 0.03, "stiffness": 1.0, "gravityPower": 0.2, "gravityDir": .numbers([Float(0), -1, 0]), "dragForce": 0.4] }
            let springBone: JSONValue = [
                "specVersion": "1.0",
                "colliders": [
                    ["node": .number(Double(chest)), "shape": ["capsule": ["offset": .numbers([Float(0), -0.2, -0.02]), "radius": 0.13, "tail": .numbers([Float(0), 0.1, -0.02])]]],
                    ["node": .number(Double(head)), "shape": ["sphere": ["offset": .numbers([Float(0), 0.1, 0]), "radius": 0.12]]],
                ],
                "colliderGroups": [["name": "Body", "colliders": [0, 1]]],
                "springs": [["name": "Ponytail", "joints": .array(joints), "colliderGroups": [0]]],
            ]
            builder.root["extensions"] = ["VRMC_vrm": vrm, "VRMC_springBone": springBone]
        case .vrm0:
            builder.root["extensionsUsed"] = ["VRM"]
            let humanBones: [JSONValue] = bones.map { ["bone": .string($0.0), "node": .number(Double($0.1)), "useDefaultValues": true] }
            func bind(_ target: Int) -> JSONValue { ["mesh": 1, "index": .number(Double(target)), "weight": 100] }
            func group(_ name: String, _ preset: String, _ binds: [JSONValue]) -> JSONValue { ["name": .string(name), "presetName": .string(preset), "binds": .array(binds), "materialValues": [], "isBinary": false] }
            let vrm: JSONValue = [
                "exporterVersion": "TrackOSC avatar-example", "specVersion": "0.0",
                "meta": [
                    "title": .string(meta.name), "version": .string(meta.version), "author": .string(meta.author), "contactInformation": "", "reference": "",
                    "allowedUserName": "Everyone", "violentUssageName": "Disallow", "sexualUssageName": "Disallow", "commercialUssageName": "Allow",
                    "otherPermissionUrl": "", "licenseName": "CC0", "otherLicenseUrl": "",
                ],
                "humanoid": ["humanBones": .array(humanBones)],
                "firstPerson": ["lookAtTypeName": "Bone"],
                "blendShapeMaster": ["blendShapeGroups": [
                    group("A", "a", [bind(0)]), group("Blink", "blink", [bind(1), bind(2)]), group("Blink_L", "blink_l", [bind(1)]), group("Blink_R", "blink_r", [bind(2)]),
                ]],
                "secondaryAnimation": [
                    "boneGroups": [[
                        "comment": "Ponytail", "stiffiness": 1.0, "gravityPower": 0.2, "gravityDir": ["x": 0, "y": -1, "z": 0], "dragForce": 0.4, "center": -1, "hitRadius": 0.03,
                        "bones": [.number(Double(hairNodes[0]))], "colliderGroups": [0, 1],
                    ]],
                    "colliderGroups": [
                        ["node": .number(Double(chest)), "colliders": [["offset": ["x": 0, "y": -0.05, "z": 0.02], "radius": 0.14]]],
                        ["node": .number(Double(head)), "colliders": [["offset": ["x": 0, "y": 0.1, "z": 0], "radius": 0.12]]],
                    ],
                ],
                "materialProperties": .array(figure.materials.map { ["name": .string($0.name), "shader": "VRM/MToon", "renderQueue": 2000, "floatProperties": [:], "vectorProperties": [:], "textureProperties": [:], "keywordMap": [:], "tagMap": [:]] }),
            ]
            builder.root["extensions"] = ["VRM": vrm]
        }
        return builder.glb()
    }
}
