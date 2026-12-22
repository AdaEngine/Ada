import Testing

@testable import StormPassScene

@Suite struct StormPassTests {
    @Test func flightIsOptIn() throws {
        #expect(try Options([]).mode == "--play")
        let flight = try? Options(["--fly", "1920x1080"])
        #expect(flight?.mode == "--fly")
        #expect(throws: StormError.self) { try Options(["--fly", "chase"]) }
        #expect(throws: StormError.self) { try Options(["--fly", "0x720"]) }
    }

    @Test func incompleteFramesCannotQualify() throws {
        let status = RenderStatus()
        #expect(throws: StormError.self) { try status.validate() }
        status.recordDraw()
        try status.validate()
        status.fail("Missing texture")
        status.recordDraw()
        #expect(!status.ready)
        #expect(throws: StormError.self) { try status.validate() }
    }

    @Test func bundledMeshes() throws {
        let rocks = try Scans.meshes("rock_moss_set_01", count: 12)
        #expect(rocks.count == 12)
        #expect(rocks[0].indices.count < rocks[6].indices.count)
        #expect(try Scans.meshes("coastal_cliff_02", count: 1)[0].indices.count > 300)
        #expect(try Scans.meshes("instruments", count: 1)[0].vertices.count > 100)
        #expect(throws: StormError.self) { try Scans.meshes("rock_moss_set_01", count: 1) }
    }

    @Test func secondaryResolution() {
        #expect(SecondarySize.dimension(3840, divisor: 2) == 1920)
        #expect(SecondarySize.dimension(2160, divisor: 3) == 720)
        #expect(SecondarySize.dimension(2560, divisor: 3) == 854)
        #expect(SecondarySize.dimension(65, divisor: 2) == 33)
    }

    @Test func braidedFloodplain() {
        // Count only continuous spans at least ten metres wide. Exclude the open sea.
        var wet = 0
        var channels = 0
        let sections = [600, 900, 1200, 1800, 2300, 3200, 4500, 6000]
        for z in sections {
            var span = 0
            for x in stride(from: -720, through: 722, by: 2) {
                if x <= 720 && Valley.height(Float(x), Float(z)) < 0 {
                    span += 2
                } else {
                    if span >= 10 {
                        wet += span
                        channels += 1
                    }
                    span = 0
                }
            }
        }
        let fraction = Float(wet) / Float(sections.count * 1442)
        #expect(fraction > 0.21)
        #expect(fraction < 0.46)
        #expect(channels >= sections.count * 5)
    }

    @Test func ridgePass() {
        let eye = FilmFrame(time: 8).eye
        let ground = Valley.height(eye.x, eye.z)
        #expect(ground > 360)
        #expect(eye.y - ground < 9)
        for t in stride(from: Float(0), to: 15, by: 1.0 / 30.0) {
            let camera = FilmFrame(time: t).eye
            #expect(camera.y - Valley.height(camera.x, camera.z) > 1)
        }
    }

    @Test func grassOnBanks() throws {
        let geometry = try Valley.stones()
        let blades = geometry.vertices.filter { $0.position.w == 2 }
        #expect(blades.count > 80000)
        #expect(blades.allSatisfy { abs($0.position.x) > 1.45 && $0.material.x > 0.05 })
    }

    @Test func denserMeadow() throws {
        let banks = try Valley.stones()
        let plants = banks.vertices.lazy.filter { $0.position.w == 2 }
        #expect(plants.count > 510000)
    }

    @Test func mudSeedsCoverEveryWheel() {
        let spray = Geometry.vehicle().vertices.filter { $0.position.w == 7 }
        let wheels = Set(spray.map { Int($0.material.w) })
        #expect(wheels == Set(0..<6))
        #expect(spray.count >= 6 * 64 * 4)
    }

    @Test func mudCycle() {
        let start = FilmFrame(time: 16).dirt
        let arrival = FilmFrame(time: 29).dirt
        let washed = FilmFrame(time: 36).dirt
        let rain = FilmFrame(time: 46).dirt
        let exit = FilmFrame(time: 58).dirt
        #expect(start.x < 0.1 && arrival.x > 0.95)
        #expect(washed.x < 0.1 && washed.y == 0 && washed.z == 1)
        #expect(rain.y > 0.8 && rain.z == 1)
        #expect(exit.y > 0.6 && exit.w > rain.w)
        #expect(FilmFrame(time: Float(Shot.full.time(60))).dirt == .zero)
    }

    @Test func flockRepeatsOnSeek() {
        let birds = Contact.flock()
        let repeatFlight = Contact.flock()
        #expect(birds.vertices.map(\.material) == repeatFlight.vertices.map(\.material))
        let seeds = Set(birds.vertices.map(\.material))
        #expect(seeds.count == 14)
        #expect(birds.vertices.allSatisfy { $0.position.w == 8 })
        for seed in seeds {
            let bird = birds.vertices.filter { $0.material == seed }
            #expect(bird.contains { $0.position.z < -1 })
            #expect(bird.contains { $0.position.z > 1 })
        }
    }

