//
//  PropWorld.swift
//  CostumeCore
//
//  Loose things a costume brings with it (`prop:ball`): circles that fall,
//  bounce off everyone's limbs and the stage edges, roll and spin. One
//  world per costume in use, shared by all its wearers. `.rain` props fall
//  from the top again and again (leaves, snow, confetti).
//

import CoreGraphics
import Foundation

public struct PropWorld: Sendable {
    public struct Body: Sendable {
        public var layerID: Int
        public var position: CGPoint
        public var velocity: CGPoint = .zero
        public var angle: CGFloat = 0
        public var spin: CGFloat = 0
        public var radius: CGFloat
        var home: CGPoint
        var artCentre: CGPoint
        var flags: LayerFlags
        var tuning: LayerTuning
    }

    public private(set) var bodies: [Body] = []
    private var base = CGAffineTransform.identity
    private var scale: CGFloat = 1
    private var clock = StepClock()
    private var random = SeededRandom(seed: 1)
    private var layers: [Int: [SVGShape]] = [:]

    public init() {}

    public var isEmpty: Bool { bodies.isEmpty }

    /// (Re)build from a costume's prop layers. `base` fits the costume's document to the stage.
    public mutating func load(_ costume: Costume, base: CGAffineTransform, bounds: CGRect) {
        bodies.removeAll()
        layers.removeAll()
        self.base = base
        scale = sqrt(abs(base.a * base.d - base.b * base.c))
        clock = StepClock()
        random = SeededRandom(seed: UInt64(costume.layers.count) &* 7919 &+ 17)
        for layer in costume.layers {
            guard case .prop = layer.name.role else { continue }
            layers[layer.id] = layer.shapes
            let box = layer.boundingBox
            let centre = CGPoint(x: box.midX, y: box.midY)
            let radius = max(2, (box.width + box.height) / 4 * scale)
            let home = centre.applying(base)
            let count = layer.name.flags.contains(.rain) ? max(1, layer.name.tuning.count ?? 12) : 1
            for k in 0..<count {
                var body = Body(layerID: layer.id, position: home, radius: radius, home: home, artCentre: centre, flags: layer.name.flags, tuning: layer.name.tuning)
                if layer.name.flags.contains(.rain) {
                    // Spread across the top, staggered above it, each turning its own way.
                    body.position = CGPoint(x: bounds.minX + random.unit() * bounds.width,
                                            y: bounds.minY - radius - random.unit() * bounds.height * (count > 1 ? 1 : 0) - CGFloat(k) * 0)
                    body.angle = random.unit() * 2 * .pi
                    body.spin = (random.unit() - 0.5) * 4
                }
                bodies.append(body)
            }
        }
    }

    /// Put every prop back where it was drawn (rain: back above the top).
    public mutating func drop(bounds: CGRect) {
        for i in bodies.indices {
            bodies[i].velocity = .zero
            if bodies[i].flags.contains(.rain) {
                bodies[i].position = CGPoint(x: bounds.minX + random.unit() * bounds.width, y: bounds.minY - bodies[i].radius - random.unit() * bounds.height)
            } else {
                bodies[i].position = bodies[i].home
                bodies[i].angle = 0; bodies[i].spin = 0
            }
        }
    }

    /// The stage was resized: keep every prop at the same place in the picture.
    public mutating func rebase(_ newBase: CGAffineTransform) {
        guard newBase != base else { return }
        let move = base.inverted().concatenating(newBase)
        let newScale = sqrt(abs(newBase.a * newBase.d - newBase.b * newBase.c))
        let ratio = scale > 1e-9 ? newScale / scale : 1
        for i in bodies.indices {
            bodies[i].position = bodies[i].position.applying(move)
            bodies[i].home = bodies[i].home.applying(move)
            bodies[i].velocity = CGPoint(x: bodies[i].velocity.x * ratio, y: bodies[i].velocity.y * ratio)
            bodies[i].radius *= ratio
        }
        base = newBase
        scale = newScale
    }

