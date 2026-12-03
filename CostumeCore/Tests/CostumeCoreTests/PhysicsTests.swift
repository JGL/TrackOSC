//
//  PhysicsTests.swift
//  CostumeCoreTests
//
//  Dangling chains, springy follow-through, body colliders and loose
//  props: all deterministic, so they can be tested to the number.
//

import CoreGraphics
import Foundation
import Testing
@testable import CostumeCore

/// A head with hair that dangles, a bobble on a spring, a band that is simply attached, and a ball.
let physicsSVG = """
<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 400 800">
  <g id="guide:torso" style="display:none"><line x1="100" y1="100" x2="100" y2="220"/></g>
  <g id="bone:torso"><rect x="70" y="100" width="60" height="120" fill="#888"/></g>
  <g id="head"><circle cx="100" cy="60" r="40" fill="#fc9"/></g>
  <g id="head.dangle.stiff0">
    <rect x="136" y="60" width="8" height="120" fill="#630"/>
    <polyline id="pivot" points="140,60 140,120 140,180" fill="none"/>
  </g>
  <g id="head.spring">
    <circle cx="100" cy="8" r="10" fill="#c33"/>
    <line id="pivot" x1="100" y1="20" x2="100" y2="0"/>
  </g>
  <g id="head.attach"><rect x="80" y="50" width="40" height="8" fill="#36c"/></g>
  <g id="prop:ball.bounce80"><circle cx="300" cy="100" r="20" fill="#3c6"/></g>
  <g id="prop:leaf.rain.count5.gravity20.behind"><rect x="10" y="10" width="12" height="6" fill="#693"/></g>
</svg>
"""

private let floppy: PhysicsSettings = { var s = PhysicsSettings(); s.stiffness = 0; return s }()

@Suite("Physics grammar and colliders")
struct PhysicsGrammarTests {
    @Test func attachmentFlagsTuningAndProps() {
        let hair = LayerName.parse("head.dangle.stiff30.nodes8")
        #expect(hair?.role == .head && hair?.flags == [.dangle])
        #expect(hair?.tuning.stiffness == 0.3 && hair?.tuning.nodes == 8)
        #expect(hair?.isAttachment == true)
        #expect(LayerName.parse("bone:torso.spring.damp150")?.tuning.damping == 1.5)
        #expect(LayerName.parse("head.attach.front")?.flags == [.attach, .front])
        let ball = LayerName.parse("prop:ball.bounce80")
        #expect(ball?.role == .prop("ball") && ball?.tuning.bounce == 0.8 && ball?.isAttachment == false)
        let leaf = LayerName.parse("prop:leaf.rain.count20.gravity20.behind.nocollide")
        #expect(leaf?.flags == [.rain, .behind, .nocollide] && leaf?.tuning.count == 20 && leaf?.tuning.gravity == 0.2)
        // Plain layers are untouched, and unknown words are ignored as before.
        #expect(LayerName.parse("head")?.tuning == LayerTuning())
        #expect(LayerName.parse("head.wobble7")?.flags == [])
        #expect(LayerName.parse("bone:wing") == nil)
    }

    @Test func theCostumeSortsAttachmentsAndProps() throws {
        let c = try costume(physicsSVG)
        #expect(c.warnings.isEmpty, "\(c.warnings)")
        #expect(c.mainLayer(.head)?.label == "head")
        #expect(c.layers(with: .head).count == 4)
        let hair = try #require(c.layers.first { $0.name.flags.contains(.dangle) })
        let skin = try #require(hair.dangle)
        #expect(skin.nodes.first == CGPoint(x: 140, y: 60) && skin.nodes.last == CGPoint(x: 140, y: 180))
        #expect(skin.nodes.count >= 3 && skin.nodes.count <= 12)
        #expect(abs(skin.lengths.reduce(0, +) - 120) < 1e-6)
        #expect(hair.shapes.count == 1)            // the pivot is not drawn
        #expect(c.hasProps)
        // Something that dangles with nothing to ride on says so.
        let lonely = try costume(physicsSVG.replacingOccurrences(of: "<g id=\"head\"><circle cx=\"100\" cy=\"60\" r=\"40\" fill=\"#fc9\"/></g>", with: ""))
        #expect(lonely.warnings.contains { $0.contains("ride on") })
    }