    @Test func contactFraming() {
        for t: Float in [54, 56, 58, 59.9] {
            let frame = FilmFrame(time: t)
            let horizon = 0.5 + frame.forward.y / (2 * frame.forward.w * frame.up.y)
            #expect(horizon > 0.535 && horizon < 0.64)
            #expect(abs(frame.eye.x) < 4)
            let point = Point(-frame.eye.x, frame.rover.y + 1 - frame.eye.y, frame.rover.z - frame.eye.z)
            func projected(_ axis: Quad) -> Float { (point * Point(axis.x, axis.y, axis.z)).sum() }
            let scale = 2 * frame.forward.w * projected(frame.forward)
            let x = 0.5 + projected(frame.right) / (scale * 16 / 9)
            let y = 0.5 - projected(frame.up) / scale
            #expect((0.63...0.73).contains(x))
            #expect((0.64...0.78).contains(y))
        }
    }

    @Test func contactSequence() {
        for t: Float in [0, 8, 24, 36, 42] { #expect(FilmFrame(time: t).contact == .zero) }
        let storm = FilmFrame(time: 46).contact
        #expect(storm.x == 1 && storm.y > 0.8 && storm.z == 0 && storm.w == 0)
        let lights = FilmFrame(time: 49.7).contact
        #expect(lights.w > 0 && lights.z == 0)
        let clear = FilmFrame(time: 54).contact
        #expect(clear.x < 0.2 && clear.y == 1 && clear.z == 1 && clear.w == 1)
        #expect(FilmFrame(time: Float(Shot.full.time(60))).contact == .zero)
        var last = FilmFrame(time: 42)
        for t in stride(from: Float(42), to: 60, by: 1.0 / 30.0) {
            let frame = FilmFrame(time: t)
            let motion = frame.eye - last.eye
            let pan = frame.forward - last.forward
            #expect((motion * motion).sum() < 0.16)
            #expect((pan * pan).sum() < 0.0001)
            last = frame
        }
    }

    @Test func hullAperture() {
        let ship = Contact.vessel()
        var lights = 0
        for i in stride(from: 0, to: ship.indices.count, by: 3) {
            let corners = ship.indices[i..<(i + 3)].map { ship.vertices[Int($0)] }
            let local = corners.map { vertex in
                let p = vertex.position
                let x = p.x - Contact.center.x
                return SIMD2<Float>(x, p.y - Contact.center.y - x * Contact.slope)
            }
            let outside = local.allSatisfy { $0.x < -380 } || local.allSatisfy { $0.x > 380 }
                || local.allSatisfy { $0.y < -50 } || local.allSatisfy { $0.y > 50 }
            #expect(outside)
            if corners[0].material.x > 3 { lights += 1 }
        }
        #expect(lights > 0)
    }

    @Test func shotBoundaries() {
        #expect(Shot.chase.time(0) == 15)
        #expect(Shot.full.time(15) == 15)
        #expect(Shot.aerial.time(15) == 0)
        #expect(Shot.chase.time(45) == 15)
        #expect(Shot.full.time(120.5) == 0.5)
    }

    @Test func fordAndWheels() {
        #expect(Valley.height(0, 0) < 0)
        #expect(Valley.height(0, -70) > 0)
        #expect(Valley.height(0, 108) > 0)
        for t in stride(from: Float(15), to: 60, by: 0.125) {
            let frame = FilmFrame(time: t)
            let eye = frame.eye
            #expect(eye.y > max(0, Valley.height(eye.x, eye.z)))
            #expect(abs(frame.left.y - Valley.height(-1, frame.rover.z)) < 0.001)
        }
    }

    @Test func invalidPresentationFails() throws {
        let options = try Options(["--present", "aerial", "1920x1080"])
        let status = RenderStatus()
        let meter = PresentationMeter(options, status: status)
        status.recordDraw()
        meter.retire(size: options.size, boundary: true, crossing: false)
        meter.retire(size: try Options(["--play", "640x480"]).size, boundary: false, crossing: false)
        #expect(meter.finished)
        #expect(status.failed)
    }

    @Test func statisticsIncludeDrain() throws {
        let run = try #require(Run(intervals: [0.002, 0.004, 0.003], seconds: 0.012))
        #expect(run.rate == 250)
        #expect(run.median == 0.003)
        #expect(run.p99 == 0.004)
        #expect(Run(intervals: [], seconds: 0) == nil)
    }

    @Test func invalidInput() throws {
        for args in [
            ["--still", "60", "outside.bgra"], ["--still", "nan", "invalid.bgra"],
            ["--play", "chase", "0x40"], ["--benchmark", "4097x1080"], ["--take", "aerial", "200x100", "raw.mp4"],
        ] {
            #expect(throws: StormError.self) { try Options(args) }
        }
        let scaled = try Options(["--present", "aerial", "1920x1080", "1.5"])
        #expect(scaled.windowScale == 1.5)
        #expect(scaled.shot == .aerial)
    }

    @Test func aerialClearanceAndDeterminism() {
        for time in stride(from: Float(0), to: 15, by: 0.125) {
            let frame = FilmFrame(time: time)
            #expect(frame.eye.y > max(0, Valley.height(frame.eye.x, frame.eye.z)))
            #expect(frame.eye == FilmFrame(time: time).eye)
        }
    }
}
