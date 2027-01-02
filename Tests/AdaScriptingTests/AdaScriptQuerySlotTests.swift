import AdaApp
@_spi(Scripting) import AdaECS
import AdaScripting
import Testing

@MainActor
@Suite("AdaScript numeric query loops", .serialized)
struct AdaScriptQuerySlotTests {
    private func register() {
        SlotSample.registerComponent()
        SlotCoefficients.registerComponent()
        SlotExcluded.registerComponent()
    }

    private func module(body: String, query: String = "SlotSample, SlotCoefficients", setup: String = "") -> String {
        """
        @system(id: "slots.scale")
        @access(read: [SlotCoefficients], write: [SlotSample])
        class Scale {
            @query(\(query)) var data;
            func update(context) {
                \(setup)
                for (var entry in data) {
                    \(body)
                }
            }
        }
        """
    }

    @Test("Apply field expressions in source order across multiple chunks and filtered archetypes")
    func orderedAssignments() async throws {
        register()
        let source = module(
            body: """
            entry.p.size += entry.f.shift;
            entry.p.total = entry.p.size * entry.f.factor;
            entry.p.size -= entry.p.total;
            """,
            query: "SlotSample as p, SlotCoefficients as f, without: SlotExcluded"
        )
        let plugin = try AdaScriptPlugin(source: source, name: "Slots")
        let world = World()
        let rows = (0..<1200).map { i in
            world.spawn { SlotSample(size: Float(i)); SlotCoefficients() }
        }
        rows[3].isActive = false
        let excluded = world.spawn { SlotSample(); SlotCoefficients(); SlotExcluded() }
        let missing = world.spawn { SlotSample() }
        let app = AppWorlds(main: world)
        plugin.setup(in: app)
        await world.runScheduler(.update)
        #expect(plugin.diagnostics.isEmpty)
        for (i, row) in rows.enumerated() {
            let value = try #require(world.get(SlotSample.self, from: row.id))
            let shifted = Float(i) + 2
            #expect(value.size == (i == 3 ? 3 : -shifted))
            #expect(value.total == (i == 3 ? 0 : 2 * shifted))
        }
        #expect(world.get(SlotSample.self, from: excluded.id)?.size == 1)
        #expect(world.get(SlotSample.self, from: missing.id)?.size == 1)
        world.insert(SlotCoefficients(), for: missing.id)
        rows[3].isActive = true
        await world.runScheduler(.update)
        #expect(world.get(SlotSample.self, from: rows[3].id)?.size == -5)
        #expect(world.get(SlotSample.self, from: missing.id)?.size == -3)
    }

    @Test("Local views are row scoped and reload replaces the operation for the same query")
    func reloadProgram() async throws {
        register()
        let first = module(body: """
            var target = entry.slotSample;
            var input = entry.slotCoefficients;
            target.size += input.shift;
            target.total = target.size;
            """)
        let plugin = try AdaScriptPlugin(source: first, name: "SlotsReload")
        let world = World()
        let app = AppWorlds(main: world)
        let entity = world.spawn { SlotSample(); SlotCoefficients() }
        plugin.setup(in: app)
        await world.runScheduler(.update)
        #expect(world.get(SlotSample.self, from: entity.id)?.size == 3)
        #expect(world.get(SlotSample.self, from: entity.id)?.total == 3)
        let second = module(body: "entry.slotSample.total *= entry.slotCoefficients.factor;")
        try await plugin.reload(sources: [.init(path: "Main.ada", source: second)], in: app)
        await world.runScheduler(.update)
        #expect(plugin.diagnostics.isEmpty)
        #expect(world.get(SlotSample.self, from: entity.id)?.size == 3)
        #expect(world.get(SlotSample.self, from: entity.id)?.total == 6)
    }

    @Test("Unsupported statements run exactly once and keep script control flow")
    func nonScalarFallback() async throws {
        register()
        let plugin = try AdaScriptPlugin(source: module(body: """
            entry.slotSample.size += entry.slotCoefficients.shift;
            if (entry.slotSample.size > 2.0) {
                entry.slotSample.total = entry.slotSample.size;
            }
            """), name: "SlotsFallback")
        let world = World()
        let entity = world.spawn { SlotSample(); SlotCoefficients() }
        plugin.setup(in: AppWorlds(main: world))
        await world.runScheduler(.update)
        #expect(plugin.diagnostics.isEmpty)
        #expect(world.get(SlotSample.self, from: entity.id)?.size == 3)
        #expect(world.get(SlotSample.self, from: entity.id)?.total == 3)
    }

