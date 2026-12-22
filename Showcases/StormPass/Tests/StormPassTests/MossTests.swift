import AdaRender
import Foundation
import Testing

@testable import StormPassScene

@Suite struct MossTests {
    @Test func bankToChase() {
        var previous = FilmFrame(time: 15)
        for sample in 0...420 {
            let time = 15 + Float(sample) / 60
            let frame = FilmFrame(time: time)
            let eye = frame.eye
            let gap = eye.y - Valley.height(eye.x, eye.z)
            #expect(gap > 0.30)
            if sample == 0 || sample == 60 || sample == 179 {
                #expect(gap < 0.60)
                #expect(abs(eye.z + 132.7) < 0.8)
                #expect(eye.x > 3 && eye.x < 5)
            }
            let delta = eye - previous.eye
            let turn = frame.forward - previous.forward
            if sample == 180 {
                #expect((delta * delta).sum() > 25)
                #expect((turn * turn).sum() > 0.01)
            } else {
                #expect((delta * delta).sum() < 0.16)
                #expect((turn * turn).sum() < 0.0004)
            }
            #expect(eye == FilmFrame(time: Float(Shot.chase.time(Double(time - 15)))).eye)
            previous = frame
        }
        #expect(abs(previous.eye.y - 2.37) < 0.001)
        #expect(previous.eye.z > -100)
    }

    @Test func inspectBank() {
        var flight = Flight()
        var input = FlightControls()
        input.preset = 16
        input.pause = true
        let shot = flight.update(input, seconds: 0.05)
        #expect(shot.eye.w == 16)
        #expect(shot.eye.y >= Valley.flightFloor(shot.eye.x, shot.eye.z) + 1.24)
        #expect(shot.forward.y < -0.45)
        let patch = Point(3.43, 0.4, -132.15)
        let aim = unit(patch - flight.eye)
        #expect((aim * Point(shot.forward.x, shot.forward.y, shot.forward.z)).sum() > 0.95)
        input = FlightControls()
        input.direction = [1, 0, 0]
        let moved = flight.update(input, seconds: 0.02)
        #expect(moved.eye != shot.eye && moved.eye.w == 16)
        input = FlightControls()
        input.reset = true
        let reset = flight.update(input, seconds: 0.02)
        #expect(reset.eye == shot.eye && reset.forward == shot.forward)
    }

    @Test(arguments: ["moss_003", "lichen_rock"])
    func bankResources(name: String) throws {
        for suffix in ["_diff_1k.jpg", "_nor_gl_1k.jpg"] {
            let path = Scans.url(name + suffix)
            try #require(FileManager.default.fileExists(atPath: path.path))
            let bytes = try Data(contentsOf: path)
            let image = try AdaRender.Image.decode(from: bytes)
            #expect(image.width == 1024 && image.height == 1024)
        }
    }

    @Test func poolUsesDetailedGravel() throws {
        let stones = try Valley.stones(detailedBank: true)
        // The small valley meshes have open edges that expose the water in the low shot.
        let coarseGravel = stones.vertices.contains { vertex in
            let p = vertex.position
            return p.w == 1 && vertex.material.w < 0.19
                && abs(p.x - MossBank.center.x) < 1 && abs(p.z - MossBank.center.z) < 0.9
        }
        #expect(!coarseGravel)
    }

    @Test func bankGeometry() throws {
        let patch = try MossBank.build()
        let repeatPatch = try MossBank.build()
        #expect(patch.indices == repeatPatch.indices)
        #expect(patch.vertices.elementsEqual(repeatPatch.vertices) {
            $0.position == $1.position && $0.normal == $1.normal && $0.material == $1.material
        })
        #expect(patch.indices.allSatisfy { Int($0) < patch.vertices.count })
        #expect(patch.indices.count.isMultiple(of: 3))
        #expect(patch.vertices.count < 900_000)
        #expect(patch.vertices.contains { $0.position.w == 10 })
        #expect(patch.vertices.contains { $0.position.w == 11 })
        #expect(patch.vertices.allSatisfy {
            let p = $0.position
            return p.x > 1.4 && p.x < 7 && p.z > -134 && p.z < -128 && p.y.isFinite
        })
        #expect(MossBank.visible(from: FilmFrame(time: 16).eye))
        #expect(!MossBank.visible(from: FilmFrame(time: 8).eye))
        #expect(!MossBank.visible(from: FilmFrame(time: 58).eye))
    }
}
