import AdaAssets
import AdaEngine
@_spi(Internal) import AdaInput
import AdaScriptCompilerCore
import Foundation

/// Bounded agent keyboard input targets the game world, independently of AdaUI
/// viewport focus. Ordinary browser keyboard events retain normal focus routing.
@MainActor
final class PlayerGameInput {
    static let captureLabel = "Playground test"
    weak var app: AppWorlds?
    private var tick: Int?
    private var renderedTick: Int?

    func prepareRenderedTick() -> @MainActor @Sendable () -> Void {
        let frameTick = tick
        return { [weak self] in self?.renderedTick = frameTick }
    }

    func captureFrame(at requestedTick: Int?) async throws -> String {
        guard let source = SceneViewFrameRegistry.latest(label: Self.captureLabel) else {
            throw AdaWebPlayerProjectError.invalid("The game view is unavailable for capture")
        }
        if let requestedTick {
            guard requestedTick == tick else {
                throw AdaWebPlayerProjectError.invalid("The requested capture tick is not the current game tick")
            }
            let deadline = ContinuousClock.now + .seconds(5)
            while renderedTick != requestedTick {
                guard ContinuousClock.now < deadline, source.isAlive else {
                    throw AdaWebPlayerProjectError.invalid("The game did not present a completed frame for this tick")
                }
                try await Task.sleep(for: .milliseconds(8))
            }
        }
        let frame = try await source.captureFrame(after: 0, maxDimension: 640)
        if let requestedTick, renderedTick != requestedTick {
            throw AdaWebPlayerProjectError.invalid("The completed game frame belongs to a different tick")
        }
        let image = frame.image
        var pixels = Array(image.data)
        guard pixels.count == image.width * image.height * 4 else {
            throw SceneViewFrameCaptureError.frameUnreadable
        }
        switch image.format {
        case .rgba8: break
        case .bgra8, .bgra8_sRGB:
            for offset in stride(from: 0, to: pixels.count, by: 4) {
                pixels.swapAt(offset, offset + 2)
            }
        default: throw SceneViewFrameCaptureError.frameUnreadable
        }
        let png = try PNGWriter().encode(width: image.width, height: image.height, rgba: pixels)
        return "data:image/png;base64," + png.base64EncodedString()
    }

    func prepareFixedTicks() {
        guard let app else {
            return
        }
        tick = -1
        app.setPlaytestSimulation(paused: true, speed: 1)
        app.onPlaytestSimulationMeasured = { [weak self] _ in
            guard let self, let tick = self.tick else {
                return
            }
            self.tick = tick + 1
        }
        // Run startup once before exposing tick zero to the scenario.
        app.requestPlaytestSimulationStep()
    }

    func advance(count: Int) async throws -> Int {
        guard let app, let tick, tick >= 0, (1...60).contains(count) else {
            throw AdaWebPlayerProjectError.invalid("Fixed game ticks are unavailable")
        }
        let target = tick + count
        try await app.withWorldAccess {
            for _ in 0..<count { app.requestPlaytestSimulationStep() }
        }
        let clock = ContinuousClock()
        let deadline = clock.now + .seconds(12)
        while let current = self.tick, current < target {
            guard clock.now < deadline else { throw AdaWebPlayerProjectError.invalid("Game tick did not complete before the deadline") }
            try await Task.sleep(for: .milliseconds(5))
        }
        return try await app.withWorldAccess {
            guard self.tick == target else { throw AdaWebPlayerProjectError.invalid("Unexpected completed tick") }
            return target
        }
    }

