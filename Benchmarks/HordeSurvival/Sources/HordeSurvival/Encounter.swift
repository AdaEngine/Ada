import Foundation

typealias Point2 = SIMD2<Float>

func lengthSquared(_ v: Point2) -> Float { v.x * v.x + v.y * v.y }

private func ray(_ angle: Float) -> Point2 { Point2(cos(angle), sin(angle)) }

struct Stream {
    var seed: UInt64

    mutating func unit() -> Float {
        seed = seed &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
        return Float(seed >> 40) / 16_777_216
    }
}

struct Mite {
    var point: Point2
    var speed: Float
    var swirl: Float
    var health: Int
    var flash = 0

    static func herald(_ slot: Int) -> Bool { slot % 128 == 0 }

    func orbitRadius(slot: Int) -> Float {
        // Keep a quarter of the fast slots as direct pursuers.
        if speed > 0.6 { return slot % 4 == 1 ? 0 : 60 }
        return 60 + (0.61 - speed) * 980
    }
}

struct Shot {
    var point: Point2
    var velocity: Point2
    var hostile: Bool
    var life: Int
    var pierce = 4
    var lastHit = -1
}

struct Medkit {
    static let lifetime = 15 * 60
    static let radius: Float = 32
    static let chance: Float = 0.005
    let point: Point2
    let expires: Int
}

final class Encounter {
    static let maxHealth = 8
    static let pickupLimit = 128
    static let half = Point2(2400, 1350)
    // 1,563 heralds at peak density, 16 shots per 240 ticks with 130 ticks of life, plus keeper fire.
    static let shotLimit = 16_384
    var mites: [Mite] = []
    var shots: [Shot] = []
    var player = Point2.zero
    var tick = 0
    var health = Encounter.maxHealth
    var medkits: [Medkit] = []
    var dropStream: Stream
    var drops = 0
    var healed = 0
    var recovery = 0
    var kills = 0
    var hits = 0
    var droppedShots = 0
    var paused = false
    var immortal = false
    var rng: Stream
    var effects = Effects()
    var grid: Grid

    init(count: Int, seed: UInt64) {
        rng = Stream(seed: seed)
        dropStream = Stream(seed: seed ^ 0xD09)
        medkits.reserveCapacity(Self.pickupLimit)
        grid = Grid(count: count)
        mites.reserveCapacity(count)
        shots.reserveCapacity(Self.shotLimit)
        for slot in 0..<count {
            var point: Point2
            repeat {
                point = (Point2(rng.unit(), rng.unit()) * 2 - Point2(repeating: 1)) * Self.half
            } while lengthSquared(point) < 180 * 180
            mites.append(Mite(
                point: point,
                speed: 0.26 + rng.unit() * 0.46,
                swirl: rng.unit() * 0.9 - 0.45,
                health: Mite.herald(slot) ? 5 : 1
            ))
        }
    }

    func step(direction: Point2) {
        guard !paused && health > 0 else {
            return
        }
        effects.advance()
        recovery = max(0, recovery - 1)
        player += direction * (2.5 / max(1, lengthSquared(direction).squareRoot()))
        player = bounded(player, margin: 18)
        grid.clear()
        var nearest = Float.infinity
        var target = Point2(1, 0)
        for slot in mites.indices {
            let delta = player - mites[slot].point
            let distance = max(0.01, lengthSquared(delta).squareRoot())
            let unit = delta / distance
            let tangent = Point2(-unit.y, unit.x)
            let speed = mites[slot].speed
            let swirl = mites[slot].swirl
            let orbit = mites[slot].orbitRadius(slot: slot)
            let approach = max(-1, min(1, (distance - orbit) * 0.05))
            let motion = unit * approach + tangent * swirl
            mites[slot].point = bounded(mites[slot].point + motion * speed, margin: 0)
            mites[slot].flash = max(0, mites[slot].flash - 1)
            grid.add(slot, at: mites[slot].point)
            if distance < nearest {
                nearest = distance
                target = -unit
            }
            if distance < 10 { hurt() }
            if Mite.herald(slot), ringPhase(slot) == 0 {
                for spoke in 0..<20 where spoke % 5 != 0 {
                    let angle = Float(spoke) * .pi / 10 + Float(slot % 37)
                    emit(Shot(point: mites[slot].point, velocity: ray(angle) * 1.65, hostile: true, life: 130))
                }
            }
        }
        if tick % 5 == 0 {
            for i in -1...1 {
                let aim = target + Point2(-target.y, target.x) * (Float(i) * 0.13)
                emit(Shot(point: player, velocity: aim * 6, hostile: false, life: 108))
            }
        }
        if tick % 4 == 0 {
            for i in 0..<6 {
                let angle = Float(tick) * 0.032 + Float(i) * .pi / 3
                emit(Shot(point: player, velocity: ray(angle) * 4, hostile: false, life: 96, pierce: 2))
            }
        }
        advanceShots()
        collectMedkits()
        tick += 1
    }

    private func dropMedkit(at point: Point2) {
        guard dropStream.unit() < Medkit.chance else { return }
        if medkits.count == Self.pickupLimit {
            medkits.removeFirst()
        }
        medkits.append(Medkit(point: point, expires: tick + Medkit.lifetime))
        drops += 1
    }

    private func collectMedkits() {
        guard !medkits.isEmpty, health > 0 else { return }
        medkits.removeAll { kit in
            if kit.expires <= tick { return true }
            guard health < Self.maxHealth, lengthSquared(kit.point - player) <= Medkit.radius * Medkit.radius else { return false }
            health += 1
            healed += 1
            return true
        }
    }

