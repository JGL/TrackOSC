//
//  SourceScene.swift
//  AvatarCore
//
//  A file's figure as the file has it: nodes with their own transforms
//  (scales and all), skins that name some of those nodes as joints with
//  inverse bind matrices, and meshes hanging from nodes. glTF and Collada
//  both arrive in this shape; `bake()` turns it into an `AvatarScene`.
//
//  Baking moves every point to where it stands at rest and gives every
//  joint a rigid rest transform. That removes, in one go, the things that
//  differ between files and would otherwise each need care: scaled or
//  turned parent nodes (centimetres, Z up), a bind pose that is not the
//  rest pose, two skins binding one node differently, and meshes with no
//  skin at all (which become rigidly bound to their node's joint).
//

import Foundation
import simd

public struct SourceScene: Sendable {
    public struct Node: Sendable {
        public var name: String
        /// −1 for a root.
        public var parent: Int
        public var local: simd_float4x4
        public init(name: String, parent: Int, local: simd_float4x4) {
            self.name = name; self.parent = parent; self.local = local
        }
    }

    public struct Skin: Sendable {
        /// Node indices.
        public var joints: [Int]
        /// One per joint; identity where the file gives none.
        public var inverseBinds: [simd_float4x4]
        /// Applied to the points before the inverse binds (Collada's bind shape matrix).
        public var bindShape = matrix_identity_float4x4
        public init(joints: [Int], inverseBinds: [simd_float4x4], bindShape: simd_float4x4 = matrix_identity_float4x4) {
            self.joints = joints; self.inverseBinds = inverseBinds; self.bindShape = bindShape
        }
    }

    public struct Target: Sendable {
        public var name: String
        public var offsets: [SIMD3<Float>]
        public init(name: String, offsets: [SIMD3<Float>]) { self.name = name; self.offsets = offsets }
    }

    public struct Primitive: Sendable {
        public var name = ""
        public var positions: [SIMD3<Float>] = []
        public var normals: [SIMD3<Float>]?
        public var uvs: [SIMD2<Float>]?
        /// Triangles.
        public var indices: [UInt32] = []
        /// Indices into the skin's joints, and their weights.
        public var joints: [SIMD4<UInt16>]?
        public var weights: [SIMD4<Float>]?
        public var targets: [Target] = []
        public var material: Int?
        public init() {}
    }

    public struct Mesh: Sendable {
        public var node: Int
        public var skin: Int?
        public var primitives: [Primitive]
        /// The file's own number for this mesh.
        public var source: Int
        public init(node: Int, skin: Int?, primitives: [Primitive], source: Int) {
            self.node = node; self.skin = skin; self.primitives = primitives; self.source = source
        }
    }

    public var nodes: [Node] = []
    public var skins: [Skin] = []
    public var meshes: [Mesh] = []
    public var materials: [AvatarScene.Material] = []
    public var images: [AvatarScene.Image] = []
    public var warnings: [String] = []
    /// Nodes to keep as joints even if no mesh is bound to them (a VRM's bones, springs and colliders).
    public var keptNodes: Set<Int> = []

    public init() {}

    // MARK: - Baking

