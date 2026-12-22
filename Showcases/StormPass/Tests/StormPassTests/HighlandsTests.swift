import AdaEngine
@_spi(Internal) import AdaRender
import Foundation
import Testing

@testable import StormPassScene

@Suite struct HighlandsTests {
    @Test func editsAndClearance() {
        let cuts = [6, 15, 18, 24, 30]
        var prior = FilmFrame(time: 0)
        var jumps: [Int] = []
        for sample in 1...1800 {
            let time = Float(sample) / 30
            let frame = FilmFrame(time: time)
            let eye = frame.eye
            let step = eye - prior.eye
            if (step * step).sum() > 2 { jumps.append(sample) }
            #expect(eye.y > Valley.flightFloor(eye.x, eye.z) + 0.30)
            #expect(frame.eye == FilmFrame(time: time).eye)
            prior = frame
        }
        #expect(jumps == cuts.map { $0 * 30 })
    }

    @Test func wheelShotAndSuspension() {
        var articulation: Float = 0
        var bodyRise: Float = 0
        var framed = true
        for step in 0..<180 {
            let frame = FilmFrame(time: 24 + Float(step) / 30)
            let eye = frame.eye
            let z = frame.rover.z
            framed = framed && eye.x < -1.55 && eye.x > -2.7 && abs(eye.z - z) < 1.4 && frame.forward.z > 0.7
            for axle in 0..<3 {
                let at = z + Float(axle - 1) * 1.42
                #expect(abs(frame.left[axle] - Valley.height(-1, at)) < 0.001)
                #expect(abs(frame.rightWheels[axle] - Valley.height(1, at)) < 0.001)
            }
            articulation = max(articulation, abs(frame.left.x - frame.left.z))
            bodyRise = max(bodyRise, abs(frame.rover.y - FilmFrame(time: eye.w - 0.2).rover.y))
        }
        #expect(framed)
        #expect(articulation > 0.14)
        #expect(bodyRise > 0.044)
    }

    @Test func freeCameraDoesNotCut() {
        var flight = Flight()
        var input = FlightControls()
        input.preset = 26
        let home = flight.update(input, seconds: 0)
        #expect(home.eye.y >= Valley.flightFloor(home.eye.x, home.eye.z) + 1.24)
        input.preset = nil
        for _ in 0..<48 {
            let eye = flight.update(input, seconds: 0.1).eye
            #expect(eye.x == home.eye.x && eye.y == home.eye.y && eye.z == home.eye.z)
        }
        input.reset = true
        #expect(flight.update(input, seconds: 0.02).eye == home.eye)
    }

    @Test func slopeCoverage() {
        let terrain = Valley.terrain(reduced: true)
        for side: Float in [-1, 1] {
            var ledges = 0
            var moss = 0
            for v in terrain.vertices {
                let p = v.position
                if p.x * side > 480 && p.y > 55 && p.z > 0 && p.z < 4300 && v.normal.y > 0.63 {
                    ledges += 1
                    if v.material.w < -0.5 { moss += 1 }
                }
            }
            #expect(ledges > 500)
            #expect(moss * 2 > ledges)
            #expect(moss < ledges)
        }
    }

    @Test func anchorsFollowBothSlopes() {
        let field = HighlandSurface(Valley.terrain())
        for sign in [-1, 1] {
            var richTiles = 0
            for i in 95...165 where i.isMultiple(of: 5) {
                let key = SIMD2<Int>(sign * i, 155)
                let x = Float(key.x) * HighlandSurface.tileSize + 4
                let z = Float(key.y) * HighlandSurface.tileSize + 4
                let soil = field.sample(x, z)
                #expect(soil.height <= Valley.flightFloor(x, z) + 0.001)
                if soil.height < 50 || soil.cover < 0.4 { continue }
                let patch = field.tile(key)
                let another = field.tile(key)
                #expect(patch.indices == another.indices)
                #expect(patch.vertices.map(\.position) == another.vertices.map(\.position))
                let shoots = patch.vertices.filter { $0.position.w == 13 && $0.material.y == 0 }
                let caps = patch.vertices.filter { $0.position.w == 12 && $0.material.w == 1 }
                if shoots.count > 900 && caps.count > 50 { richTiles += 1 }
                let roots = shoots.allSatisfy {
                    let p = $0.position
                    return p.y < field.sample(p.x, p.z).height + 0.05
                }
                #expect(roots)
            }
            #expect(richTiles >= 2)
        }
    }