    func send(key: String, down: Bool) throws {
        guard !PlayerBrowserSession.editMode, let world = app?.main, world.getResource(Input.self) != nil else {
            throw AdaWebPlayerProjectError.invalid("Start Play before sending gameplay input")
        }
        let named: [String: KeyCode] = [
            "Space": .space, "Enter": .enter, "Escape": .escape,
            "ArrowLeft": .arrowLeft, "ArrowRight": .arrowRight, "ArrowUp": .arrowUp, "ArrowDown": .arrowDown
        ]
        let code: KeyCode?
        if let known = named[key] {
            code = known
        } else if key.utf8.count == 1, key.range(of: "^[a-zA-Z0-9]$", options: .regularExpression) != nil {
            code = KeyCode(rawValue: key.lowercased())
        } else {
            code = nil
        }
        guard let code else { throw AdaWebPlayerProjectError.invalid("Unsupported gameplay key") }
        world.getRefResource(Input.self).wrappedValue.receiveEvent(KeyEvent(
            window: RID(),
            keyCode: code,
            modifiers: [],
            status: down ? .down : .up,
            time: Float(Time.absolute),
            isRepeated: false
        ))
    }

    func sendBetweenUpdates(key: String, down: Bool) async throws {
        guard let app else { throw AdaWebPlayerProjectError.invalid("The game world is unavailable") }
        try await app.withWorldAccess { try send(key: key, down: down) }
    }

    func snapshot(entities: [String], components: [String]) async throws -> [String: Any] {
        guard let app, !PlayerBrowserSession.editMode else {
            throw AdaWebPlayerProjectError.invalid("The game world is unavailable")
        }
        return try await app.withWorldAccess {
            let world = app.main
            let live = world.getEntities().sorted { $0.id < $1.id }
            let wanted = Set(components)
            var ambiguous: [String] = []
            var chosenIDs: Set<Int> = []
            for target in Set(entities).sorted() {
                let matches = Array(live.lazy.filter { $0.name == target || String($0.id) == target }.prefix(2))
                if matches.count > 1 { ambiguous.append(target) } else if let match = matches.first { chosenIDs.insert(match.id) }
            }
            let chosen = entities.isEmpty ? Array(live.prefix(25)) : live.filter { chosenIDs.contains($0.id) }
            let snapshots = chosen.map { entity in
                var fields: [String: [String: Any]] = [:]
                var aliases: [String: [String]] = [:]
                let entries: [(typeName: String, component: any Component)] = world.getComponents(for: entity.id)
                for entry in entries {
                    let runtime = entry.component as? RuntimeComponentPayload
                    let schema = runtime.flatMap { world.runtimeComponentDescriptor(id: $0.componentID) }
                    let name = schema?.stableID ?? entry.typeName
                    let names = schema.map { [$0.name] + $0.aliases } ?? [String(name.split(separator: ".").last ?? "")]
                    guard wanted.isEmpty || wanted.contains(name) || !wanted.isDisjoint(with: names) else { continue }
                    aliases[name] = names
                    if let runtime, let schema {
                        fields[name] = schema.fields.reduce(into: [:]) { result, field in
                            if let value = field.read(runtime) { result[field.key] = Self.json(value) }
                        }
                    } else {
                        fields[name] = ComponentReflectionRegistry.descriptor(named: name)?.readPayload(from: entry.component).mapValues(Self.json) ?? [:]
                    }
                }
                return ["id": String(entity.id), "name": entity.name, "active": entity.isActive, "componentFields": fields, "aliases": aliases] as [String: Any]
            }
            var result: [String: Any] = ["entityCount": live.count, "ambiguous": ambiguous.sorted(), "entities": snapshots]
            if let tick { result["tick"] = tick }
            return result
        }
    }

    private static func json(_ field: ReflectedFieldValue) -> Any {
        switch field {
        case .null: NSNull()
        case let .bool(value): value
        case let .int(value):
            (-9_007_199_254_740_991...9_007_199_254_740_991).contains(Int64(value))
                ? value as Any : unavailable("Integer is outside the browser's exact range.")
        case let .double(value):
            value.isFinite ? value as Any : unavailable("Number is not finite.")
        case let .string(value):
            value.utf8.count <= 512 ? value as Any : unavailable("Text exceeds the snapshot limit.")
        case let .array(values):
            values.count <= 64 ? values.map(json) as Any : unavailable("Array exceeds the snapshot limit.")
        case let .object(values):
            values.count <= 64 ? values.mapValues(json) as Any : unavailable("Object exceeds the snapshot limit.")
        }
    }

    private static func unavailable(_ reason: String) -> [String: String] {
        ["$adaTestUnavailable": reason]
    }
}