    @Test func aBodyBecomesCollidersWithVelocities() {
        var body = BodyColliders()
        var input = RigTests.standing()
        let first = body.build(input: input, deltaTime: 1.0 / 60)
        #expect(first.count == 12)                 // torso, head, 4 arm capsules, 2 hands, 4 leg capsules
        #expect(first.allSatisfy { $0.velocityA == .zero })
        #expect(abs((body.torsoLength ?? 0) - 240) < 1e-6)
        #expect(body.pixelsPerMetre == 480)
        // Move the left wrist 10 px in a 60th of a second: 600 px/s on the forearm's far end and the hand.
        input.body[BodyJoint.leftWrist].x += 10
        let second = body.build(input: input, deltaTime: 1.0 / 60)
        let forearm = second.first { $0.part == .forearm(.left) }!
        #expect(abs(forearm.velocityB.x - 600) < 1e-6 && forearm.velocityA == .zero)
        // A circle overlapping the forearm is pushed out along the normal, carrying the surface's speed.
        let middle = CGPoint(x: (forearm.a.x + forearm.b.x) / 2, y: (forearm.a.y + forearm.b.y) / 2)
        let contact = forearm.contact(point: CGPoint(x: middle.x + forearm.radius, y: middle.y), radius: 5)
        #expect(contact != nil && contact!.penetration > 0 && contact!.surfaceVelocity.x > 200)
        #expect(forearm.contact(point: CGPoint(x: middle.x + forearm.radius + 50, y: middle.y), radius: 5) == nil)
        #expect(Collider.parts(for: .head) == [.head])
        #expect(Collider.parts(for: .bone(.forearm, .right)) == [.forearm(.right)])
    }
}

@Suite("Dangling chains")
struct DangleChainTests {
    /// A chain drawn sideways from a pin: five links of 20.
    static let drawn: [CGPoint] = (0...5).map { CGPoint(x: 100 + CGFloat($0) * 20, y: 100) }
    static let lengths = [CGFloat](repeating: 20, count: 5)

    func run(_ chain: inout DangleChain, seconds: CGFloat, dt: CGFloat = 1.0 / 60, settings: PhysicsSettings = floppy,
             targets: (CGFloat) -> [CGPoint] = { _ in DangleChainTests.drawn }, colliders: [Collider] = []) -> [CGPoint] {
        var out: [CGPoint] = []
        let frames = Int((seconds / dt).rounded())
        for f in 0...frames {
            out = chain.step(targets: targets(CGFloat(f) * dt), lengths: Self.lengths, nodeRadius: 3, deltaTime: dt,
                             settings: settings, pixelsPerMetre: 400, colliders: colliders)
        }
        return out
    }

    @Test func aFloppyChainHangsStraightDownAndKeepsItsLength() {
        var chain = DangleChain()
        let nodes = run(&chain, seconds: 6)
        #expect(nodes[0] == CGPoint(x: 100, y: 100))           // the pin is where the costume puts it
        for i in 1...5 {
            #expect(abs(nodes[i].x - 100) < 1.0, "node \(i) at \(nodes[i])")     // within 1 % of the chain's 100
            let d = hypot(nodes[i].x - nodes[i - 1].x, nodes[i].y - nodes[i - 1].y)
            #expect(abs(d - 20) < 0.2, "link \(i) is \(d)")
        }
        #expect(nodes[5].y > 199)
    }

    @Test func aStiffChainKeepsItsDrawnShape() {
        var settings = PhysicsSettings()
        settings.stiffness = 1
        var chain = DangleChain()
        let nodes = run(&chain, seconds: 6, settings: settings)
        // Near the root it holds the drawn line; the tip sags, but far less than hanging straight down.
        #expect(abs(nodes[1].y - 100) < 6, "\(nodes[1])")
        #expect(nodes[5].x > 160 && nodes[5].y < 160, "\(nodes[5])")
    }

    @Test func theTipTrailsAMovingPin() {
        var chain = DangleChain()
        _ = run(&chain, seconds: 3)                              // hanging down
        // A third of a second into a steady pull (a quarter of the chain's swing), the tip is well behind the pin.
        var moving = chain
        let nodes = run(&moving, seconds: 0.3) { t in Self.drawn.map { CGPoint(x: $0.x + 300 * t, y: $0.y) } }
        #expect(abs(nodes[0].x - 190) < 1e-6)
        #expect(nodes[5].x < nodes[0].x - 15, "tip \(nodes[5]) should lag the pin \(nodes[0])")
    }

