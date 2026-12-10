@_spi(AdaEngine) import AdaEngine
@_spi(Internal) @testable import AdaRender
import AdaScriptCompilerCore
import AdaScripting
@_spi(Internal) @testable import AdaUI
import Foundation
import Math
import Testing

@testable import AdaEditor

@MainActor
@Suite("Editor agent game UI skills", .serialized)
struct EditorAgentGameUISkillTests {
    private static let skillIDs = ["ada-game-ui", "ada-game-ui-hud", "ada-game-ui-recipes"]
    private static let families = [
        "shooter", "action-rpg", "platform-arcade", "strategy", "racing-sports",
        "puzzle-card-board", "life-sim-survival", "narrative", "horror",
    ]

    private func bundledSkills() -> [EditorAgentSkill] {
        EditorAgentSkillStore.discoverSkills(
            projectURL: URL(fileURLWithPath: "/tmp/NoGameUIProjectSkills", isDirectory: true),
            directories: []
        )
    }

    private func instructions(_ id: String) throws -> String {
        try #require(bundledSkills().first { $0.id == id }, "missing \(id)").instructions
    }

    @Test("The three game UI skills are listed and readable by agent tools")
    func skillsAreReadable() throws {
        for id in Self.skillIDs {
            let result = try EditorAgentKnowledge.query(name: "editor.skills.read", arguments: ["id": .string(id)])
            let text = String(describing: result)
            #expect(text.contains(id), "\(id) is not readable")
        }
        let listed = Set(bundledSkills().map(\.id))
        #expect(listed.isSuperset(of: Self.skillIDs))
    }

    @Test("Every library genre belongs to exactly one HUD family")
    func genresHaveOneFamily() throws {
        let hud = try instructions("ada-game-ui-hud").replacingOccurrences(of: "\r\n", with: "\n")
        let section = try #require(hud.components(separatedBy: "\n## Genre map\n").dropFirst().first)
        let body = try #require(section.components(separatedBy: "\n## ").first)
        var mapped: [String] = []
        var families: [String] = []
        for line in body.split(separator: "\n") where line.hasPrefix("- ") {
            let parts = line.dropFirst(2).split(separator: ":", maxSplits: 1)
            let family = try #require(parts.first)
            families.append(String(family))
            let genres = try #require(parts.dropFirst().first)
            mapped += genres.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
        }
        #expect(families == Self.families)

        let library = bundledSkills().map(\.id)
            .filter { $0.hasPrefix("ada-genre-") }
            .map { String($0.dropFirst("ada-genre-".count)) }
        #expect(library.count == 69)
        #expect(mapped.sorted() == library.sorted())
        for family in Self.families {
            #expect(hud.contains("| \(family) |"), "no baseline row for \(family)")
        }
    }

    @Test("Game workflows send HUD and menu work to the game UI skill")
    func workflowsRouteToGameUI() throws {
        for id in ["ada-game-builder", "ada-autonomous-studio"] {
            let text = try instructions(id)
            #expect(text.contains("`ada-game-ui`"), "\(id) does not name ada-game-ui")
            #expect(!text.contains("`ada-ui-forms` (HUD)"), "\(id) still sends the HUD to the chat form skill")
            #expect(!text.contains("| HUD, menus, forms |"), "\(id) still groups the HUD with chat forms")
        }
        #expect(try !instructions("ada-game-builder").contains("controls where the player needs them"))
    }

    // MARK: - Recipes

    /// Fenced blocks open with "```<language> <file name>"; the file name is the block's key.
    private func recipeBlocks() throws -> [String: String] {
        let text = try instructions("ada-game-ui-recipes").replacingOccurrences(of: "\r\n", with: "\n")
        var blocks: [String: String] = [:]
        var name: String?
        var lines: [String] = []
        for line in text.split(separator: "\n", omittingEmptySubsequences: false) {
            if let current = name {
                if line == "```" {
                    blocks[current] = lines.joined(separator: "\n")
                    name = nil
                    lines = []
                } else {
                    lines.append(String(line))
                }
            } else if line.hasPrefix("```"), let file = line.dropFirst(3).split(separator: " ").dropFirst().first {
                name = String(file)
            }
        }
        return blocks
    }