    public mutating func step(deltaTime: CGFloat, colliders: [Collider], bounds: CGRect, settings: PhysicsSettings, pixelsPerMetre: CGFloat) {
        guard settings.isEnabled, !bodies.isEmpty else { return }
        let steps = clock.advance(deltaTime)
        let h = PhysicsSettings.subStep
        let speedLimit = 15 * pixelsPerMetre
        for _ in 0..<steps {
            for i in bodies.indices {
                var b = bodies[i]
                let rain = b.flags.contains(.rain)
                let gravity = PhysicsSettings.realGravity * pixelsPerMetre * settings.gravity * b.tuning.gravity
                let restitution = min(max(settings.bounce * b.tuning.bounce, 0), 0.98)
                // Air: a little drag always; rain drifts and is slowed more, so it floats down.
                let drag: CGFloat = rain ? 1.5 : 0.2
                b.velocity.y += gravity * h
                b.velocity.x *= exp(-drag * h)
                b.velocity.y *= exp(-drag * h)
                let speed = hypot(b.velocity.x, b.velocity.y)
                if speed > speedLimit { b.velocity.x *= speedLimit / speed; b.velocity.y *= speedLimit / speed }
                // Never move further in a step than could skip over a limb.
                var dx = b.velocity.x * h, dy = b.velocity.y * h
                let limit = 0.8 * (b.radius + 0.05 * pixelsPerMetre)
                let moved = hypot(dx, dy)
                if moved > limit { dx *= limit / moved; dy *= limit / moved }
                b.position.x += dx
                b.position.y += dy
                b.angle += b.spin * h

                if settings.collideWithBodies, !b.flags.contains(.nocollide) {
                    for collider in colliders {
                        guard let c = collider.contact(point: b.position, radius: b.radius) else { continue }
                        b.position.x += c.normal.x * c.penetration
                        b.position.y += c.normal.y * c.penetration
                        Self.bounce(&b, normal: c.normal, surfaceVelocity: c.surfaceVelocity, restitution: restitution)
                    }
                }
                if rain {
                    // Off the bottom or far off a side: start again above the top.
                    if b.position.y - b.radius > bounds.maxY || b.position.x < bounds.minX - 4 * b.radius || b.position.x > bounds.maxX + 4 * b.radius {
                        b.position = CGPoint(x: bounds.minX + random.unit() * bounds.width, y: bounds.minY - b.radius - random.unit() * bounds.height * 0.3)
                        b.velocity = CGPoint(x: (random.unit() - 0.5) * 0.4 * pixelsPerMetre, y: 0)
                    }
                } else if settings.stageEdges {
                    if b.position.x - b.radius < bounds.minX { b.position.x = bounds.minX + b.radius; Self.bounce(&b, normal: CGPoint(x: 1, y: 0), surfaceVelocity: .zero, restitution: restitution) }
                    if b.position.x + b.radius > bounds.maxX { b.position.x = bounds.maxX - b.radius; Self.bounce(&b, normal: CGPoint(x: -1, y: 0), surfaceVelocity: .zero, restitution: restitution) }
                    if b.position.y + b.radius > bounds.maxY { b.position.y = bounds.maxY - b.radius; Self.bounce(&b, normal: CGPoint(x: 0, y: -1), surfaceVelocity: .zero, restitution: restitution) }
                    if b.position.y - b.radius < bounds.minY { b.position.y = bounds.minY + b.radius; Self.bounce(&b, normal: CGPoint(x: 0, y: 1), surfaceVelocity: .zero, restitution: restitution) }
                } else if b.position.y - b.radius > bounds.maxY + bounds.height * 0.5 || b.position.x < bounds.minX - bounds.width || b.position.x > bounds.maxX + bounds.width {
                    // No edges: what falls out comes back where it was drawn.
                    b.position = b.home; b.velocity = .zero; b.spin = 0
                }
                if !b.position.x.isFinite || !b.position.y.isFinite { b.position = b.home; b.velocity = .zero; b.spin = 0 }
                bodies[i] = b
            }
            // Props against props: equal masses swap what they carry along the line between them.
            for i in bodies.indices {
                for j in bodies.indices where j > i {
                    guard !bodies[i].flags.contains(.rain), !bodies[j].flags.contains(.rain) else { continue }
                    let dx = bodies[j].position.x - bodies[i].position.x, dy = bodies[j].position.y - bodies[i].position.y
                    let d = hypot(dx, dy), reach = bodies[i].radius + bodies[j].radius
                    guard d < reach, d > 1e-6 else { continue }
                    let nx = dx / d, ny = dy / d, push = (reach - d) / 2
                    bodies[i].position.x -= nx * push; bodies[i].position.y -= ny * push
                    bodies[j].position.x += nx * push; bodies[j].position.y += ny * push
                    let closing = (bodies[j].velocity.x - bodies[i].velocity.x) * nx + (bodies[j].velocity.y - bodies[i].velocity.y) * ny
                    if closing < 0 {
                        let e = min(max(settings.bounce, 0), 0.98)
                        let impulse = -(1 + e) * closing / 2
                        bodies[i].velocity.x -= impulse * nx; bodies[i].velocity.y -= impulse * ny
                        bodies[j].velocity.x += impulse * nx; bodies[j].velocity.y += impulse * ny
                    }
                }
            }
        }
    }

    /// Reflect a body's velocity off a surface moving at `surfaceVelocity`, with friction turning slip into spin.
    private static func bounce(_ b: inout Body, normal n: CGPoint, surfaceVelocity vs: CGPoint, restitution: CGFloat) {
        let rx = b.velocity.x - vs.x, ry = b.velocity.y - vs.y
        let vn = rx * n.x + ry * n.y
        guard vn < 0 else { return }
        // Slow contacts do not bounce (things come to rest instead of buzzing).
        let e = vn > -0.3 * b.radius * 4 ? 0 : restitution
        b.velocity.x -= (1 + e) * vn * n.x
        b.velocity.y -= (1 + e) * vn * n.y
        let tx = rx - vn * n.x, ty = ry - vn * n.y
        let friction: CGFloat = 0.2
        b.velocity.x -= tx * friction
        b.velocity.y -= ty * friction
        // The slip along the surface sets it turning.
        let tangentSpeed = tx * -n.y + ty * n.x
        b.spin += (tangentSpeed / max(b.radius, 1) - b.spin) * 0.5
    }

    /// The props as draw items, those marked `.behind` separately.
    public func items() -> (behind: [DrawItem], front: [DrawItem]) {
        var behind: [DrawItem] = [], front: [DrawItem] = []
        for b in bodies {
            guard let shapes = layers[b.layerID] else { continue }
            let t = CGAffineTransform(translationX: -b.artCentre.x, y: -b.artCentre.y)
                .concatenating(CGAffineTransform(rotationAngle: b.angle))
                .concatenating(CGAffineTransform(scaleX: scale, y: scale))
                .concatenating(CGAffineTransform(translationX: b.position.x, y: b.position.y))
            let item = DrawItem.layer(shapes: shapes, transform: t, opacity: 1)
            if b.flags.contains(.behind) { behind.append(item) } else { front.append(item) }
        }
        return (behind, front)
    }
}
