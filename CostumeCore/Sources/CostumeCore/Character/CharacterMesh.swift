//
//  CharacterMesh.swift
//  CostumeCore
//
//  A drawing as a mesh: a regular grid over the mask, keeping the cells
//  that touch it. The silhouette comes from the texture's alpha (texture ×
//  mask), not from the mesh's edge, so the grid only has to cover it.
//  Vertices are bound to the skeleton's bones by distance measured
//  *inside* the mask (round corners, not across gaps), so one leg's bone
//  does not pull on the other leg.
//

import CoreGraphics
import Foundation

public enum BodyGroup: Int, Sendable, CaseIterable {
    case leftLeg, rightLeg, torso, head, leftArm, rightArm

    public var label: String {
        switch self {
        case .leftLeg: "left leg"
        case .rightLeg: "right leg"
        case .torso: "torso"
        case .head: "head"
        case .leftArm: "left arm"
        case .rightArm: "right arm"
        }
    }
}

public struct CharacterMesh: Sendable {
    /// In texture pixels, origin top-left.
    public var vertices: [CGPoint]
    /// Vertex position over the texture's size.
    public var uvs: [SIMD2<Float>]
    public var indices: [UInt32]
    public var cellSize: CGFloat

    /// A summed-area table of a mask: `count(x0, y0, x1, y1)` is the number of inside pixels in the half-open box.
    struct Area {
        let width: Int, height: Int
        var sums: [Int32]
        init(_ mask: GrayBitmap) {
            width = mask.width; height = mask.height
            sums = [Int32](repeating: 0, count: (width + 1) * (height + 1))
            for y in 0..<height {
                var row: Int32 = 0
                for x in 0..<width {
                    if mask.pixels[y * width + x] >= 128 { row += 1 }
                    sums[(y + 1) * (width + 1) + x + 1] = sums[y * (width + 1) + x + 1] + row
                }
            }
        }
        func count(_ x0: Int, _ y0: Int, _ x1: Int, _ y1: Int) -> Int {
            let a = min(max(x0, 0), width), b = min(max(y0, 0), height), c = min(max(x1, 0), width), d = min(max(y1, 0), height)
            guard c > a, d > b else { return 0 }
            return Int(sums[d * (width + 1) + c] - sums[b * (width + 1) + c] - sums[d * (width + 1) + a] + sums[b * (width + 1) + a])
        }
    }

    public static func build(mask: GrayBitmap, divisions: Int = 48) -> CharacterMesh {
        guard let box = mask.insideBounds else { return CharacterMesh(vertices: [], uvs: [], indices: [], cellSize: 1) }
        let margin = 2
        let x0 = max(0, box.minX - margin), y0 = max(0, box.minY - margin)
        let x1 = min(mask.width, box.maxX + 1 + margin), y1 = min(mask.height, box.maxY + 1 + margin)
        let cell = max(4, Int((Double(max(x1 - x0, y1 - y0)) / Double(max(divisions, 1))).rounded(.up)))
        let nx = Int((Double(x1 - x0) / Double(cell)).rounded(.up)), ny = Int((Double(y1 - y0) / Double(cell)).rounded(.up))
        let area = Area(mask)
        var vertexIndex: [Int: UInt32] = [:]
        var vertices: [CGPoint] = []
        var indices: [UInt32] = []
        func vertex(_ i: Int, _ j: Int) -> UInt32 {
            let key = j * (nx + 1) + i
            if let existing = vertexIndex[key] { return existing }
            let index = UInt32(vertices.count)
            vertices.append(CGPoint(x: min(x0 + i * cell, mask.width), y: min(y0 + j * cell, mask.height)))
            vertexIndex[key] = index
            return index
        }
        for j in 0..<ny {
            for i in 0..<nx {
                let cx0 = x0 + i * cell, cy0 = y0 + j * cell
                guard area.count(cx0 - margin, cy0 - margin, cx0 + cell + margin, cy0 + cell + margin) > 0 else { continue }
                let a = vertex(i, j), b = vertex(i + 1, j), c = vertex(i + 1, j + 1), d = vertex(i, j + 1)
                // Alternate the diagonal so the mesh has no grain.
                if (i + j) % 2 == 0 { indices += [a, b, c, a, c, d] } else { indices += [a, b, d, b, c, d] }
            }
        }
        let w = Float(max(mask.width, 1)), h = Float(max(mask.height, 1))
        let uvs = vertices.map { SIMD2<Float>(Float($0.x) / w, Float($0.y) / h) }
        return CharacterMesh(vertices: vertices, uvs: uvs, indices: indices, cellSize: CGFloat(cell))
    }
}