    private func recipe(_ blocks: [String: String], _ name: String) throws -> String {
        try #require(blocks[name], "recipe block \(name) is missing")
    }

    private func png(_ source: String) throws -> Data {
        let sprite = try AdaScriptSpriteGenerator.generate(source: source)
        return try PNGWriter().encode(width: sprite.canvas.width, height: sprite.canvas.height, rgba: sprite.canvas.rgba())
    }

    private func make(
        _ name: String,
        components: [String],
        assets: [String: Data] = [:],
        blocks: [String: String]? = nil
    ) async throws -> RecipeGame {
        try await RecipeGame(name: name, components: components, assets: assets, blocks: try blocks ?? recipeBlocks())
    }

    @Test("Resource bar: the fill width follows the value and is clamped")
    func resourceBarFollowsValue() async throws {
        let game = try await make("ResourceBar", components: ["Vitals"])
        await game.set("Vitals", ["health": .double(100), "maxHealth": .double(100)])
        #expect(try game.node("health-fill").frame.width == 200)
        let bar = try game.node("health-bar").absoluteFrame
        #expect(bar.minX < 64 && bar.minY < 36, "the bar sits in the top-left corner")
        await game.set("Vitals", ["health": .double(25), "maxHealth": .double(100)])
        #expect(try game.node("health-fill").frame.width == 50)
        let track = try game.node("health-track").absoluteFrame
        let fill = try game.node("health-fill").absoluteFrame
        #expect(abs(fill.minX - track.minX) < 0.5 && fill.maxX < track.maxX, "the fill shrinks toward the left edge of the track")
        await game.set("Vitals", ["health": .double(-10), "maxHealth": .double(100)])
        #expect(try game.node("health-fill").frame.width == 0)
        await game.set("Vitals", ["health": .double(500), "maxHealth": .double(100)])
        #expect(try game.node("health-fill").frame.width == 200)
        #expect(game.diagnostics.isEmpty, Comment(rawValue: game.diagnostics))
    }

    @Test("Icon counter: the count follows the value and the icon resolves")
    func iconCounterFollowsValue() async throws {
        let blocks = try recipeBlocks()
        let game = try await make(
            "IconCounter", components: ["Wallet"], assets: ["UI/coin.png": try png(try recipe(blocks, "coin.sprite.ada"))], blocks: blocks
        )
        await game.set("Wallet", ["coins": .int(7)])
        #expect(game.texts.contains("7"))
        await game.set("Wallet", ["coins": .int(42)])
        #expect(game.texts.contains("42"))
        _ = try game.node("coin-icon")
        #expect(game.diagnostics.isEmpty, Comment(rawValue: game.diagnostics))
    }

    @Test("Textured panel and button: the sprites generate and the scene loads them with cap insets")
    func texturedPanelAndButton() async throws {
        let blocks = try recipeBlocks()
        var assets = ["UI/panel.png": try png(try recipe(blocks, "panel.sprite.ada"))]
        let button = try recipe(blocks, "button.sprite.ada")
        for (state, suffix) in ["normal", "hover", "pressed", "disabled"].enumerated() {
            #expect(button.contains("var state = 0;"))
            assets["UI/button-\(suffix).png"] = try png(button.replacingOccurrences(of: "var state = 0;", with: "var state = \(state);"))
        }
        #expect(Set(assets.values).count == assets.count, "each button state needs its own image")
        let game = try await make("TexturedMenu", components: [], assets: assets, blocks: blocks)
        await game.step()
        _ = try game.node("menu-panel")
        let resume = try game.node("resume-button")
        #expect(resume.frame.width > 0 && resume.isInteractable)
        let document = try UISceneDocument.decode(try recipe(blocks, "TexturedMenu.ui"))
        let json = String(describing: document.root)
        #expect(json.contains("textureButtonStyle") && json.contains("capLeading"))
        #expect(game.diagnostics.isEmpty, Comment(rawValue: game.diagnostics))
    }

