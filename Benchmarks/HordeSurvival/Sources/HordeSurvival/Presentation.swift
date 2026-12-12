import AdaEngine

@MainActor
final class Presentation {
    struct Item {
        let transform: Transform
        let sprite: Sprite
    }

    enum Layer: Int {
        case stain, mite, herald, spray, shard, ember
    }

    var runs: [SpriteRun] = []
    let art = Art()
    let font = ReadoutFont()
    var items: [Item] = []
    var enemies: [Item] = []
    var center = Point2.zero
    var zoom: Float = 2
    private var screenScale: Float = 1
    private let aqua = Color.fromHex(0x55fff3)
    private let gold = Color.fromHex(0xffcc66)
    private let coral = Color.fromHex(0xff5979)
    private let ink = Color.fromHex(0x070b15).opacity(0.94)

    init() {
        items.reserveCapacity(Encounter.shotLimit + Effects.capacity + 512)
    }

    func beginRuns() {
        if runs.isEmpty {
            runs = [
                SpriteRun(texture: art.stain.asset, layer: 1),
                SpriteRun(texture: art.mite.asset, layer: 2),
                SpriteRun(texture: art.herald.asset, layer: 3),
                SpriteRun(texture: .whiteTexture, layer: 3.5),
                SpriteRun(texture: art.shot.asset, layer: 4),
                SpriteRun(texture: art.ember.asset, layer: 5)
            ]
        }
        for index in runs.indices {
            runs[index].quads.removeAll(keepingCapacity: true)
        }
    }

    func createGround(in world: World) {
        for row in -5...5 {
            for column in -9...9 {
                world.spawn("Salt flat") {
                    Transform(position: [Float(column * 256), Float(row * 256), 0])
                    Sprite(texture: art.ground, size: Size(width: 256, height: 256))
                }
            }
        }
        for sign: Float in [-1, 1] {
            world.spawn("Arena edge") {
                Transform(position: [sign * Encounter.half.x, 0, 0.1])
                Sprite(tintColor: aqua, size: Size(width: 3, height: 2700))
            }
            world.spawn("Arena edge") {
                Transform(position: [0, sign * Encounter.half.y, 0.1])
                Sprite(tintColor: aqua, size: Size(width: 4800, height: 3))
            }
        }
    }

    func focus(_ session: Session) {
        let game = session.run
        let view = session.view
        screenScale = min(1.5, min(view.x / 1040, view.y / 560))
        let fit = min(view.x / 4930, (view.y - screenScale * 226) / 2760)
        zoom = session.overview ? max(0.1, fit) : max(0.1, view.y / 360)
        center = session.overview ? Point2(0, 56 * screenScale / zoom) : game.player
        if session.options.shake {
            let time = Float(game.tick)
            let magnitude = game.effects.kick * game.effects.kick * 6
            let offset = Point2(Foundation.sin(time * 2.4), Foundation.cos(time * 1.7))
            center += offset * magnitude
        }
    }

    func compose(_ session: Session, live: Int, inView: Int) {
        items.removeAll(keepingCapacity: true)
        let game = session.run
        let half = session.view / (2 * zoom) + Point2(repeating: 22)
        func visible(_ point: Point2) -> Bool {
            let delta = point - center
            return abs(delta.x) < half.x && abs(delta.y) < half.y
        }
        var hostile = 0
        for shot in game.shots {
            if shot.hostile { hostile += 1 }
            guard visible(shot.point) else { continue }
            if shot.hostile {
                effect(.ember, art.ember, shot.point, 5, 7)
            } else {
                effect(.shard, art.shot, shot.point, 4, 5)
            }
        }
        for (index, drop) in game.effects.particles.enumerated() where visible(drop.point) {
            if drop.stain {
                effect(.stain, art.stain, drop.point, 1, 16, Color.fromHex(0xb10e38).opacity(min(0.88, Float(drop.life) / 100)))
            } else {
                let color = index % 3 == 0 ? 0xff8457 : 0xf02648
                effect(.spray, nil, drop.point, 3.5, Float(drop.life) * 0.22, .fromHex(color))
            }
        }
        let pulse = Foundation.sin(Float(game.tick) * 0.105)
        let kitSize: Float = session.overview ? 13 / zoom : 17 + pulse
        for kit in game.medkits where visible(kit.point) {
            square(art.marker, kit.point, 5.4, kitSize * (1.45 + pulse * 0.1), .fromHex(0x66ff87).opacity(0.65))
            square(art.medkit, kit.point, 5.5, kitSize, .white)
        }
        let size: Float = session.overview ? 20 / zoom : 25
        if session.overview || game.recovery > 35 {
            square(art.marker, game.player, 6, size * 1.75, game.recovery > 35 ? coral : aqua)
        }
        square(art.keeper, game.player, 7, size, game.recovery > 35 ? coral : .white)
        if session.options.profile {
            session.frame.observe(game, live: live, inView: inView, hostile: hostile)
        }
        hud(session, live: live, inView: inView, hostile: hostile)
    }

