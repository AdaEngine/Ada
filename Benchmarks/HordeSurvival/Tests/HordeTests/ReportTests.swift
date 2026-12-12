@testable import HordeKit
import Testing

@Suite struct ReportTests {
    @Test func rejectIncompleteOverview() throws {
        let options = try Options(["--profile", "--camera", "overview"])
        let game = Encounter(count: options.enemies, seed: options.seed)
        var meter = FrameMeter()
        meter.observeViewport(Point2(1280, 720))
        meter.minimumLive = game.mites.count
        meter.minimumBatched = game.mites.count - 1
        for tick in 1...3900 {
            meter.record(tick: tick, interval: 20)
        }
        let incomplete = meter.report(game, options: options, width: 1280, height: 720)
        #expect(incomplete == nil)
        meter.minimumBatched = game.mites.count
        let result = try #require(meter.report(game, options: options, width: 1280, height: 720))
        #expect(result.elapsedSeconds == 72)
        #expect(result.medianMS == 20)
        #expect(result.samples == 3600)
    }

    @Test func rejectMissingSamplesAndNonfiniteTime() throws {
        let options = try Options(["--profile"])
        let game = Encounter(count: options.enemies, seed: options.seed)
        var meter = FrameMeter()
        meter.observeViewport(Point2(1280, 720))
        meter.minimumLive = game.mites.count
        meter.minimumBatched = 500
        #expect(meter.report(game, options: options, width: 1280, height: 720) == nil)
        meter.samples = Array(repeating: Double.nan, count: FrameMeter.count)
        #expect(meter.report(game, options: options, width: 1280, height: 720) == nil)
    }

    @Test func supportsImmortalReplaysAndBoundedEffects() {
        let game = Encounter(count: 2, seed: 2)
        game.immortal = true
        for _ in 0..<12 {
            game.recovery = 0
            game.hurt()
        }
        #expect(game.health == 1)
        #expect(game.hits == 12)
        for _ in 0..<500 { game.effects.burst(at: .zero, direction: .zero) }
        #expect(game.effects.particles.count == Effects.capacity)
        #expect(game.effects.dropped == 5000 - Effects.capacity)
        for _ in 0..<240 { game.effects.advance() }
        #expect(game.effects.particles.isEmpty)
        #expect(game.effects.kick == 0)
    }
}

extension ReportTests {
    @Test func settlesDuringSustainedFire() {
        var effects = Effects()
        var settled = 0
        for tick in 0..<90 {
            effects.advance()
            effects.burst(at: .zero, direction: .zero)
            if tick > 15 && effects.kick == 0 { settled += 1 }
        }
        #expect(settled > 0)
    }

    @Test func retireOldestStainsAfterCompaction() {
        var effects = Effects()
        for index in 0..<410 {
            effects.burst(at: Point2(Float(index), 0), direction: .zero)
        }
        for _ in 0..<18 { effects.advance() }
        for index in 410..<780 {
            effects.burst(at: Point2(Float(index), 0), direction: .zero)
        }
        #expect(effects.particles.count == Effects.capacity)
        #expect(effects.particles.first?.point.x == 14)
    }

    @Test func invalidateResizedProfile() throws {
        let options = try Options(["--profile"])
        let game = Encounter(count: options.enemies, seed: options.seed)
        var meter = FrameMeter()
        meter.minimumLive = game.mites.count
        meter.minimumBatched = 500
        meter.samples = Array(repeating: 16, count: FrameMeter.count)
        meter.observeViewport(Point2(1280, 720))
        meter.observeViewport(Point2(1024, 768))
        let changedViewport = meter.report(game, options: options, width: 1024, height: 768)
        #expect(changedViewport == nil)
    }
}