    @Test("Button sounds: pointer entry and activation start their own sounds")
    func buttonSounds() async throws {
        let blocks = try recipeBlocks()
        for name in ["hover.sound.ada", "press.sound.ada"] {
            let report = AudioAnalyzer.analyze(try AdaScriptSoundGenerator.generate(source: try recipe(blocks, name)))
            #expect(report.clippedSamples == 0 && report.leadingSilence < 0.01 && report.duration < 0.5, "\(name)")
        }
        let game = try await make("ButtonSounds", components: [])
        let hover = game.spawnSound(cue: "hover")
        let press = game.spawnSound(cue: "press")
        await game.step()
        #expect(game.isPlaying(hover) == false && game.isPlaying(press) == false)

        game.pointerEnter("menu-button")
        await game.step()
        await game.step()
        #expect(game.isPlaying(hover) && !game.isPlaying(press))

        game.tap("menu-button")
        await game.step()
        await game.step()
        #expect(game.isPlaying(press))
        #expect(game.diagnostics.isEmpty, Comment(rawValue: game.diagnostics))
    }

    @Test("Marker minimap: a marker follows its position and stays inside the map")
    func markerMinimap() async throws {
        let game = try await make("Minimap", components: ["Radar"])
        await game.set("Radar", ["playerX": .double(0), "playerY": .double(0), "targetX": .double(10), "targetY": .double(0), "range": .double(50)])
        let map = try game.node("minimap")
        let near = try game.node("target-marker")
        await game.set("Radar", ["playerX": .double(0), "playerY": .double(0), "targetX": .double(40), "targetY": .double(0), "range": .double(50)])
        let farther = try game.node("target-marker")
        #expect(farther.absoluteFrame.midX > near.absoluteFrame.midX)
        await game.set("Radar", ["playerX": .double(0), "playerY": .double(0), "targetX": .double(900), "targetY": .double(-900), "range": .double(50)])
        let clamped = try game.node("target-marker")
        #expect(clamped.absoluteFrame.maxX <= map.absoluteFrame.maxX + 0.5)
        #expect(clamped.absoluteFrame.minY >= map.absoluteFrame.minY - 0.5)
        await game.set("Radar", ["playerX": .double(0), "playerY": .double(0), "targetX": .double(-900), "targetY": .double(900), "range": .double(50)])
        let opposite = try game.node("target-marker")
        #expect(opposite.absoluteFrame.minX >= map.absoluteFrame.minX - 0.5)
        #expect(opposite.absoluteFrame.maxY <= map.absoluteFrame.maxY + 0.5)
        #expect(game.diagnostics.isEmpty, Comment(rawValue: game.diagnostics))
    }