    public func bake() -> AvatarScene {
        var scene = AvatarScene()
        scene.materials = materials
        scene.images = images
        scene.warnings = warnings
        let count = nodes.count

        // Parents first, and never round a loop.
        var children = [[Int]](repeating: [], count: count)
        var roots: [Int] = []
        for (index, node) in nodes.enumerated() {
            if node.parent >= 0, node.parent < count, node.parent != index { children[node.parent].append(index) } else { roots.append(index) }
        }
        var order: [Int] = [], seen = [Bool](repeating: false, count: count)
        var stack = Array(roots.reversed())
        while let next = stack.popLast() {
            guard !seen[next] else { continue }
            seen[next] = true
            order.append(next)
            stack.append(contentsOf: children[next].reversed())
        }
        var world = [simd_float4x4](repeating: matrix_identity_float4x4, count: count)
        for index in order {
            let parent = nodes[index].parent
            world[index] = parent >= 0 && parent < count && seen[parent] && parent != index ? world[parent] * nodes[index].local : nodes[index].local
        }

        // Which nodes become joints: those something is bound to, those asked for, and everything above them.
        var needed = [Bool](repeating: false, count: count)
        func need(_ node: Int) {
            var current = node
            while current >= 0, current < count, seen[current], !needed[current] {
                needed[current] = true
                current = nodes[current].parent
            }
        }
        for mesh in meshes {
            if let skinIndex = mesh.skin, skins.indices.contains(skinIndex), mesh.primitives.contains(where: { $0.joints != nil && $0.weights != nil }) {
                skins[skinIndex].joints.forEach(need)
            }
            need(mesh.node)   // an unskinned mesh, or a stray point, rides on its own node
        }
        keptNodes.forEach(need)

        for index in order where needed[index] {
            let parentNode = nodes[index].parent
            let parent = parentNode >= 0 ? (scene.jointOfNode[parentNode] ?? -1) : -1
            let matrix = world[index]
            let rotation = Self.rotation(of: matrix) ?? (parent >= 0 ? scene.joints[parent].restRotation : simd_quatf(angle: 0, axis: SIMD3<Float>(0, 1, 0)))
            scene.jointOfNode[index] = scene.joints.count
            scene.joints.append(AvatarScene.Joint(name: nodes[index].name, parent: parent, restRotation: rotation,
                                                  restPosition: SIMD3<Float>(matrix.columns.3.x, matrix.columns.3.y, matrix.columns.3.z), node: index))
        }

        var reducedJoints = false, droppedTriangles = 0, madeNormals = false
        for mesh in meshes {
            guard mesh.node >= 0, mesh.node < count, seen[mesh.node] else { continue }
            let skin = mesh.skin.flatMap { skins.indices.contains($0) ? skins[$0] : nil }
            // Where each of the skin's joints carries a point at rest, and which unified joint it is.
            var carry: [simd_float4x4] = [], unified: [UInt16] = []
            if let skin {
                for (k, node) in skin.joints.enumerated() {
                    let valid = node >= 0 && node < count && seen[node]
                    let inverseBind = k < skin.inverseBinds.count ? skin.inverseBinds[k] : matrix_identity_float4x4
                    carry.append((valid ? world[node] : matrix_identity_float4x4) * inverseBind * skin.bindShape)
                    unified.append(UInt16(clamping: valid ? (scene.jointOfNode[node] ?? 0) : 0))
                }
            }
            let rigidJoint = UInt16(clamping: scene.jointOfNode[mesh.node] ?? 0)
            let rigidCarry = world[mesh.node]

            for source in mesh.primitives {
                let vertexCount = source.positions.count
                guard vertexCount > 0 else { continue }
                var out = AvatarScene.Primitive(name: source.name, positions: [], normals: [], uvs: nil, indices: [], jointIndices: [], jointWeights: [], targets: [],
                                                material: source.material.flatMap { materials.indices.contains($0) ? $0 : nil }, mesh: mesh.source)
                out.positions.reserveCapacity(vertexCount)
                out.jointIndices.reserveCapacity(vertexCount)
                out.jointWeights.reserveCapacity(vertexCount)
                let isSkinned = !carry.isEmpty && source.joints?.count == vertexCount && source.weights?.count == vertexCount
                let hasNormals = source.normals?.count == vertexCount
                var linear: [simd_float3x3] = []   // per point, for the morph targets
                let needsLinear = !source.targets.isEmpty
                var isPlain = true                 // every point carried by the identity
                var mirrored = false
                var normals: [SIMD3<Float>] = []

                for v in 0..<vertexCount {
                    var matrix = rigidCarry
                    var joints = SIMD4<UInt16>(rigidJoint, 0, 0, 0)
                    var weights = SIMD4<Float>(1, 0, 0, 0)
                    if isSkinned, let sourceJoints = source.joints, let sourceWeights = source.weights {
                        var w = sourceWeights[v]
                        let j = sourceJoints[v]
                        for k in 0..<4 {
                            if !(w[k] > 0) || !w[k].isFinite { w[k] = 0 }
                            if Int(j[k]) >= carry.count { if w[k] > 0 { reducedJoints = true }; w[k] = 0 }
                        }
                        var total = w.x + w.y + w.z + w.w
                        if total <= 1e-8, Int(j.x) < carry.count {
                            // A point nothing claims goes wholly to its first joint.
                            w = SIMD4<Float>(1, 0, 0, 0)
                            total = 1
                        }
                        if total > 1e-8 {
                            w /= total
                            var blended = simd_float4x4(0)
                            for k in 0..<4 where w[k] > 0 { blended = blended + carry[Int(j[k])] * w[k] }
                            matrix = blended
                            joints = SIMD4<UInt16>(w.x > 0 ? unified[Int(j.x)] : 0, w.y > 0 ? unified[Int(j.y)] : 0, w.z > 0 ? unified[Int(j.z)] : 0, w.w > 0 ? unified[Int(j.w)] : 0)
                            weights = w
                        }   // else it stays with the mesh's own node
                    }
                    let p = matrix * SIMD4<Float>(source.positions[v], 1)
                    out.positions.append(SIMD3<Float>(p.x, p.y, p.z))
                    out.jointIndices.append(joints)
                    out.jointWeights.append(weights)
                    let m3 = simd_float3x3(columns: (SIMD3<Float>(matrix.columns.0.x, matrix.columns.0.y, matrix.columns.0.z), SIMD3<Float>(matrix.columns.1.x, matrix.columns.1.y, matrix.columns.1.z),
                                                     SIMD3<Float>(matrix.columns.2.x, matrix.columns.2.y, matrix.columns.2.z)))
                    if isPlain, !Self.isIdentity(matrix) { isPlain = false }
                    if needsLinear { linear.append(m3) }
                    if v == 0 { mirrored = simd_determinant(m3) < 0 }
                    if hasNormals, let sourceNormals = source.normals {
                        // Normals go by the inverse transpose, which is the cofactor matrix over the determinant.
                        let c = m3.columns
                        let cofactor = simd_float3x3(columns: (simd_cross(c.1, c.2), simd_cross(c.2, c.0), simd_cross(c.0, c.1)))
                        var n = cofactor * sourceNormals[v]
                        if mirrored { n = -n }
                        let length = simd_length(n)
                        normals.append(length > 1e-20 ? n / length : SIMD3<Float>(0, 1, 0))
                    }
                }

                // Triangles, with any that point outside the mesh left out.
                out.indices.reserveCapacity(source.indices.count)
                var t = 0
                while t + 2 < source.indices.count {
                    let a = source.indices[t], b = source.indices[t + 1], c = source.indices[t + 2]
                    if Int(a) < vertexCount, Int(b) < vertexCount, Int(c) < vertexCount {
                        out.indices.append(contentsOf: mirrored ? [a, c, b] : [a, b, c])
                    } else {
                        droppedTriangles += 1
                    }
                    t += 3
                }
                guard !out.indices.isEmpty else { continue }

                if hasNormals {
                    out.normals = normals
                } else {
                    out.normals = Self.smoothNormals(positions: out.positions, indices: out.indices)
                    madeNormals = true
                }
                if let uvs = source.uvs, uvs.count == vertexCount { out.uvs = uvs }
                for target in source.targets where target.offsets.count == vertexCount {
                    let offsets = isPlain ? target.offsets : zip(linear, target.offsets).map { $0 * $1 }
                    out.targets.append(AvatarScene.MorphTarget(name: target.name, offsets: offsets))
                }
                scene.primitives.append(out)
            }
        }
        if reducedJoints { scene.warnings.append("Some points name joints their skin does not have; those were left out.") }
        if droppedTriangles > 0 { scene.warnings.append("\(droppedTriangles) triangles point outside their mesh and were left out.") }
        if madeNormals { scene.warnings.append("The file gives no surface directions (normals) for some meshes, so smooth ones were worked out.") }
        return scene
    }