    @Test("A community loop still charges the VM per iteration")
    func communityBudget() async throws {
        register()
        let source = module(body: "entry.slotSample.size += entry.slotCoefficients.shift;")
        let plugin = try AdaScriptPlugin(
            sources: [.init(path: "Main.ada", source: source)],
            name: "SlotsBudget",
            communityPolicy: .init(maximumCheckpoints: 3, maximumCallbackSeconds: 1)
        )
        let world = World()
        let rows = (0..<20).map { _ in world.spawn { SlotSample(); SlotCoefficients() } }
        plugin.setup(in: AppWorlds(main: world))
        await world.runScheduler(.update)
        #expect(plugin.diagnostics.contains { $0.contains("Community execution limit exceeded") })
        #expect(rows.contains { world.get(SlotSample.self, from: $0.id)?.size == 1 })
    }

    @Test("Ordinary iteration still exposes each row id and the outer traversal survives an inner break")
    func nestedIteratorIDs() async throws {
        register()
        let body = """
            var before = entry.id;
            for (var nested in data) {
                if (nested.id == before) {
                    nested.slotSample.total += 1.0;
                    break;
                }
            }
            entry.slotSample.size += entry.id;
            """
        let plugin = try AdaScriptPlugin(source: module(body: body), name: "SlotsIDs")
        let world = World()
        let rows = (0..<12).map { _ in world.spawn { SlotSample(); SlotCoefficients() } }
        rows[5].isActive = false
        plugin.setup(in: AppWorlds(main: world))
        await world.runScheduler(.update)
        #expect(plugin.diagnostics.isEmpty)
        for row in rows {
            let value = try #require(world.get(SlotSample.self, from: row.id))
            #expect(value.size == (row.isActive ? Float(row.id + 1) : 1))
            #expect(value.total == (row.isActive ? 1 : 0))
        }
    }

    @Test("A numeric condition is evaluated once per row with the same ordering as a VM branch")
    func conditionalUpdate() async throws {
        register()
        for comparison in ["<", "<=", ">", ">=", "==", "!="] {
            var results: [[Float]] = []
            for fallback in [false, true] {
                let extra = fallback ? "else { entry.slotSample.total += 0.0; }" : ""
                let source = module(body: """
                    var target = entry.slotSample;
                    if (target.size \(comparison) entry.slotCoefficients.shift) {
                        target.size += 4.0;
                        target.total = target.size;
                    } \(extra)
                    """)
                let plugin = try AdaScriptPlugin(source: source, name: "SlotsComparison")
                let world = World()
                let rows = [Float(1), 2, 3, .nan].map { number in world.spawn { SlotSample(size: 2); SlotCoefficients(shift: number) } }
                plugin.setup(in: AppWorlds(main: world))
                await world.runScheduler(.update)
                #expect(plugin.diagnostics.isEmpty)
                let totals = rows.compactMap { world.get(SlotSample.self, from: $0.id)?.total }
                #expect(totals.count == 4)
                results.append(totals)
            }
            #expect(results.first == results.last)
        }
    }

    @Test("A failing store keeps earlier updates without restarting the loop")
    func invalidValue() async throws {
        register()
        let store = "entry.slotSample.size += entry.slotCoefficients.shift;"
        for body in [store, "if (entry.slotSample.size > 0) { \(store) } else { entry.slotSample.total += 0.0; }"] {
            let plugin = try AdaScriptPlugin(source: module(body: body), name: "SlotsInvalid")
            let world = World()
            let first = world.spawn { SlotSample(); SlotCoefficients() }
            let invalid = world.spawn { SlotSample(size: .greatestFiniteMagnitude); SlotCoefficients(shift: .greatestFiniteMagnitude) }
            let last = world.spawn { SlotSample(); SlotCoefficients() }
            plugin.setup(in: AppWorlds(main: world))
            await world.runScheduler(.update)
            #expect(plugin.diagnostics.contains { $0.contains("Invalid value for 'slotSample.size'") })
            #expect(world.get(SlotSample.self, from: first.id)?.size == 3)
            #expect(world.get(SlotSample.self, from: invalid.id)?.size == .greatestFiniteMagnitude)
            #expect(world.get(SlotSample.self, from: last.id)?.size == 1)
        }
    }