    @Test func itIsDeterministicAndIndependentOfFrameRate() {
        var a = DangleChain(), b = DangleChain()
        let settings = PhysicsSettings()
        #expect(run(&a, seconds: 2, settings: settings) == run(&b, seconds: 2, settings: settings))
        // 120 frames at 1/60 and 60 frames at 1/30 take the same fixed steps.
        var fast = DangleChain(), slow = DangleChain()
        var x: [CGPoint] = [], y: [CGPoint] = []
        for _ in 0..<120 { x = fast.step(targets: Self.drawn, lengths: Self.lengths, nodeRadius: 3, deltaTime: 1.0 / 60, settings: settings, pixelsPerMetre: 400) }
        for _ in 0..<60 { y = slow.step(targets: Self.drawn, lengths: Self.lengths, nodeRadius: 3, deltaTime: 1.0 / 30, settings: settings, pixelsPerMetre: 400) }
        for (p, q) in zip(x, y) { #expect(abs(p.x - q.x) < 1e-6 && abs(p.y - q.y) < 1e-6) }
        // Odd frame times, a stall and a zero do no harm.
        var odd = DangleChain()
        for dt in [0.0, 0.016, 0.1, 1.0, 0.004, 0.033] as [CGFloat] {
            let nodes = odd.step(targets: Self.drawn, lengths: Self.lengths, nodeRadius: 3, deltaTime: dt, settings: settings, pixelsPerMetre: 400)
            #expect(nodes.allSatisfy { $0.x.isFinite && $0.y.isFinite })
        }
    }

    @Test func itDrapesOverAColliderAndReseatsAfterAJump() {
        // A ball under the hanging chain: no point ends up inside it.
        let ball = Collider(a: CGPoint(x: 100, y: 160), b: CGPoint(x: 100, y: 160), radius: 30, part: .torso)
        var chain = DangleChain()
        let nodes = run(&chain, seconds: 6, colliders: [ball])
        for i in 1...5 {
            let d = hypot(nodes[i].x - 100, nodes[i].y - 160)
            #expect(d > 30 + 3 - 0.75, "node \(i) is \(d) from the ball's centre")
        }
        // Turning collisions off lets it hang through.
        var off = floppy
        off.collideWithBodies = false
        var through = DangleChain()
        #expect(abs(run(&through, seconds: 6, settings: off, colliders: [ball])[5].x - 100) < 1)
        // A pin that jumps (a resize, a mirror flip) puts the chain back on its drawn shape.
        let far = Self.drawn.map { CGPoint(x: $0.x + 500, y: $0.y) }
        let reseated = chain.step(targets: far, lengths: Self.lengths, nodeRadius: 3, deltaTime: 1.0 / 60, settings: floppy, pixelsPerMetre: 400, jumpLimit: 100)
        // (One frame of falling has already happened by the time it is returned.)
        #expect(zip(reseated, far).allSatisfy { hypot($0.x - $1.x, $0.y - $1.y) < 2 })
    }
}

@Suite("Springy follow-through")
struct SpringTests {
    @Test func aStepOvershootsAndSettles() {
        var spring = SpringFollower()
        let settings = PhysicsSettings()                         // stiffness 0.3 → about 3 Hz, damping ratio 0.37
        #expect(spring.step(target: .zero, deltaTime: 1.0 / 60, settings: settings) == .zero)
        var peak: CGFloat = 0
        var x = CGPoint.zero
        for _ in 0..<120 {
            x = spring.step(target: CGPoint(x: 100, y: 0), deltaTime: 1.0 / 60, settings: settings)
            peak = max(peak, x.x)
        }
        #expect(peak > 105 && peak < 160, "peak \(peak)")
        #expect(abs(x.x - 100) < 2 && abs(x.y) < 1e-9, "after two seconds at \(x)")
        // More damping, less overshoot.
        var damped = SpringFollower()
        var heavy = settings
        heavy.damping = 1
        _ = damped.step(target: .zero, deltaTime: 1.0 / 60, settings: heavy)
        var heavyPeak: CGFloat = 0
        for _ in 0..<120 { heavyPeak = max(heavyPeak, damped.step(target: CGPoint(x: 100, y: 0), deltaTime: 1.0 / 60, settings: heavy).x) }
        #expect(heavyPeak < 102)
    }

