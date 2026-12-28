#if canImport(GravityAOT)
import AdaApp
@_spi(Scripting) import AdaECS
import AdaScriptAOTFixture
@testable import AdaScripting
import Foundation
import GravityAOT
import Testing

@MainActor
@Suite("Native AdaScript query lowering", .serialized)
struct NativeQuerySlotTests {
    private func module(fuel: UInt64 = 1_000_000) throws -> NativeModule {
        let pointer = try #require(ada_query_slots_get_module())
        return unsafe try NativeModule(module: pointer, fuelPerCall: fuel)
    }

    /// Opt in with ADAENGINE_PERF=1. Time the entire scheduler update, then
    /// check every row outside the measured interval. CI has no host time limit.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["ADAENGINE_PERF"] == "1"), arguments: [false, true])
    func tenThousandRows(native: Bool) async throws {
        SlotSample.registerComponent()
        SlotCoefficients.registerComponent()
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("AdaScriptAOTFixture/QuerySlots.ada")
        let world = World()
        let app = AppWorlds(main: world)
        let rows = (0..<10_000).map { index in
            world.spawn {
                SlotSample(size: Float(index))
                SlotCoefficients(shift: Float(index % 5 + 1), factor: 2)
            }
        }
        let inactive = world.spawn { SlotSample(); SlotCoefficients() }
        inactive.isActive = false
        let unmatched = world.spawn { SlotSample() }
        let vm = native ? nil : try AdaScriptPlugin(source: String(contentsOf: url, encoding: .utf8), name: "SlotsVM")
        let exported = native ? try AdaScriptNativePlugin(module: module(), name: "SlotsAOT") : nil
        vm?.setup(in: app)
        exported?.setup(in: app)
        defer {
            vm?.destroy(for: app)
            exported?.destroy(for: app)
        }
        let warmup = 5
        let samples = 41
        var times: [Double] = []
        for iteration in 0..<(warmup + samples) {
            let start = ContinuousClock.now
            await world.runScheduler(.update)
            let duration = start.duration(to: .now).components
            if iteration >= warmup {
                times.append(Double(duration.seconds) * 1_000 + Double(duration.attoseconds) / 1e15)
            }
        }
        let diagnostics = vm?.diagnostics ?? exported?.diagnostics ?? []
        #expect(diagnostics.isEmpty)
        let correct = rows.enumerated().allSatisfy { index, row in
            let value = world.get(SlotSample.self, from: row.id)
            let expected = Float(index + (index % 5 + 1) * (warmup + samples))
            return value?.size == expected && value?.total == expected * 2
        }
        #expect(correct)
        #expect(world.get(SlotSample.self, from: inactive.id)?.size == 1)
        #expect(world.get(SlotSample.self, from: unmatched.id)?.size == 1)
        times.sort()
        let p95 = times[(samples * 95 + 99) / 100 - 1]
        print("AdaScript \(native ? "AOT" : "VM") 10000 rows, median \(times[samples / 2]) ms, p95 \(p95) ms")
    }