    func bounded(_ point: Point2, margin: Float) -> Point2 {
        let half = Self.half - Point2(repeating: margin)
        return Point2(max(-half.x, min(point.x, half.x)), max(-half.y, min(point.y, half.y)))
    }

    func ringPhase(_ slot: Int) -> Int { (tick + (slot / 128) * 53) % 240 }

    private func emit(_ shot: Shot) {
        guard shots.count < Self.shotLimit else {
            droppedShots += 1
            return
        }
        shots.append(shot)
    }

    func hurt() {
        guard recovery == 0 else {
            return
        }
        health = max(immortal ? 1 : 0, health - 1)
        hits += 1
        recovery = 50
        effects.kick = 1
    }

    private func advanceShots() {
        var kept = 0
        for index in shots.indices {
            var shot = shots[index]
            shot.point += shot.velocity
            shot.life -= 1
            guard abs(shot.point.x) <= Self.half.x, abs(shot.point.y) <= Self.half.y else { continue }
            if shot.hostile {
                if lengthSquared(shot.point - player) < 64 {
                    hurt()
                    continue
                }
            } else {
                grid.near(shot.point) { slot in
                    guard shot.pierce > 0, shot.lastHit != slot, mites[slot].flash == 0 else {
                        return
                    }
                    let radius: Float = Mite.herald(slot) ? 10 : 6
                    guard lengthSquared(mites[slot].point - shot.point) <= radius * radius else {
                        return
                    }
                    shot.pierce -= 1
                    shot.lastHit = slot
                    mites[slot].health -= 1
                    mites[slot].flash = 3
                    if mites[slot].health == 0 {
                        kills += 1
                        dropMedkit(at: mites[slot].point)
                        effects.burst(at: mites[slot].point, direction: shot.velocity)
                        var point = (Point2(rng.unit(), rng.unit()) * 2 - Point2(repeating: 1)) * Self.half
                        if rng.unit() < 0.6 {
                            point.y = player.y > 0 ? -Self.half.y : Self.half.y
                        } else {
                            point.x = player.x > 0 ? -Self.half.x : Self.half.x
                        }
                        mites[slot].point = point
                        mites[slot].health = Mite.herald(slot) ? 5 : 1
                        mites[slot].flash = 0
                    }
                }
            }
            if shot.life > 0 && shot.pierce > 0 {
                shots[kept] = shot
                kept += 1
            }
        }
        shots.removeLast(shots.count - kept)
    }
}

struct Grid {
    private static let cellSize: Float = 16
    // Include the positive arena limit and a sentinel on both sides for near().
    private static let columns = Int(2 * Encounter.half.x / cellSize) + 3
    private static let rows = Int(2 * Encounter.half.y / cellSize) + 3
    private var heads = Array(repeating: -1, count: columns * rows)
    private var next: [Int]

    init(count: Int) {
        next = Array(repeating: -1, count: count)
    }

    func cell(_ point: Point2) -> Int {
        let p = (point + Encounter.half) / Self.cellSize
        return (Int(p.y) + 1) * Self.columns + Int(p.x) + 1
    }

    func near(_ point: Point2, visit: (Int) -> Void) {
        let center = cell(point)
        for row in -1...1 {
            for column in -1...1 {
                var slot = heads[center + row * Self.columns + column]
                while slot >= 0 {
                    visit(slot)
                    slot = next[slot]
                }
            }
        }
    }

    mutating func clear() {
        heads.withUnsafeMutableBufferPointer { $0.update(repeating: -1) }
    }

    mutating func add(_ slot: Int, at point: Point2) {
        let key = cell(point)
        next[slot] = heads[key]
        heads[key] = slot
    }
}

struct Droplet {
    var point: Point2
    var velocity: Point2
    var life: Int
    var stain: Bool
}

struct Effects {
    static let capacity = 4096
    private static let burstSize = 10
    private static let impulseInterval = 22
    var enabled = true
    var kick: Float = 0
    var dropped = 0
    var particles: [Droplet] = []
    private var rng = Stream(seed: 740)
    private var cooldown = 0

    mutating func burst(at point: Point2, direction: Point2) {
        // Stack kills on one tick, then allow the impulse to fully decay.
        if cooldown == 0 { cooldown = Self.impulseInterval }
        if cooldown == Self.impulseInterval { kick = min(1, kick + 0.14) }
        guard enabled else {
            return
        }
        let excess = particles.count + Self.burstSize - Self.capacity
        if excess > 0 {
            particles.removeFirst(excess)
            dropped += excess
        }
        for index in 0..<Self.burstSize {
            let velocity = ray(rng.unit() * 6.283) * (rng.unit() * 2.4) + direction * 0.2
            let stain = index == 0
            let drop = Droplet(point: point, velocity: stain ? .zero : velocity, life: stain ? 240 : 18, stain: stain)
            particles.append(drop)
        }
    }

    mutating func advance() {
        cooldown = max(0, cooldown - 1)
        kick = max(0, kick - 0.08)
        var kept = 0
        for index in particles.indices {
            var particle = particles[index]
            particle.life -= 1
            if particle.life <= 0 { continue }
            particle.point += particle.velocity
            particle.velocity *= 0.88
            particles[kept] = particle
            kept += 1
        }
        particles.removeLast(particles.count - kept)
    }
}