    @Test func oddFrameTimesAndJumpsAreSafe() {
        var spring = SpringFollower()
        let settings = PhysicsSettings()
        _ = spring.step(target: .zero, deltaTime: 0, settings: settings)
        for dt in [0.0, 0.1, 1.0, 0.016] as [CGFloat] {
            let x = spring.step(target: CGPoint(x: 50, y: 50), deltaTime: dt, settings: settings)
            #expect(x.x.isFinite && x.y.isFinite)
        }
        // A jump beyond the limit re-seats it on the target, at rest.
        let moved = spring.step(target: CGPoint(x: 5000, y: 0), deltaTime: 1.0 / 60, settings: settings, jumpLimit: 100)
        #expect(moved == CGPoint(x: 5000, y: 0))
    }
}

@Suite("Loose props")
struct PropTests {
    static let bounds = CGRect(x: 0, y: 0, width: 400, height: 800)

    func world() throws -> PropWorld {
        var w = PropWorld()
        w.load(try costume(physicsSVG), base: .identity, bounds: Self.bounds)
        return w
    }

    @Test func aDroppedBallBouncesToTheRightHeight() throws {
        var w = try world()
        #expect(w.bodies.count == 6)                              // one ball, five leaves
        let ball = w.bodies.firstIndex { !$0.flags.contains(.rain) }!
        #expect(w.bodies[ball].position == CGPoint(x: 300, y: 100) && w.bodies[ball].radius == 20)
        var settings = PhysicsSettings()                          // bounce 0.6 × the ball's 80 % = 0.48
        settings.collideWithBodies = false
        let drop = Self.bounds.maxY - 20 - 100                    // the centre falls 680 to rest on the floor
        var lowest: CGFloat = 0, apex: CGFloat = .greatestFiniteMagnitude, bounced = false
        for _ in 0..<600 {
            w.step(deltaTime: 1.0 / 60, colliders: [], bounds: Self.bounds, settings: settings, pixelsPerMetre: 400)
            let y = w.bodies[ball].position.y
            if !bounced { lowest = max(lowest, y); if w.bodies[ball].velocity.y < 0 { bounced = true } }
            else if apex == .greatestFiniteMagnitude || y < apex { apex = y }
            else if w.bodies[ball].velocity.y > 0 { break }
        }
        #expect(abs(lowest - 780) < 1)
        let rebound = 780 - apex
        // e² × the drop, a little less for the air: 0.48² × 680 ≈ 157.
        #expect(rebound > 0.48 * 0.48 * drop * 0.75 && rebound < 0.48 * 0.48 * drop * 1.05, "rebound \(rebound)")
    }

    @Test func aBallRestsOnALimbAndIsLaunchedByOne() throws {
        var w = try world()
        let ball = w.bodies.firstIndex { !$0.flags.contains(.rain) }!
        let settings = PhysicsSettings()
        // A still, level arm under the ball.
        let arm = Collider(a: CGPoint(x: 200, y: 300), b: CGPoint(x: 400, y: 300), radius: 15, part: .forearm(.left))
        for _ in 0..<300 { w.step(deltaTime: 1.0 / 60, colliders: [arm], bounds: Self.bounds, settings: settings, pixelsPerMetre: 400) }
        #expect(abs(w.bodies[ball].position.y - (300 - 15 - 20)) < 1.5, "\(w.bodies[ball].position)")
        #expect(hypot(w.bodies[ball].velocity.x, w.bodies[ball].velocity.y) < 30)
        // The arm jerks upwards at 800 px/s: the ball leaves at least that fast.
        var rising = arm
        rising.velocityA = CGPoint(x: 0, y: -800); rising.velocityB = CGPoint(x: 0, y: -800)
        w.step(deltaTime: 1.0 / 60, colliders: [rising], bounds: Self.bounds, settings: settings, pixelsPerMetre: 400)
        #expect(w.bodies[ball].velocity.y <= -800, "\(w.bodies[ball].velocity)")
    }

