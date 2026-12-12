@testable import HordeKit
import Testing

@Suite struct RecoveryTests {
    @Test func clearOpening() {
        for count in [100_000, 200_000] {
            let run = Encounter(count: count, seed: 42)
            let clear = run.mites.allSatisfy { lengthSquared($0.point) >= 180 * 180 }
            #expect(clear)
        }
    }

    @Test func fastMitesLeaveRoomForDodging() {
        let run = Encounter(count: 5, seed: 12)
        for index in 1...4 {
            run.mites[index] = Mite(point: Point2(35, 0), speed: 0.7, swirl: 0, health: 1)
        }
        run.step(direction: .zero)
        #expect(run.mites.dropFirst().filter { $0.point.x > 35 }.count == 3)
        #expect(run.mites.dropFirst().filter { $0.point.x < 35 }.count == 1)
    }

    private func fight(seed: UInt64, health: Int = 7) -> Encounter {
        let run = Encounter(count: 2, seed: seed)
        run.health = health
        run.mites[1].point = Point2(26, 0)
        run.shots.append(Shot(point: Point2(20, 0), velocity: Point2(6, 0), hostile: false, life: 4))
        run.step(direction: .zero)
        return run
    }

    @Test func seededKillHealsOnce() {
        let run = fight(seed: 44)
        #expect(run.kills == 1)
        #expect(run.health == 8)
        #expect(fight(seed: 42).health == 7)
    }
}
