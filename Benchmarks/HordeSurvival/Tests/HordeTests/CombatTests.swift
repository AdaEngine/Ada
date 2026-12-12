@testable import HordeKit
import Testing

@Suite struct CombatTests {
    @Test func openingAndPursuit() {
        let run = Encounter(count: 100_000, seed: 42)
        #expect(run.mites.count == 100_000)
        #expect(run.mites.allSatisfy { lengthSquared($0.point) >= 80 * 80 })
        let far = run.mites[12_345].point
        run.step(direction: .zero)
        #expect(lengthSquared(run.mites[12_345].point) < lengthSquared(far))
        #expect(run.shots.isEmpty == false)
    }
}

extension CombatTests {
    @Test func simultaneousHitsReplaceOnce() {
        let run = Encounter(count: 2, seed: 777)
        run.mites[1].point = Point2(30, 0)
        run.shots = Array(repeating: Shot(point: Point2(24, 0), velocity: Point2(6, 0), hostile: false, life: 4), count: 2)
        run.step(direction: .zero)
        #expect(run.kills == 1)
        #expect(run.mites.count == 2)
        #expect(abs(run.mites[1].point.x) == 2400 || abs(run.mites[1].point.y) == 1350)
        #expect(run.effects.kick > 0)
    }

    @Test func pauseRecoveryAndDefeat() {
        let run = Encounter(count: 1, seed: 44)
        run.paused = true
        run.step(direction: Point2(1, 0))
        #expect(run.tick == 0)
        run.paused = false
        run.shots.append(Shot(point: .zero, velocity: .zero, hostile: true, life: 2))
        run.step(direction: .zero)
        run.hurt()
        #expect(run.health == 7)
        #expect(run.shots.allSatisfy { !$0.hostile || $0.point != .zero })
        for _ in 0..<7 {
            run.recovery = 0
            run.hurt()
        }
        run.step(direction: Point2(0, 1))
        #expect(run.tick == 1)
    }
}

extension CombatTests {
    @Test func measurementWindow() {
        var meter = FrameMeter()
        for tick in 1...3901 {
            meter.record(tick: tick, interval: Double(tick))
        }
        #expect(meter.samples.count == 3600)
        #expect(meter.samples.first == 301)
        #expect(meter.samples.last == 3900)
    }
}

extension CombatTests {
    @Test func repeatableCombat() {
        let visible = Encounter(count: 100_000, seed: 42)
        let bare = Encounter(count: 100_000, seed: 42)
        visible.immortal = true
        bare.immortal = true
        bare.effects.enabled = false
        for _ in 0..<350 {
            visible.scriptedStep()
            bare.scriptedStep()
        }
        #expect(visible.shots.count >= 2000)
        #expect(visible.kills > 0)
        #expect(visible.checksum() == bare.checksum())
        #expect(bare.effects.particles.isEmpty)
        #expect(!visible.effects.particles.isEmpty)
    }

    @Test func invalidSettings() {
        for args in [["--seed"], ["--seed", "-1"], ["--enemies", "10"], ["--camera", "bad"], ["--unknown"]] {
            #expect(throws: Options.Invalid.self) { try Options(args) }
        }
    }
}

extension CombatTests {
    @Test func heavyPresetKeepsBothPatterns() {
        let run = Encounter(count: 200_000, seed: 42)
        run.immortal = true
        for _ in 0..<180 { run.scriptedStep() }
        #expect(run.droppedShots == 0)
        #expect(run.shots.contains { !$0.hostile })
        #expect(run.shots.contains { $0.hostile })
    }

    @Test func cornersHaveSeparateNeighborCells() throws {
        var grid = Grid(count: 1)
        let last = grid.cell(Point2(Encounter.half.x, 0))
        let firstOnNextRow = grid.cell(Point2(-Encounter.half.x, 16))
        try #require(last + 1 < firstOnNextRow - 1)
        grid.add(0, at: Encounter.half)
        var nearby: [Int] = []
        grid.near(Encounter.half) { nearby.append($0) }
        #expect(nearby == [0])
    }
}