    /// The four strongest of a point's influences, from files that allow any number (Collada). `perPoint` joints and weights each.
    public static func strongestFour(joints: [Int], weights: [Float], perPoint: Int) -> (joints: [SIMD4<UInt16>], weights: [SIMD4<Float>]) {
        guard perPoint > 0, joints.count == weights.count else { return ([], []) }
        let count = joints.count / perPoint
        var outJoints: [SIMD4<UInt16>] = [], outWeights: [SIMD4<Float>] = []
        outJoints.reserveCapacity(count); outWeights.reserveCapacity(count)
        var pairs: [(joint: Int, weight: Float)] = []
        for point in 0..<count {
            pairs.removeAll(keepingCapacity: true)
            for k in 0..<perPoint where weights[point * perPoint + k] > 0 { pairs.append((joints[point * perPoint + k], weights[point * perPoint + k])) }
            if pairs.count > 4 { pairs.sort { $0.weight > $1.weight }; pairs.removeLast(pairs.count - 4) }
            var j = SIMD4<UInt16>(0, 0, 0, 0), w = SIMD4<Float>(0, 0, 0, 0)
            for (k, pair) in pairs.enumerated() { j[k] = UInt16(clamping: pair.joint); w[k] = pair.weight }
            outJoints.append(j); outWeights.append(w)
        }
        return (outJoints, outWeights)
    }