    @Test("A missing interface image fails the load, so the passing runs above prove the images load")
    func missingImageIsReported() async throws {
        let blocks = try recipeBlocks()
        let button = try recipe(blocks, "button.sprite.ada")
        var assets: [String: Data] = [:]
        for (state, suffix) in ["normal", "hover", "pressed", "disabled"].enumerated() {
            assets["UI/button-\(suffix).png"] = try png(button.replacingOccurrences(of: "var state = 0;", with: "var state = \(state);"))
        }
        await #expect(throws: (any Error).self, "a scene with a missing panel image must fail to load") {
            _ = try await self.make("TexturedMenu", components: [], assets: assets, blocks: blocks)
        }
    }

    @Test("The game UI skills and both workflows contain no on-screen control hint text")
    func noControlHintsAnywhere() throws {
        let ids = Self.skillIDs + ["ada-game-builder", "ada-autonomous-studio"]
        let hints = ["press e ", "press space", "press any key", "wasd", "arrow keys", "tap to ", "click to "]
        for id in ids {
            let text = try instructions(id).lowercased()
            for hint in hints { #expect(!text.contains(hint), "\(id) contains the hint text \"\(hint)\"") }
        }
    }

    @Test("Screen corners: groups placed with relativePosition stay in their own corners and never overlap")
    func groupsStayInTheirCorners() async throws {
        var blocks = try recipeBlocks()
        blocks["Corners.ada"] = "@component(id: \"recipe.corners\")\nstruct CornersMarker {\n    @export var unused = 0;\n}\n"
        blocks["Corners.bindings.json"] = "{}"
        let game = try await make("Corners", components: [], blocks: blocks)
        await game.step()
        let screen = try game.node("hud-root").absoluteFrame
        let topLeft = try game.node("top-left-group").absoluteFrame
        let topRight = try game.node("top-right-group").absoluteFrame
        let bottomLeft = try game.node("bottom-left-group").absoluteFrame
        #expect(screen.width == 640 && screen.height == 360)
        #expect(topLeft.minX < screen.width * 0.1 && topLeft.minY < screen.height * 0.1)
        #expect(topRight.maxX > screen.width * 0.9 && topRight.minY < screen.height * 0.1)
        #expect(bottomLeft.minX < screen.width * 0.1 && bottomLeft.maxY > screen.height * 0.9)
        #expect(!topLeft.intersects(topRight) && !topLeft.intersects(bottomLeft) && !topRight.intersects(bottomLeft))
        #expect(game.diagnostics.isEmpty, Comment(rawValue: game.diagnostics))
    }

    @Test("Damage flash: the overlay appears on damage and disappears after its time")
    func damageFlash() async throws {
        let game = try await make("DamageFlash", components: ["Health"])
        await game.set("Health", ["current": .double(100)])
        await game.step()
        #expect(game.maybeNode("damage-flash") == nil)
        await game.set("Health", ["current": .double(80)])
        #expect(game.maybeNode("damage-flash") != nil)
        for _ in 0..<5 { await game.step() }
        #expect(game.maybeNode("damage-flash") == nil)
        #expect(game.diagnostics.isEmpty, Comment(rawValue: game.diagnostics))
    }
}

/// Mounts one recipe through the same path Studio uses for Play: scriptable registration, a script plugin and a UI component.
@MainActor
private final class RecipeGame {
    struct Wiring: Decodable {
        var scriptBindings: [String: UIScriptFieldBinding]
        var scriptActions: [String: UIScriptActionBinding]

        private enum CodingKeys: String, CodingKey { case scriptBindings, scriptActions }

        init(from decoder: any Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            scriptBindings = try container.decodeIfPresent([String: UIScriptFieldBinding].self, forKey: .scriptBindings) ?? [:]
            scriptActions = try container.decodeIfPresent([String: UIScriptActionBinding].self, forKey: .scriptActions) ?? [:]
        }
    }

    let root: URL
    let world: World
    let entity: Entity
    let component: UIComponent
    let view: UIContainerView<AnyView>
    private var app: AppWorlds