    @Test func nothingLeavesTheStageAndRainComesRound() throws {
        var w = try world()
        let settings = PhysicsSettings()
        // An arm sweeping about for twenty seconds.
        for f in 0..<1200 {
            let t = CGFloat(f) / 60
            let a = CGPoint(x: 200 + sin(t * 3) * 150, y: 500 + cos(t * 2) * 200)
            let v = CGPoint(x: cos(t * 3) * 450, y: -sin(t * 2) * 400)
            let arm = Collider(a: a, b: CGPoint(x: a.x + 80, y: a.y), radius: 20, part: .forearm(.left), velocityA: v, velocityB: v)
            w.step(deltaTime: 1.0 / 60, colliders: [arm], bounds: Self.bounds, settings: settings, pixelsPerMetre: 400)
            for b in w.bodies {
                #expect(b.position.x.isFinite && b.position.y.isFinite)
                if !b.flags.contains(.rain) {
                    #expect(Self.bounds.insetBy(dx: b.radius - 0.01, dy: b.radius - 0.01).contains(b.position), "\(b.position) at frame \(f)")
                }
            }
        }
        // The leaves fall slowly, never pile up, and start again from the top.
        let leaves = w.bodies.filter { $0.flags.contains(.rain) }
        #expect(leaves.count == 5)
        #expect(leaves.allSatisfy { $0.position.y < Self.bounds.maxY + 2 * $0.radius && $0.position.y > Self.bounds.minY - Self.bounds.height })
        // Draw items: leaves behind, the ball in front.
        let items = w.items()
        #expect(items.behind.count == 5 && items.front.count == 1)
    }

    @Test func droppingAgainAndResizingKeepTheirPlace() throws {
        var w = try world()
        let ball = w.bodies.firstIndex { !$0.flags.contains(.rain) }!
        for _ in 0..<60 { w.step(deltaTime: 1.0 / 60, colliders: [], bounds: Self.bounds, settings: PhysicsSettings(), pixelsPerMetre: 400) }
        #expect(w.bodies[ball].position.y > 150)
        // A stage twice the size: the same place in the picture.
        let before = w.bodies[ball].position
        w.rebase(CGAffineTransform(scaleX: 2, y: 2))
        #expect(w.bodies[ball].position == CGPoint(x: before.x * 2, y: before.y * 2) && w.bodies[ball].radius == 40)
        w.drop(bounds: Self.bounds.applying(CGAffineTransform(scaleX: 2, y: 2)))
        #expect(w.bodies[ball].position == CGPoint(x: 600, y: 200) && w.bodies[ball].velocity == .zero)
        // Deterministic: two worlds stepped alike stay alike.
        var a = try world(), b = try world()
        for _ in 0..<200 {
            a.step(deltaTime: 1.0 / 60, colliders: [], bounds: Self.bounds, settings: PhysicsSettings(), pixelsPerMetre: 400)
            b.step(deltaTime: 1.0 / 60, colliders: [], bounds: Self.bounds, settings: PhysicsSettings(), pixelsPerMetre: 400)
        }
        #expect(zip(a.bodies, b.bodies).allSatisfy { $0.position == $1.position && $0.angle == $1.angle })
    }
}

@Suite("Physics in the rig")
struct RigPhysicsTests {
    func placements(_ rig: inout Rig, _ c: Costume, _ input: RigInput, dt: CGFloat = 1.0 / 60) -> [Int: LayerPlacement] {
        Dictionary(uniqueKeysWithValues: rig.solve(costume: c, input: input, deltaTime: dt, pixelsPerMetre: 480).map { ($0.layerID, $0) })
    }

