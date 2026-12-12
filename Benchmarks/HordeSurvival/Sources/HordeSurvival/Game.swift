import AdaEngine
import Dispatch

package struct HordeGame: App {
    let options: Options

    package init() {
        do {
            options = try Options(Array(CommandLine.arguments.dropFirst()))
        } catch {
            print(error)
            exit(2)
        }
    }

    package var body: some AppScene {
        EmptyWindow()
            .addPlugins(
                DefaultPlugins()
                    .disable(Physics2DPlugin.self)
                    .disable(TileMapPlugin.self)
                    .disable(Core3DPlugin.self)
                    .disable(AudioPlugin.self)
                    .disable(ScriptableObjectPlugin.self),
                HordePlugin(options: options)
            )
            .window(with: UIWindow.Configuration(
                title: "Horde Survival",
                frame: Rect(x: 40, y: 40, width: 1280, height: 720),
                minimumSize: Size(width: 720, height: 520)
            ))
    }
}

struct HordePlugin: Plugin {
    let options: Options

    func setup(in app: borrowing AppWorlds) {
        let session = Session(options)
        app.insertResource(session)
            .addSystem(StartHordeSystem.self, on: .startup)
            .addSystem(PlayHordeSystem.self, on: .update)
        app.getSubworldBuilder(by: .renderWorld)?
            .insertResource(session)
            .addSystem(ExtractHordeSystem.self, on: .extract)
            .addSystem(CountHordeBatchesSystem.self, on: .postUpdate)
    }
}

@Component
struct EnemySlot {
    let index: Int
    var point: Point2
}

@MainActor
final class Session: Resource {
    let options: Options
    var run: Encounter
    var display: Presentation?
    var overview: Bool
    var frame = FrameMeter()
    var lastFrame: UInt64?
    var frameMS: Double = 0
    var remainder: Double = 0
    var lastBatchCount = 0
    var renderFrames = 0
    var view = Point2(1280, 720)

    init(_ options: Options) {
        self.options = options
        overview = options.camera == "overview"
        run = Encounter(count: options.enemies, seed: options.seed)
        run.effects.enabled = options.effects
        run.immortal = options.profile
    }

    func update(_ input: Input) {
        let now = DispatchTime.now().uptimeNanoseconds
        let interval = Double(now - (lastFrame ?? now)) / 1_000_000
        lastFrame = now
        frameMS = frameMS == 0 ? interval : 0.9 * frameMS + 0.1 * interval
        if options.profile {
            frame.record(tick: run.tick, interval: interval)
            if run.tick == FrameMeter.totalTicks {
                finish()
            }
            run.scriptedStep()
            return
        }
        for case let event as KeyEvent in input.getInputEvents() where event.status == .down && !event.isRepeated {
            switch event.keyCode {
            case .tab: overview.toggle()
            case .p where run.health > 0:
                run.paused.toggle()
                remainder = 0
                lastFrame = nil
            case .r:
                run = Encounter(count: options.enemies, seed: options.seed)
                run.effects.enabled = options.effects
                remainder = 0
                lastFrame = nil
            default: break
            }
        }
        guard !run.paused && run.health > 0 else {
            return
        }
        var movement = Point2.zero
        if input.isKeyPressed(.a) || input.isKeyPressed(.arrowLeft) { movement.x -= 1 }
        if input.isKeyPressed(.d) || input.isKeyPressed(.arrowRight) { movement.x += 1 }
        if input.isKeyPressed(.w) || input.isKeyPressed(.arrowUp) { movement.y += 1 }
        if input.isKeyPressed(.s) || input.isKeyPressed(.arrowDown) { movement.y -= 1 }
        remainder += lastFrame == nil ? 0 : min(6, interval * 0.06)
        while remainder >= 1 {
            run.step(direction: movement)
            remainder -= 1
        }
    }

    private func finish() -> Never {
        guard renderFrames == FrameMeter.totalTicks,
              let report = frame.report(run, options: options, width: Int(view.x), height: Int(view.y)),
              let json = try? JSONEncoder().encode(report),
              let line = String(data: json, encoding: .utf8) else {
            print("Incomplete Horde Survival profile")
            exit(1)
        }
        print(line)
        exit(0)
    }
}

@System
@MainActor
func StartHorde(_ context: WorldUpdateContext, _ state: Res<Session>) {
    let session = state.wrappedValue
    let world = context.world
    let display = Presentation()
    session.display = display
    var camera = Camera()
    camera.backgroundColor = .fromHex(0x070b15)
    let lens = world.spawn("Keeper camera", bundle: Camera2D(
        camera: camera,
        orthographicProjection: .init(scale: 2)
    ))
    lens.components += Camera2DController(zoom: 2)
    display.createGround(in: world)
    world.spawnBatch(count: session.options.enemies, name: "Blood mite") { slot in
        let point = session.run.mites[slot].point
        let herald = Mite.herald(slot)
        let size: Float = herald ? 21 : 12
        if !session.options.reference { NoFrustumCulling() }
        EnemySlot(index: slot, point: point)
        Sprite(texture: herald ? display.art.herald : display.art.mite, size: Size(width: size, height: size))
    }
    print("Horde Survival ready | \(session.options.enemies) enemies")
}