    @Test("The generated callback offers one program and falls back only on decline")
    func compiledIteration() throws {
        let runtime = try module()
        let instance = try runtime.makeInstance(type: "NativeScale")
        let receiver = RecordingIterator()
        func invoke() throws {
            try runtime.invoke(instance, method: "update", arguments: [.null], bindings: ["rows": .host(receiver)])
        }
        try invoke()
        #expect(receiver.plans == [
            "1;slotSample.size slotSample.size + slotCoefficients.shift;slotSample.total slotSample.size * slotCoefficients.factor"
        ])
        #expect(receiver.nextCalls == 0)
        receiver.accept = false
        try invoke()
        #expect(receiver.plans.count == 2)
        #expect(receiver.nextCalls == 1)
    }

    @Test("An exported module executes its compiled operations without a Swift system or source text")
    func compiledSystem() async throws {
        SlotSample.registerComponent()
        SlotCoefficients.registerComponent()
        let plugin = try AdaScriptNativePlugin(module: module(), name: "NativeSlots")
        let world = World()
        let app = AppWorlds(main: world)
        let active = world.spawn { SlotSample(); SlotCoefficients(shift: 5, factor: 7) }
        let inactive = world.spawn { SlotSample(); SlotCoefficients() }
        inactive.isActive = false
        plugin.setup(in: app)
        await world.runScheduler(.update)
        #expect(world.get(SlotSample.self, from: active.id)?.size == 6)
        #expect(world.get(SlotSample.self, from: active.id)?.total == 42)
        #expect(world.get(SlotSample.self, from: inactive.id)?.size == 1)
        inactive.isActive = true
        await world.runScheduler(.update)
        #expect(world.get(SlotSample.self, from: active.id)?.size == 11)
        #expect(world.get(SlotSample.self, from: active.id)?.total == 77)
        #expect(world.get(SlotSample.self, from: inactive.id)?.size == 3)
        #expect(plugin.diagnostics.isEmpty)
    }

    @Test("Insufficient fuel applies only the prefix permitted by the original iterator")
    func fuelFailure() async throws {
        SlotSample.registerComponent()
        SlotCoefficients.registerComponent()
        let plugin = try AdaScriptNativePlugin(module: module(fuel: 2), name: "LimitedSlots")
        let world = World()
        let first = world.spawn { SlotSample(); SlotCoefficients() }
        let last = world.spawn { SlotSample(); SlotCoefficients() }
        plugin.setup(in: AppWorlds(main: world))
        #expect(plugin.diagnostics.isEmpty)
        await world.runScheduler(.update)
        #expect(!plugin.diagnostics.isEmpty)
        #expect(world.get(SlotSample.self, from: first.id)?.size == 3)
        #expect(world.get(SlotSample.self, from: first.id)?.total == 6)
        #expect(world.get(SlotSample.self, from: last.id)?.size == 1)
    }

    @Test("A bad field conversion stops the update without replaying prior rows")
    func invalidValue() async throws {
        SlotSample.registerComponent()
        SlotCoefficients.registerComponent()
        let plugin = try AdaScriptNativePlugin(module: module(), name: "InvalidSlots")
        let world = World()
        let first = world.spawn { SlotSample(); SlotCoefficients() }
        let invalid = world.spawn { SlotSample(size: .greatestFiniteMagnitude); SlotCoefficients(shift: .greatestFiniteMagnitude) }
        let last = world.spawn { SlotSample(); SlotCoefficients() }
        plugin.setup(in: AppWorlds(main: world))
        await world.runScheduler(.update)
        #expect(!plugin.diagnostics.isEmpty)
        #expect(world.get(SlotSample.self, from: first.id)?.size == 3)
        #expect(world.get(SlotSample.self, from: invalid.id)?.size == .greatestFiniteMagnitude)
        #expect(world.get(SlotSample.self, from: last.id)?.size == 1)
    }

    @Test("Slots resolve only within a single query with its original access rights")
    func deniesUnsupportedAccess() {
        let fields = Dictionary(uniqueKeysWithValues: SlotSample.componentDescriptor.fields.map { ($0.key, $0) })
        func bind(_ text: String, writable: Bool = true, optional: Bool = false) -> AdaScriptQuerySlots.Bound? {
            let access = AnnotatedComponentAccess(
                alias: "sample",
                componentIndex: 0,
                fields: fields,
                storage: optional ? .opaque : .native,
                isWritable: writable
            )
            return AdaScriptQuerySlots(accesses: [access]).bind(text)
        }
        let valid = "1;sample.size sample.size + sample.total"
        #expect(bind(valid) != nil)
        #expect(bind(valid, writable: false) == nil)
        #expect(bind(valid, optional: true) == nil)
        #expect(bind(valid + ";missing.a sample.size") == nil)
        #expect(bind("1;sample.size sample.unknown") == nil)
        #expect(bind("1;sample.size sample.size + #7ff0000000000000") == nil)
        #expect(bind("1;sample.size sample.size / sample.total") == nil)
        #expect(bind("2;sample.size sample.total") == nil)
        let condition = "1;? sample.total <= sample.size"
        let store = ";sample.size sample.total"
        #expect(bind(condition + store) != nil)
        #expect(bind(condition) == nil)
        #expect(bind(condition + store, writable: false) == nil)
        #expect(bind(condition + store, optional: true) == nil)
        #expect(bind("1;? unknown.x < sample.size" + store) == nil)
        #expect(bind("1;? sample.total + sample.size" + store) == nil)
        #expect(bind(condition + String(repeating: store, count: 33)) == nil)
        #expect(bind(valid + ";? sample.total == sample.size" + store) == nil)
    }

    @Test("Mixed scalar payloads fall back before the first row in both backends", arguments: [false, true])
    func mixedPayload(native: Bool) async throws {
        SlotSample.registerComponent()
        let world = World()
        let descriptor = RuntimeComponentDescriptor(
            stableID: "slots.mixed",
            name: "SlotMixedInput",
            fieldNames: ["shift", "factor"],
            defaultValues: [.double(2), .double(3)]
        )
        world.registerRuntimeComponent(descriptor)
        let inputs: [ReflectedFieldValue] = [.double(2), .int(4), .double(6)]
        let rows = inputs.map { value in
            let payload = RuntimeComponentPayload(
                componentID: descriptor.componentID,
                stableID: descriptor.stableID,
                values: [value, .double(3)]
            )
            return world.spawn { SlotSample(); payload }
        }
        if native {
            let plan = AnnotatedQueryPlan(propertyName: "rows", components: [
                .init(name: "SlotSample", alias: nil, isOptional: false),
                .init(name: descriptor.name, alias: "slotCoefficients", isOptional: false)
            ])
            let query = try AdaScriptPlugin.prepareQuery(plan, systemIdentifier: "mixed", queryIndex: 0, world: world)
            query.query.update(from: world)
            let host = NativeQueryHost(query: query, scope: NativeCallbackScope())
            let runtime = try module()
            let instance = try runtime.makeInstance(type: "NativeScale")
            try runtime.invoke(instance, method: "update", arguments: [.null], bindings: ["rows": .host(host)])
        } else {
            let plugin = try AdaScriptPlugin(source: """
                @system(id: "slots.mixed")
                class Mixed {
                    @query(SlotSample, SlotMixedInput) var rows;
                    func update(context) {
                        for (var entry in rows) {
                            entry.slotSample.size += entry.slotMixedInput.shift;
                            entry.slotSample.total = entry.slotSample.size * entry.slotMixedInput.factor;
                        }
                    }
                }
                """, name: "Mixed")
            plugin.setup(in: AppWorlds(main: world))
            await world.runScheduler(.update)
            #expect(plugin.diagnostics.isEmpty)
        }
        #expect(rows.compactMap { world.get(SlotSample.self, from: $0.id)?.size } == [3, 5, 7])
        #expect(rows.compactMap { world.get(SlotSample.self, from: $0.id)?.total } == [9, 15, 21])
    }
}

private final class RecordingIterator: NativeHostObject {
    var plans: [String] = []
    var nextCalls = 0
    var accept = true

    func call(_ method: String, arguments: [NativeValue]) throws -> NativeValue? {
        guard method == "\u{1}query", arguments.count == 2, case let .string(descriptor) = arguments[0],
              case .integer(999_999) = arguments[1] else {
            return nil
        }
        plans.append(descriptor)
        return accept ? .integer(1) : nil
    }

    func next(state: inout UInt64) throws -> NativeValue? {
        nextCalls += 1
        return nil
    }
}
#endif