    @Test func attachmentsRideOnTheMainLayer() throws {
        let c = try costume(physicsSVG)
        var rig = Rig()
        rig.fadeSeconds = 0
        let input = RigTests.standing()
        let placed = placements(&rig, c, input)
        let head = try #require(c.mainLayer(.head)), band = try #require(c.layers.first { $0.name.flags.contains(.attach) })
        let hair = try #require(c.layers.first { $0.name.flags.contains(.dangle) }), bobble = try #require(c.layers.first { $0.name.flags.contains(.spring) })
        let headT = try #require(placed[head.id]).transform
        // Attached: exactly the head's transform, so it stays where it was drawn on the head.
        #expect(placed[band.id]?.transform == headT && placed[band.id]?.opacity == 1)
        // On the first frame the springy bobble and the hair are where they were drawn too.
        let tip = CGPoint(x: 100, y: 0)
        let bobbleTip = tip.applying(try #require(placed[bobble.id]).transform)
        #expect(hypot(bobbleTip.x - tip.applying(headT).x, bobbleTip.y - tip.applying(headT).y) < 1e-6)
        #expect(placed[hair.id]?.deformed?.count == 1)
        #expect(rig.chainNodes.count == 1)
        let pin = CGPoint(x: 140, y: 60).applying(headT)
        #expect(hypot(rig.chainNodes[0][0].x - pin.x, rig.chainNodes[0][0].y - pin.y) < 1e-6)
        // Props are not the rig's business.
        #expect(placed.count == c.layers.count - 2)
    }

    @Test func hairFallsAndTheBobbleLagsWhenTheHeadMoves() throws {
        let c = try costume(physicsSVG)
        var rig = Rig()
        rig.fadeSeconds = 0
        var input = RigTests.standing()
        for _ in 0..<240 { _ = placements(&rig, c, input) }
        // Left alone, the floppy hair hangs straight down the stage from its pin.
        let nodes = rig.chainNodes[0]
        #expect(abs(nodes.last!.x - nodes[0].x) < 2 && nodes.last!.y > nodes[0].y + 50, "\(nodes)")
        // Jerk the whole figure 40 px to the right in one frame (under the re-seat limit): the bobble is left behind.
        input.body = input.body.map { CGPoint(x: $0.x + 40, y: $0.y) }
        let placed = placements(&rig, c, input)
        let head = try #require(c.mainLayer(.head)), bobble = try #require(c.layers.first { $0.name.flags.contains(.spring) })
        let headT = try #require(placed[head.id]).transform
        let rigidTip = CGPoint(x: 100, y: 0).applying(headT)
        let liveTip = CGPoint(x: 100, y: 0).applying(try #require(placed[bobble.id]).transform)
        #expect(liveTip.x < rigidTip.x - 5, "tip \(liveTip) should lag \(rigidTip)")
        // Its root stays on the head.
        let root = CGPoint(x: 100, y: 20)
        #expect(hypot(root.applying(placed[bobble.id]!.transform).x - root.applying(headT).x, root.applying(placed[bobble.id]!.transform).y - root.applying(headT).y) < 1e-6)
        // And it settles back.
        var settled = placed
        for _ in 0..<240 { settled = placements(&rig, c, input) }
        let finalTip = CGPoint(x: 100, y: 0).applying(settled[bobble.id]!.transform)
        #expect(hypot(finalTip.x - rigidTip.x, finalTip.y - rigidTip.y) < 1.5)
    }

    @Test func physicsOffMakesEverythingRigidAndHidingTheHeadHidesItsAttachments() throws {
        let c = try costume(physicsSVG)
        var rig = Rig()
        rig.physics.isEnabled = false
        rig.fadeSeconds = 0.5
        var input = RigTests.standing()
        var placed = placements(&rig, c, input, dt: 1)
        let head = try #require(c.mainLayer(.head))
        let riders = c.layers.filter { $0.name.isAttachment }
        #expect(riders.count == 3)
        for rider in riders {
            #expect(placed[rider.id]?.transform == placed[head.id]?.transform)
            #expect(placed[rider.id]?.deformed == nil)
        }
        // Lose the head (ears, eyes and nose): the attachments fade with it.
        for i in 0...4 { input.bodyVisible[i] = false }
        placed = placements(&rig, c, input, dt: 0.25)
        #expect(abs((placed[head.id]?.opacity ?? 1) - 0.5) < 0.01)
        for rider in riders { #expect(placed[rider.id]?.opacity == placed[head.id]?.opacity) }
    }

    @Test func thePuppetRigCarriesCollidersAndChainNodes() throws {
        let c = try costume(physicsSVG)
        var rig = PuppetRig()
        let frame = rig.solve(.layered(c), input: RigTests.standing(), deltaTime: 1.0 / 60)
        #expect(frame.colliders.count == 12)
        #expect(frame.pixelsPerMetre == 480)
        #expect(frame.chainNodes.count == 1)
        #expect(frame.items.count == 5)            // torso, head, hair, bobble, band; the props belong to the stage
    }
}