@System
@MainActor
func PlayHorde(
    _ state: Res<Session>,
    _ input: Res<Input>,
    _ cameras: Query<Camera, Ref<Camera2DController>>,
    _ slots: Query<Ref<EnemySlot>>,
    _ enemies: Query<Ref<EnemySlot>, Sprite>
) {
    let session = state.wrappedValue
    guard let display = session.display else {
        return
    }
    session.update(input.wrappedValue)
    let run = session.run
    var measuredSize = Point2.zero
    cameras.forEach { camera, controller in
        let size = camera.projectionViewportSize
        measuredSize = Point2(size.width, size.height)
        if size.width > 0 && size.height > 0 { session.view = measuredSize }
        display.focus(session)
        controller.wrappedValue.zoom = display.zoom
        controller.wrappedValue.snap(to: Vector2(display.center.x, display.center.y))
    }
    if session.options.profile && run.tick > FrameMeter.warmup {
        session.frame.observeViewport(measuredSize)
    }
    var live = 0
    var inView = 0
    let half = session.view / (2 * display.zoom)
    display.enemies.removeAll(keepingCapacity: true)
    if session.options.reference {
        enemies.batched().forEach { slot, sprite in
            let index = slot.wrappedValue.index
            let mite = run.mites[index]
            slot.wrappedValue.point = mite.point
            let point = slot.wrappedValue.point
            let delta = point - display.center
            live += 1
            if abs(delta.x) <= half.x && abs(delta.y) <= half.y { inView += 1 }
            guard abs(delta.x) <= half.x + 11, abs(delta.y) <= half.y + 11 else {
                return
            }
            let herald = Mite.herald(index)
            var face = sprite
            if herald {
                face.tintColor = mite.flash > 0 ? .fromHex(0x55ffff) : run.ringPhase(index) >= 210 ? .yellow : .white
            }
            let position = Vector3(point.x, point.y, herald ? 3 : 2)
            display.enemies.append(.init(transform: Transform(position: position), sprite: face))
        }
    } else {
        display.beginRuns()
        let center = display.center
        let mites = run.mites
        var small: [SpriteRun.Quad] = []
        var large: [SpriteRun.Quad] = []
        swap(&small, &display.runs[Presentation.Layer.mite.rawValue].quads)
        swap(&large, &display.runs[Presentation.Layer.herald.rawValue].quads)
        slots.batched().updateEach { slot in
            let mite = mites[slot.index]
            let point = mite.point
            slot.point = point
            let delta = point - center
            live += 1
            if abs(delta.x) <= half.x && abs(delta.y) <= half.y { inView += 1 }
            guard abs(delta.x) <= half.x + 11, abs(delta.y) <= half.y + 11 else {
                return
            }
            if Mite.herald(slot.index) {
                let tint: Color = mite.flash > 0 ? .fromHex(0x55ffff) : run.ringPhase(slot.index) >= 210 ? .yellow : .white
                large.append(.init(x: point.x, y: point.y, width: 21, height: 21, tint: tint))
            } else {
                small.append(.init(x: point.x, y: point.y, width: 12, height: 12))
            }
        }
        swap(&small, &display.runs[Presentation.Layer.mite.rawValue].quads)
        swap(&large, &display.runs[Presentation.Layer.herald.rawValue].quads)
    }
    display.compose(session, live: live, inView: inView)
}

// Flat 2D coordinates need only a translation. Feed the public AdaSprite extraction
// resource directly, keeping the native sort, batching, instancing and draw passes.
@System
@MainActor
func ExtractHorde(_ state: Res<Session>, _ additional: ResMut<AdditionalExtractedSprites>) {
    guard let display = state.wrappedValue.display else {
        return
    }
    swap(&display.runs, &additional.wrappedValue.runs)
    var sprites: [Entity.ID: ExtractedSprite] = [:]
    swap(&sprites, &additional.wrappedValue.sprites)
    sprites.removeAll(keepingCapacity: true)
    sprites.reserveCapacity(display.enemies.count + display.items.count)
    var key = -1
    func append(_ group: [Presentation.Item]) {
        for item in group {
            let sprite = item.sprite
            sprites[key] = ExtractedSprite(
                entityId: key,
                texture: sprite.texture?.asset,
                size: sprite.size,
                flipX: false,
                flipY: false,
                tintColor: sprite.tintColor,
                transform: item.transform,
                worldTransform: Transform3D(translation: item.transform.position)
            )
            key -= 1
        }
    }
    append(display.enemies)
    append(display.items)
    swap(&sprites, &additional.wrappedValue.sprites)
}

/// A render-world cross-check separate from the geometric HUD count.
@System
@MainActor
func CountHordeBatches(_ state: Res<Session>, _ batches: Res<SpriteBatches>) {
    let session = state.wrappedValue
    guard let art = session.display?.art else {
        return
    }
    var count = 0
    for batch in batches.wrappedValue.batches.values where batch.texture === art.mite.asset || batch.texture === art.herald.asset {
        count += batch.range.count
    }
    if count == session.options.enemies && session.lastBatchCount != count {
        print("Horde Survival | enemy quads in render batches: \(count)")
    }
    session.lastBatchCount = count
    session.renderFrames += 1
    if session.options.profile && session.renderFrames > FrameMeter.warmup {
        session.frame.observeBatch(count, population: session.options.enemies)
    }
}