    @Test("An instance override of iterate can suppress all rows")
    func iteratorOverride() async throws {
        register()
        let store = "entry.slotSample.size += entry.slotCoefficients.shift;"
        for body in [store, "if (entry.slotSample.size > 0) { \(store) } else { entry.slotSample.total += 0.0; }"] {
            let source = module(body: body, setup: #"data.bind("iterate", func(previous) { return false; });"#)
            let plugin = try AdaScriptPlugin(source: source, name: "SlotsIteratorOverride")
            let world = World()
            let entity = world.spawn { SlotSample(); SlotCoefficients() }
            plugin.setup(in: AppWorlds(main: world))
            await world.runScheduler(.update)
            #expect(plugin.diagnostics.isEmpty)
            #expect(world.get(SlotSample.self, from: entity.id)?.size == 1)
        }
    }

    @Test("A different iterator receiver bound on the closure controls which rows are returned")
    func boundIteratorReceiver() async throws {
        register()
        let store = "entry.slotSample.size += entry.slotCoefficients.shift;"
        for body in [store, "if (entry.slotSample.size > 0) { \(store) } else { entry.slotSample.total += 0.0; }"] {
            let source = """
            @system(id: "slots.rebound")
            @access(read: [SlotCoefficients], write: [SlotSample])
            class Rebound {
                @query(SlotSample, SlotCoefficients) var rows;
                @query(SlotSample, SlotCoefficients, with: SlotExcluded) var emptyRows;
                func update(context) {
                    rows.iterate.bind(emptyRows);
                    rows.next.bind(emptyRows);
                    for (var entry in rows) { \(body) }
                    rows.iterate.bind(null);
                    rows.next.bind(null);
                }
            }
            """
            let plugin = try AdaScriptPlugin(source: source, name: "SlotsRebound")
            let world = World()
            let entity = world.spawn { SlotSample(); SlotCoefficients() }
            plugin.setup(in: AppWorlds(main: world))
            await world.runScheduler(.update)
            #expect(plugin.diagnostics.isEmpty)
            #expect(world.get(SlotSample.self, from: entity.id)?.size == 1)
        }
    }

    @Test("A component alias cannot bypass a method on the query row")
    func rowMemberShadowing() async throws {
        register()
        let plugin = try AdaScriptPlugin(source: module(
            body: "entry.get.size += entry.slotCoefficients.shift;",
            query: "SlotSample as get, SlotCoefficients"
        ), name: "SlotsRowShadow")
        let world = World()
        let entity = world.spawn { SlotSample(); SlotCoefficients() }
        plugin.setup(in: AppWorlds(main: world))
        await world.runScheduler(.update)
        #expect(plugin.diagnostics.contains { $0.contains("Closure") })
        #expect(world.get(SlotSample.self, from: entity.id)?.size == 1)
    }

    @Test("An inherited Object member takes precedence even for a writable field of the same name")
    func componentMemberShadowing() async throws {
        register()
        let store = "entry.slotSample.clone = entry.slotSample.size;"
        for body in [store, "if (entry.slotSample.size > 0) { \(store) } else { entry.slotSample.total += 0.0; }"] {
            let plugin = try AdaScriptPlugin(source: module(body: body), name: "SlotsFieldShadow")
            let world = World()
            let entity = world.spawn { SlotSample(); SlotCoefficients() }
            plugin.setup(in: AppWorlds(main: world))
            await world.runScheduler(.update)
            #expect(plugin.diagnostics.isEmpty)
            #expect(world.get(SlotSample.self, from: entity.id)?.clone == 11)
        }
    }
}

@Component
struct SlotSample {
    var size: Float = 1
    var total: Float = 0
    var clone: Float = 11
}

@Component
struct SlotCoefficients {
    var shift: Float = 2
    var factor: Float = 2
}

@Component
private struct SlotExcluded {}
