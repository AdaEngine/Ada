import AdaEngine

/// All particles follow the same analytic field, so replay is independent of refresh rate.
private struct Spark {
    let path: Float
    let speed: Float
    let drift: Float
    let width: Float
    let phase: Float
    let color: Color
    let size: Float
}

@MainActor
private final class Swarm {
    private let sparks: [Spark]
    private var runs: [SpriteRun]
    private let glow: Texture2D

    init() {
        var seed: UInt32 = 42
        func random() -> Float {
            seed = seed &* 1_664_525 &+ 1_013_904_223
            return Float(seed >> 8) / 16_777_216
        }
        var values: [Spark] = []
        values.reserveCapacity(50_000)
        let cool = [Color(0.07, 0.53, 1, 0.8), Color(0.15, 1, 0.86, 0.98), Color(0.78, 1, 0.94, 1)]
        let warm = [Color(1, 0.19, 0.06, 0.9), Color(1, 0.62, 0.07, 1), Color(1, 0.93, 0.57, 1)]
        for index in 0..<50_000 {
            let palette = index.isMultiple(of: 2) ? cool : warm
            let band = random()
            let depth = random()
            values.append(Spark(
                path: random(),
                speed: 0.035 + 0.065 * random(),
                drift: 6.283 * random(),
                width: (random() - 0.5) * (0.03 + 0.39 * band * band),
                phase: 6.283 * random(),
                color: palette[Int(random() * 3)],
                size: 0.005 + 0.018 * depth * depth
            ))
        }
        sparks = values
        var image = Image(width: 48, height: 48, color: .clear)
        for y in 0..<48 {
            for x in 0..<48 {
                let dx = (Float(x) - 23.5) / 24
                let dy = (Float(y) - 23.5) / 24
                let radius = (dx * dx + dy * dy).squareRoot()
                let halo = max(0, 1 - radius)
                let light = min(1, max(0, 1.65 - 8 * radius) + 0.44 * halo * halo * halo)
                image.setPixel(in: [Float(x), Float(y)], color: Color(1, 1, 1, light))
            }
        }
        let texture = Texture2D(image: image)
        glow = texture
        runs = [SpriteRun(texture: texture, layer: 0), SpriteRun(texture: texture, layer: 0.1)]
    }

    func draw(_ frame: DemoFrame, into output: inout [SpriteRun]) {
        if runs.isEmpty {
            runs = [SpriteRun(texture: glow, layer: 0), SpriteRun(texture: glow, layer: 0.1)]
        }
        let count = frame.stress ? 50_000 : 10_000
        for layer in 0..<2 {
            var quads: [SpriteRun.Quad] = []
            swap(&quads, &runs[layer].quads)
            quads.removeAll(keepingCapacity: true)
            quads.reserveCapacity(count / 2)
            let sign: Float = layer == 0 ? 1 : -1
            let t = frame.time
            let height = frame.size.y
            let width = frame.size.x
            for index in stride(from: layer, to: count, by: 2) {
                let spark = sparks[index]
                let cycle = spark.path + t * spark.speed
                let u = (cycle - cycle.rounded(.down)) * 2 - 1
                let bend = u * 4.3 + Math.sin(t * 0.48) * 0.7
                let twist = Math.cos(bend * 1.9 - t * 1.25 + spark.drift)
                let x = u * sign
                let dx = x - frame.cursor.x
                let pull = 1 / (1 + dx * dx * 12)
                let arch = 0.48 * Math.sin(bend)
                var y = arch + spark.width + 0.11 * twist + 0.09 * Math.sin(spark.phase + t + u * 7)
                y += (frame.cursor.y - y) * pull * 0.67
                let pulse = max(0, 1 - abs(abs(dx) - frame.wave * 0.9) * 7)
                y += sign * pulse * 0.23
                let size = height * spark.size * (1.1 + 0.43 * twist + pulse)
                quads.append(.init(x: x * width * 0.49, y: y * height * 0.47, width: size, height: size, tint: spark.color))
            }
            swap(&runs[layer].quads, &quads)
        }
        // The renderer still owns the other pair until the next extraction.
        swap(&runs, &output)
        #if os(WASI)
        recordWorkload(count: output[0].quads.count + output[1].quads.count, time: frame.time)
        #endif
    }
}

final class ExtractFireflies: System {
    private let source = Extract<Res<DemoFrame>>()
    private let output = ResMut<AdditionalExtractedSprites>()
    @MainActor private var swarm: Swarm?

    var queries: SystemQueries { SystemQueries(queries: [source, output]) }
    init(world _: World) {}

    @MainActor
    func update(context _: UpdateContext) {
        if swarm == nil { swarm = Swarm() }
        swarm?.draw(source().wrappedValue, into: &output.wrappedValue.runs)
    }
}
