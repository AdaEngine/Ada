import Foundation

struct FrameMeter {
    static let warmup = 300
    static let count = 3600
    static let totalTicks = warmup + count
    var samples: [Double] = []
    var minimumLive = Int.max
    var minimumBatched = Int.max
    var peakInView = 0
    var peakShots = 0
    var peakFriendly = 0
    var peakHostile = 0
    var peakEffects = 0

    private var viewport: Point2?
    private var valid = true
    private var expectedInView = 0

    mutating func observeViewport(_ size: Point2) {
        if size.x <= 0 || size.y <= 0 || (viewport != nil && viewport != size) { valid = false }
        viewport = size
    }

    mutating func observeBatch(_ count: Int, population: Int) {
        if count < expectedInView || count > population { valid = false }
        minimumBatched = min(minimumBatched, count)
    }

    mutating func record(tick: Int, interval: Double) {
        guard tick > Self.warmup, tick <= Self.totalTicks else {
            return
        }
        samples.append(interval)
    }

    mutating func observe(_ run: Encounter, live: Int, inView: Int, hostile: Int) {
        guard run.tick > Self.warmup else {
            return
        }
        minimumLive = min(minimumLive, live)
        expectedInView = inView
        peakInView = max(peakInView, inView)
        peakShots = max(peakShots, run.shots.count)
        peakFriendly = max(peakFriendly, run.shots.count - hostile)
        peakHostile = max(peakHostile, hostile)
        peakEffects = max(peakEffects, run.effects.particles.count)
    }

    struct Report: Encodable {
        let options: Options
        let width, height, samples: Int
        let elapsedSeconds, medianMS, p95MS, p99MS: Double
        let minimumLive, minimumBatched, peakInView, peakShots, peakFriendly, peakHostile, peakEffects: Int
        let droppedShots, droppedEffects, kills, hits: Int
        let drops, healed: Int
        let checksum: String
    }

    func report(_ run: Encounter, options: Options, width: Int, height: Int) -> Report? {
        guard valid, let viewport, Int(viewport.x) == width, Int(viewport.y) == height,
              samples.count == Self.count, minimumLive == options.enemies,
              minimumBatched <= options.enemies,
              options.camera != "overview" || minimumBatched == options.enemies,
              width > 0, height > 0, samples.allSatisfy({ $0.isFinite && $0 > 0 }) else { return nil }
        let sorted = samples.sorted()
        return Report(
            options: options,
            width: width,
            height: height,
            samples: samples.count,
            elapsedSeconds: samples.reduce(0, +) / 1000,
            medianMS: (sorted[Self.count / 2 - 1] + sorted[Self.count / 2]) / 2,
            p95MS: sorted[Self.count * 95 / 100 - 1],
            p99MS: sorted[Self.count * 99 / 100 - 1],
            minimumLive: minimumLive,
            minimumBatched: minimumBatched,
            peakInView: peakInView,
            peakShots: peakShots,
            peakFriendly: peakFriendly,
            peakHostile: peakHostile,
            peakEffects: peakEffects,
            droppedShots: run.droppedShots,
            droppedEffects: run.effects.dropped,
            kills: run.kills,
            hits: run.hits,
            drops: run.drops,
            healed: run.healed,
            checksum: run.checksum()
        )
    }
}

extension Encounter {
    func scriptedStep() {
        let phase = Float(tick) * 0.008
        step(direction: Point2(cos(phase), sin(2 * phase)))
    }

    /// Stable across processes. Exclude presentation, wall time and cosmetic randomness.
    func checksum() -> String {
        var hash: UInt64 = 14_695_981_039_346_656_037
        func mix(_ word: UInt64) { hash = (hash ^ word) &* 1_099_511_628_211 }
        func vector(_ point: Point2) {
            mix(UInt64(point.x.bitPattern) << 32 | UInt64(point.y.bitPattern))
        }
        mix(rng.seed)
        mix(dropStream.seed)
        for value in [tick, kills, hits, health, recovery, drops, healed, medkits.count] { mix(UInt64(value)) }
        for kit in medkits {
            vector(kit.point)
            mix(UInt64(kit.expires))
        }
        vector(player)
        for mite in mites {
            vector(mite.point)
            vector(Point2(mite.speed, mite.swirl))
            mix(UInt64(mite.health * 4 + mite.flash))
        }
        for shot in shots {
            vector(shot.point)
            vector(shot.velocity)
            mix(UInt64(shot.lastHit + 1))
            mix(UInt64(shot.life * 16 + shot.pierce * 2 + (shot.hostile ? 1 : 0)))
        }
        return String(hash, radix: 16)
    }
}