    private func effect(_ group: Layer, _ texture: AssetHandle<Texture2D>?, _ point: Point2, _ layer: Float, _ size: Float, _ color: Color = .white) {
        if runs.isEmpty {
            square(texture, point, layer, size, color)
        } else {
            runs[group.rawValue].quads.append(.init(x: point.x, y: point.y, width: size, height: size, tint: color))
        }
    }

    private func square(_ texture: AssetHandle<Texture2D>?, _ point: Point2, _ layer: Float, _ size: Float, _ color: Color = .white) {
        add(texture, point, layer, Point2(repeating: size), color)
    }

    private func add(_ texture: AssetHandle<Texture2D>?, _ point: Point2, _ layer: Float, _ size: Point2, _ color: Color) {
        items.append(Item(
            transform: Transform(position: [point.x, point.y, layer]),
            sprite: Sprite(texture: texture, tintColor: color, size: Size(width: size.x, height: size.y))
        ))
    }

    private func hud(_ session: Session, live: Int, inView: Int, hostile: Int) {
        let game = session.run
        let unit = screenScale / zoom
        let width = session.view.x / screenScale
        let height = session.view.y / screenScale
        let corner = center + Point2(-width, height) * (unit / 2)
        func panel(_ x: Float, _ y: Float, _ w: Float, _ h: Float, _ color: Color, _ layer: Float = 8) {
            add(nil, corner + Point2(x + w / 2, -y - h / 2) * unit, layer, Point2(w, h) * unit, color)
        }
        func label(_ text: String, _ x: Float, _ y: Float, _ color: Color, _ scale: Float = 2) {
            var p = corner + Point2(x + scale * 3.5, -y - scale * 4.5) * unit
            for key in text {
                if let texture = font.slices[key] {
                    add(texture, p, 10, Point2(7, 9) * (scale * unit), color)
                }
                p.x += scale * 6 * unit
            }
        }
        let seconds = game.tick / 60
        let time = String(format: "%02d:%02d", seconds / 60, seconds % 60)
        let fps = session.frameMS > 0 ? 1000 / session.frameMS : 0
        panel(14, 14, 260, 74, ink)
        panel(14, 14, 4, 74, coral, 9)
        label("HP", 30, 25, coral)
        for index in 0..<Encounter.maxHealth {
            panel(68 + Float(index) * 24, 27, 21, 12, index < game.health ? coral : .fromHex(0x502239), 9)
        }
        label(time, 30, 56, .white)
        label("KILLS \(game.kills)", 105, 56, gold)
        let right = width - 318
        panel(right, 14, 304, 143, ink)
        panel(right, 14, 4, 143, aqua, 9)
        label(String(format: "%.1f FPS  %.1f MS", fps, session.frameMS), right + 14, 25, aqua)
        label("LIVE \(live)", right + 14, 52, .white)
        label("IN VIEW \(inView)", right + 14, 76, .white)
        label("SHARDS \(game.shots.count - hostile)", right + 14, 100, aqua)
        label("RINGS \(hostile)", right + 14, 124, gold)
        label("FX \(game.effects.particles.count)", right + 185, 124, coral)
        let help = session.options.profile ? "PROFILE  \(game.tick)/\(FrameMeter.totalTicks)" : "WASD MOVE   TAB VIEW   P PAUSE   R RESET"
        let helpWidth = Float(help.count * 12 + 24)
        panel(14, height - 46, helpWidth, 32, ink)
        label(help, 26, height - 39, .white)
        if game.paused || game.health == 0 {
            let lost = game.health == 0
            let title = lost ? "BEACON LOST" : "PAUSED"
            let hint = lost ? "R TO RESTART" : "P TO RESUME"
            panel(width / 2 - 222, height / 2 - 90, 444, 180, ink)
            label(title, width / 2 - Float(title.count * 15), height / 2 - 62, lost ? coral : aqua, 5)
            label("\(time)   KILLS \(game.kills)", width / 2 - 125, height / 2, .white)
            label(hint, width / 2 - Float(hint.count * 6), height / 2 + 42, gold)
        }
    }
}