public enum GeodesicWeights {
    /// A tiny binary heap of (distance, cell).
    private struct Heap {
        var items: [(Float, Int32)] = []
        var isEmpty: Bool { items.isEmpty }
        mutating func push(_ item: (Float, Int32)) {
            items.append(item)
            var i = items.count - 1
            while i > 0 {
                let parent = (i - 1) / 2
                if items[parent].0 <= items[i].0 { break }
                items.swapAt(parent, i)
                i = parent
            }
        }
        mutating func pop() -> (Float, Int32) {
            let top = items[0]
            let last = items.removeLast()
            if !items.isEmpty {
                items[0] = last
                var i = 0
                while true {
                    let l = 2 * i + 1, r = l + 1
                    var smallest = i
                    if l < items.count, items[l].0 < items[smallest].0 { smallest = l }
                    if r < items.count, items[r].0 < items[smallest].0 { smallest = r }
                    if smallest == i { break }
                    items.swapAt(i, smallest)
                    i = smallest
                }
            }
            return top
        }
    }

    /// Per-vertex bone weights (rows of `bones.count`, each summing to 1, at most `maxInfluences` non-zero).
    public static func weights(vertices: [CGPoint], triangles: [UInt32], mask: GrayBitmap, bones: [BoneSegment], reach: CGFloat,
                               maxInfluences: Int = 4) -> [[CGFloat]] {
        let boneCount = bones.count
        guard boneCount > 0, !vertices.isEmpty else { return [] }
        // A coarser grid to measure on: about 200 cells on the long side.
        let f = max(1, Int((Double(max(mask.width, mask.height)) / 200).rounded(.up)))
        let gw = (mask.width + f - 1) / f, gh = (mask.height + f - 1) / f
        let area = CharacterMesh.Area(mask)
        var inside = [Bool](repeating: false, count: gw * gh)
        for gy in 0..<gh {
            for gx in 0..<gw {
                let n = area.count(gx * f, gy * f, (gx + 1) * f, (gy + 1) * f)
                inside[gy * gw + gx] = n * 4 >= f * f || (f == 1 && n > 0)
            }
        }
        if !inside.contains(true) {
            for gy in 0..<gh { for gx in 0..<gw { inside[gy * gw + gx] = area.count(gx * f, gy * f, (gx + 1) * f, (gy + 1) * f) > 0 } }
        }
        func cell(_ p: CGPoint) -> (Int, Int) { (min(max(Int(p.x) / f, 0), gw - 1), min(max(Int(p.y) / f, 0), gh - 1)) }
        func centre(_ index: Int) -> CGPoint { CGPoint(x: (CGFloat(index % gw) + 0.5) * CGFloat(f), y: (CGFloat(index / gw) + 0.5) * CGFloat(f)) }

        // For every cell, the nearest inside cell (one sweep outwards from all of them).
        var nearest = [Int32](repeating: -1, count: gw * gh)
        var queue: [Int32] = []
        for i in 0..<(gw * gh) where inside[i] { nearest[i] = Int32(i); queue.append(Int32(i)) }
        var head = 0
        while head < queue.count {
            let current = Int(queue[head]); head += 1
            let cx = current % gw, cy = current / gw
            for (dx, dy) in [(1, 0), (-1, 0), (0, 1), (0, -1)] {
                let x = cx + dx, y = cy + dy
                guard x >= 0, y >= 0, x < gw, y < gh, nearest[y * gw + x] < 0 else { continue }
                nearest[y * gw + x] = nearest[current]
                queue.append(Int32(y * gw + x))
            }
        }

        // Distance within the mask from each bone.
        let limit = Float(reach)
        var distances = [[Float]](repeating: [], count: boneCount)
        let straight = Float(f), diagonal = Float(f) * 1.41421356
        for (b, bone) in bones.enumerated() {
            var d = [Float](repeating: .infinity, count: gw * gh)
            var heap = Heap()
            let steps = max(1, Int(bone.length / CGFloat(f) * 2))
            var seeded = false
            for s in 0...steps {
                let t = CGFloat(s) / CGFloat(steps)
                let (gx, gy) = cell(CGPoint(x: bone.a.x + (bone.b.x - bone.a.x) * t, y: bone.a.y + (bone.b.y - bone.a.y) * t))
                let start = Int(nearest[gy * gw + gx])
                guard start >= 0 else { continue }
                // Only seed from cells close to the bone itself (a bone drawn just outside the mask still counts).
                let c = centre(start)
                let gap = Float(bone.distance(to: c))
                if gap > Float(f) * 3.5 { continue }
                if gap < d[start] { d[start] = gap; heap.push((gap, Int32(start))); seeded = true }
            }
            if !seeded {
                // The bone is nowhere near the drawing: start from the inside cell nearest its middle.
                let (gx, gy) = cell(CGPoint(x: (bone.a.x + bone.b.x) / 2, y: (bone.a.y + bone.b.y) / 2))
                let start = Int(nearest[gy * gw + gx])
                if start >= 0 { d[start] = 0; heap.push((0, Int32(start))) }
            }
            while !heap.isEmpty {
                let (dist, index) = heap.pop()
                let current = Int(index)
                if dist > d[current] || dist > limit { continue }
                let cx = current % gw, cy = current / gw
                for dy in -1...1 {
                    for dx in -1...1 where dx != 0 || dy != 0 {
                        let x = cx + dx, y = cy + dy
                        guard x >= 0, y >= 0, x < gw, y < gh, inside[y * gw + x] else { continue }
                        // No cutting a corner between two outside cells.
                        if dx != 0, dy != 0, !inside[cy * gw + x], !inside[y * gw + cx] { continue }
                        let next = dist + (dx != 0 && dy != 0 ? diagonal : straight)
                        if next < d[y * gw + x] { d[y * gw + x] = next; heap.push((next, Int32(y * gw + x))) }
                    }
                }
            }
            distances[b] = d
        }

        let epsilon = max(1, 0.02 * reach / 2.5)
        func truncate(_ row: [CGFloat]) -> [CGFloat] {
            var out = row
            let sorted = row.sorted(by: >)
            // Subtract the first weight left out, so nothing jumps as a bone drops off the list.
            let floor = sorted.count > maxInfluences ? sorted[maxInfluences] : 0
            var total: CGFloat = 0
            for i in out.indices { out[i] = max(0, out[i] - floor); total += out[i] }
            if total <= 0 { return row }
            return out.map { $0 / total }
        }
        var rows: [[CGFloat]] = vertices.map { v in
            let (gx, gy) = cell(v)
            let q = Int(nearest[gy * gw + gx])
            var row = [CGFloat](repeating: 0, count: boneCount)
            var total: CGFloat = 0
            if q >= 0 {
                let c = centre(q)
                let extra = hypot(v.x - c.x, v.y - c.y)
                for b in 0..<boneCount where distances[b][q].isFinite {
                    let dist = CGFloat(distances[b][q]) + extra
                    row[b] = 1 / ((dist + epsilon) * (dist + epsilon))
                    total += row[b]
                }
            }
            if total <= 0 {
                // Out of every bone's reach (a hat, a long tail): the nearest bone in a straight line.
                let b = bones.indices.min { bones[$0].distance(to: v) < bones[$1].distance(to: v) } ?? 0
                row[b] = 1
                return row
            }
            return truncate(row.map { $0 / total })
        }

        // Two smoothing passes over the mesh, then tidy up again.
        var neighbours = [Set<Int>](repeating: [], count: vertices.count)
        var t = 0
        while t + 2 < triangles.count {
            let a = Int(triangles[t]), b = Int(triangles[t + 1]), c = Int(triangles[t + 2])
            neighbours[a].insert(b); neighbours[a].insert(c)
            neighbours[b].insert(a); neighbours[b].insert(c)
            neighbours[c].insert(a); neighbours[c].insert(b)
            t += 3
        }
        for _ in 0..<2 {
            var next = rows
            for v in rows.indices where !neighbours[v].isEmpty {
                var mean = [CGFloat](repeating: 0, count: boneCount)
                for n in neighbours[v] { for b in 0..<boneCount { mean[b] += rows[n][b] } }
                let k = CGFloat(neighbours[v].count)
                for b in 0..<boneCount { next[v][b] = 0.5 * rows[v][b] + 0.5 * mean[b] / k }
            }
            rows = next
        }
        return rows.map(truncate)
    }
}