    static func isIdentity(_ m: simd_float4x4) -> Bool {
        let i = matrix_identity_float4x4
        return simd_reduce_max(simd_abs(m.columns.0 - i.columns.0)) < 1e-6 && simd_reduce_max(simd_abs(m.columns.1 - i.columns.1)) < 1e-6
            && simd_reduce_max(simd_abs(m.columns.2 - i.columns.2)) < 1e-6 && simd_reduce_max(simd_abs(m.columns.3 - i.columns.3)) < 1e-6
    }

    /// The turn in a matrix with any scale (or mirroring) taken out; nil if it has collapsed.
    static func rotation(of m: simd_float4x4) -> simd_quatf? {
        var x = SIMD3<Float>(m.columns.0.x, m.columns.0.y, m.columns.0.z)
        var y = SIMD3<Float>(m.columns.1.x, m.columns.1.y, m.columns.1.z)
        guard simd_length(x) > 1e-12, x.x.isFinite, x.y.isFinite, x.z.isFinite else { return nil }
        x = simd_normalize(x)
        y -= x * simd_dot(x, y)
        guard simd_length(y) > 1e-12, y.x.isFinite, y.y.isFinite, y.z.isFinite else { return nil }
        y = simd_normalize(y)
        return simd_normalize(simd_quatf(simd_float3x3(columns: (x, y, simd_cross(x, y)))))
    }

    /// Area-weighted normals from the triangles themselves.
    static func smoothNormals(positions: [SIMD3<Float>], indices: [UInt32]) -> [SIMD3<Float>] {
        var sums = [SIMD3<Float>](repeating: .zero, count: positions.count)
        var t = 0
        while t + 2 < indices.count {
            let a = Int(indices[t]), b = Int(indices[t + 1]), c = Int(indices[t + 2])
            let face = simd_cross(positions[b] - positions[a], positions[c] - positions[a])
            sums[a] += face; sums[b] += face; sums[c] += face
            t += 3
        }
        return sums.map { simd_length($0) > 1e-20 ? simd_normalize($0) : SIMD3<Float>(0, 1, 0) }
    }
}