    init(name: String, components: [String], assets: [String: Data], blocks: [String: String]) async throws {
        if unsafe RenderEngine.shared == nil {
            unsafe RenderEngine.configurations.preferredBackend = .headless
            try RenderEngine.setupRenderEngine()
        }
        EditorComponentRegistry.registerBuiltIns()
        root = FileManager.default.temporaryDirectory.appendingPathComponent("GameUIRecipe-\(name)-\(UUID().uuidString)", isDirectory: true)
        let assetsRoot = root.appendingPathComponent("Assets", isDirectory: true)
        try FileManager.default.createDirectory(at: assetsRoot.appendingPathComponent("UI"), withIntermediateDirectories: true)
        let uiText = try #require(blocks["\(name).ui"], "missing \(name).ui")
        try uiText.write(to: assetsRoot.appendingPathComponent("UI/\(name).ui"), atomically: true, encoding: .utf8)
        for (path, data) in assets { try data.write(to: assetsRoot.appendingPathComponent(path)) }

        let script = try #require(blocks["\(name).ada"], "missing \(name).ada")
        var project = ProjectSystem.defaultProject(projectName: name, buildSystem: .adaScript)
        project.runtime.moduleName = "GameUIRecipe\(name)"
        let result = try EditorScriptableObjectCatalogLoader.makeResult(project: project, sources: [AdaScriptSource(path: "\(name).ada", source: script)])
        let wiring = try JSONDecoder().decode(Wiring.self, from: Data(try #require(blocks["\(name).bindings.json"], "missing bindings").utf8))

        world = World(name: "GameUIRecipe-\(name)")
        let app = AppWorlds(main: world)
        InputPlugin(actions: []).setup(in: app)
        ScriptableObjectPlugin().setup(in: app)
        try result.playRuntime.registerScriptableObjects()
        let plugin = try #require(try result.playRuntime.makeScriptPlugin())
        plugin.setup(in: app)
        #expect(plugin.diagnostics.isEmpty, Comment(rawValue: plugin.diagnostics.joined(separator: "; ")))
        self.app = app

        let identifiers = Set(wiring.scriptBindings.values.map(\.script) + wiring.scriptActions.values.map(\.script))
        let scripts = ContiguousArray(try identifiers.sorted().map { try ScriptableObjectRegistry.make(named: $0) })
        let ui = UIComponent(source: .init(path: "@res://UI/\(name).ui", scriptBindings: wiring.scriptBindings, scriptActions: wiring.scriptActions))
        let spawned = world.spawn { ScriptableComponents(scripts: scripts); ui }
        component = ui
        entity = spawned
        for type in components { #expect(world.insertDynamicComponent(named: type, into: spawned.id), "no component \(type)") }
        await world.runScheduler(.update, deltaTime: 0.1)
        let resolved = try ui.resolveView(runtime: UIComponentRuntime(resourceRoot: assetsRoot))
        view = try #require(resolved as? UIContainerView<AnyView>)
        view.frame = Rect(x: 0, y: 0, width: 640, height: 360)
        view.layoutSubviews()
    }

    deinit { try? FileManager.default.removeItem(at: root) }

    var diagnostics: String { (component.scriptBindingContext?.diagnostics ?? []).map(\.message).joined(separator: "\n") }

    var texts: [String] { collectTexts(view.viewTree.rootNode) }

    private func collectTexts(_ node: ViewNode) -> [String] {
        ((node.content as? Text).map { [$0.plainText] } ?? []) + node.transientEnvironmentChildren.flatMap { collectTexts($0) }
    }

    /// Runs one script tick, then lays the view out until the asynchronous UI update has landed.
    func step() async {
        await world.runScheduler(.update, deltaTime: 0.1)
        await settle()
    }

    func settle() async {
        for _ in 0..<10 {
            try? await Task.sleep(for: .milliseconds(20))
            view.layoutSubviews()
        }
    }

    func set(_ type: String, _ fields: [String: ReflectedFieldValue]) async {
        #expect(world.insertDynamicComponent(named: type, fields: fields, into: entity.id), "cannot set \(type)")
        // The view reads script values one tick behind the script, so a value needs two ticks to show.
        await step()
        await step()
    }

    private func flatten(_ nodes: [UINodeSnapshot]) -> [UINodeSnapshot] { nodes.flatMap { [$0] + flatten($0.children) } }

    func maybeNode(_ id: String) -> UINodeSnapshot? { flatten(view.uiTreeRoots()).first { $0.sceneNodeID == id } }

    func node(_ id: String) throws -> UINodeSnapshot { try #require(maybeNode(id), "no UI node \(id)") }

    func spawnSound(cue: String) -> Entity {
        let sound = world.spawn { AudioSource(source: "@res://Audio/\(cue).wav") }
        #expect(world.insertDynamicComponent(named: "UiSound", fields: ["cue": .string(cue)], into: sound.id))
        return sound
    }

    func isPlaying(_ sound: Entity) -> Bool { world.get(AudioSource.self, from: sound.id)?.play ?? false }

    func pointerEnter(_ id: String) {
        guard let node = maybeNode(id) else {
            return
        }
        let point = Point(node.absoluteFrame.midX, node.absoluteFrame.midY)
        view.onMouseEvent(MouseEvent(window: .empty, button: .none, mousePosition: point, phase: .changed, modifierKeys: [], time: 0.1))
    }

    func tap(_ id: String) {
        guard let node = maybeNode(id) else {
            return
        }
        _ = try? view.uiTapNode(matching: .runtimeID(node.runtimeId))
    }
}