    @MainActor
    @Test(.enabled(if: ProcessInfo.processInfo.environment["STORM_TOUR"] != nil))
    func highlandTour() async throws {
        let folder = try #require(ProcessInfo.processInfo.environment["STORM_TOUR"])
        unsafe RenderEngine.configurations.preferredBackend = .saga
        unsafe RenderEngine.configurations.upscaling = .disabled
        let target = try await NativeTarget(Options(["--fly", "960x540"]))
        func render(_ pose: FilmFrame, _ name: String) async throws -> Data {
            target.film.status.publish(pose)
            target.film.move(pose.eye.w)
            for _ in 0..<12 { try await target.app.update() }
            try await target.app.waitForPipelinedUpdates()
            try target.film.status.validate()
            let result = try await target.device.readImage(from: target.texture)
            let image = try #require(result)
            let bytes = image.data
            #expect(bytes.count == 960 * 540 * 4)
            try bytes.write(to: URL(fileURLWithPath: folder).appendingPathComponent(name + ".bgra"))
            return bytes
        }
        var flight = Flight()
        var input = FlightControls()
        input.preset = 26
        input.pause = true
        let home = try await render(flight.update(input, seconds: 0), "wheel")
        input = FlightControls()
        input.direction = [-1, 0, 0]
        let away = try await render(flight.update(input, seconds: 0.1), "strafe")
        #expect(home != away)
        input = FlightControls()
        input.reset = true
        let reset = try await render(flight.update(input, seconds: 0.1), "reset")
        #expect(flight.paused && flight.time == 26)
        #expect(home == reset)
        func visit(_ x: Float, _ z: Float, _ altitude: Float, _ time: Float, _ name: String) async throws {
            var pose = FilmFrame(time: time)
            pose.eye = [x, Valley.flightFloor(x, z) + altitude, z, time]
            let forward = unit(SIMD3<Float>(x > 0 ? -0.75 : 0.75, altitude > 8 ? -0.16 : -0.44, 1))
            let right = unit(crossProduct([0, 1, 0], forward))
            pose.right = Quad(right, 0)
            pose.up = Quad(crossProduct(forward, right), 1)
            pose.forward = Quad(forward, 0.52)
            _ = try await render(pose, name)
        }
        try await visit(-1280, 1400, 2.4, 8, "west")
        try await visit(1340, 1400, 2.4, 8, "east")
        try await visit(1650, 800, 3.2, 8, "ravine")
        try await visit(-1020, 1400, 1.29, 8, "cleft")
        try await visit(1590, 1400, 1.29, 8, "ledge")
        try await visit(-1280, 1400, 54, 8, "cloud")
        try await visit(-1280, 1400, 54, 22, "drift")
        // At the zenith, the two poses see the same point on the overhead cloud deck.
        // Look up through several broken banks and compare with clear air directly above.
        func zenith(_ x: Float, _ y: Float, _ z: Float, name: String) async throws -> Int {
            var pose = FilmFrame(time: 8)
            pose.eye = [x, y, z, 8]
            pose.right = [1, 0, 0, 0]
            pose.up = [0, 0, -1, 1]
            pose.forward = [0, 1, 0, 0.42]
            let sky = try await render(pose, name)
            var green = 0
            for row in 267..<273 {
                for column in 477..<483 {
                    green += Int(sky[(row * 960 + column) * 4 + 1])
                }
            }
            return green / 36
        }
        var cloudContrast = 0
        for z: Float in [200, 820, 1400, 2160, 3570] {
            let x = try #require(stride(from: Float(-480), through: -2400, by: -8).first {
                (126...168).contains(Valley.flightFloor($0, z))
            })
            let floor = Valley.flightFloor(x, z)
            let inside = try await zenith(x, floor + 37, z, name: "inside-\(Int(z))")
            let above = try await zenith(x, floor + 310, z, name: "above-\(Int(z))")
            cloudContrast = max(cloudContrast, inside - above)
        }
        #expect(cloudContrast >= 5)
    }

    @Test func fenderClearance() throws {
        let vertices = Geometry.vehicle().vertices
        for wheel in 0..<6 {
            let axle = wheel % 3
            let z = Float(axle - 1) * 1.42
            let sign: Float = wheel < 3 ? -1 : 1
            let tyre = Set(vertices.filter { $0.position.w == 3 && $0.material.w == Float(wheel) }.map(\.position))
            #expect(!tyre.isEmpty)
            let underside = try #require(vertices.lazy.filter {
                let p = $0.position
                return p.w == 3 && $0.material.w < 0 && p.x * sign > 1.17 && abs(p.z - z) < 0.7
            }.map { $0.position.y }.min())
            var clearance: Float = 5
            for sample in 0...720 {
                let frame = FilmFrame(time: 18 + Float(sample) / 60)
                let height = wheel < 3 ? frame.left[axle] : frame.rightWheels[axle]
                let angle = frame.rover.z / 0.54
                let cosine = Foundation.cos(angle)
                let sine = Foundation.sin(angle)
                for p in tyre {
                    let top = (p.y - 0.54) * cosine - (p.z - z) * sine + 0.54 + height
                    let depth = (p.y - 0.54) * sine + (p.z - z) * cosine + z
                    let bottom = underside + frame.rover.y + p.x * frame.left.w + depth * frame.rover.w
                    clearance = min(clearance, bottom - top)
                }
            }
            #expect(clearance >= 0.01)
        }
    }

    @Test func roundedSpray() {
        let drops = Geometry.vehicle().vertices.filter { $0.position.w == 4 }
        let groups = Dictionary(grouping: drops, by: \.material)
        #expect(groups.count >= 1000)
        let rounded = groups.values.allSatisfy { vertices in
            let outline = vertices.map(\.position)
            let width = outline.map { abs($0.x) }.max() ?? 0
            let height = outline.map { abs($0.y) }.max() ?? 0
            guard width > 0 && height > width else {
                return false
            }
            return outline.allSatisfy {
                let local = SIMD2<Float>($0.x / width, $0.y / height)
                return (local * local).sum() < 1.01
            }
        }
        #expect(rounded)
    }

    @Test func fineMossAlongLedges() {
        let surface = HighlandSurface(Valley.terrain())
        for sign in [-1, 1] {
            var cushions = 0
            var fronds = 0
            var longest: Float = 0
            for i in stride(from: 95, through: 165, by: 5) {
                let key = SIMD2<Int>(sign * i, 155)
                let soil = surface.sample(Float(key.x) * HighlandSurface.tileSize + 4, 1399)
                if soil.height < 50 || soil.cover < 0.4 { continue }
                let patch = surface.tile(key)
                var base = SIMD4<Float>.zero
                for v in patch.vertices {
                    if v.position.w == 12 && v.material.w == 1 { cushions += 1 }
                    if v.position.w != 14 { continue }
                    if v.material.w == 0 {
                        base = v.position
                    } else {
                        let offset = v.position - base
                        longest = max(longest, Foundation.sqrt((offset * offset).sum()))
                        fronds += 1
                    }
                }
            }
            #expect(cushions > 100)
            #expect(fronds >= cushions * 12)
            #expect(longest > 0.01 && longest < 0.08)
        }
    }

    @Test func curvedSedgeAndRoundMoss() {
        let surface = HighlandSurface(Valley.terrain())
        var bent = 0
        var shoulders = 0
        var cushions = 0
        var fronds = 0
        for key in [SIMD2<Int>(-142, 155), [-143, 156], [-140, 155], [-141, 156]] {
            let patch = surface.tile(key)
            for vertex in patch.vertices {
                if vertex.position.w == 13 && vertex.material.y > 0 && vertex.material.y < 1 { bent += 1 }
                if vertex.position.w == 14 && vertex.material.w == 1 { fronds += 1 }
                if vertex.position.w != 12 { continue }
                if vertex.material.w == 1 { cushions += 1 }
                if vertex.material.w > 0 && vertex.material.w < 1 { shoulders += 1 }
            }
        }
        #expect(cushions > 50)
        #expect(bent > 500)
        #expect(shoulders >= 20 * cushions)
        #expect(fronds >= 36 * cushions)
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["STORM_NORDIC"] != nil))
    func nordicBank() throws {
        let bank = try MossBank.build()
        let scans = bank.vertices.filter { $0.position.w >= 15 }
        #expect(!scans.isEmpty, "Missing Nordic bank geometry")
        #expect(Set(scans.map { Int($0.material.z) }) == Set(0...7))
        #expect(scans.allSatisfy {
            (0...1).contains($0.material.x) && (0...1).contains($0.material.y) && $0.position.x > 1.65
        })
        #expect(bank.indices.allSatisfy { Int($0) < bank.vertices.count })
    }
}
