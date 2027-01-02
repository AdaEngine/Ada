import AdaScriptCompilerCore
import CGravity
import Foundation
import Testing
#if canImport(AdaScripting)
@testable import AdaScripting
#endif

@Suite("AdaScript lifetime runtime", .serialized)
struct AdaScriptLifetimeRuntimeTests {
    private let callbacks = """
    func read(values: @borrow [Int]) -> Int { return values[0] + values[1]; }
    func two() -> Int { return 2; }
    func twice(body: @noescape () -> Int) -> Int { return body() + body(); }
    func forward(body: @noescape () -> Int) -> Int { return twice(body); }
    func skip(body: @noescape () -> Int) -> Int { return 0; }
    func apply(scale: @noescape (Int, Bool) -> Int) -> Int { return scale(2, true); }
    func main() -> Int {
        var values = [2, 3];
        var calls = 0;
        var points = forward(func() { calls = calls + 1; return read(values); });
        points = points + skip(func() { calls = calls + 100; return 1; });
        points = points + twice(two);
        points = points + apply(func(n, enabled) { if (enabled) { return n * 3; } return 0; });
        return calls * 100 + points;
    }
    """

    @Test func immediateCallbacks() throws {
        try exercise(callbacks, expected: 220)
    }

    @Test func borrowedFrameRecord() throws {
        try exercise("""
        @contracts

        @frame
        class DamageBuffer {
            var values = [0, 0];
        }

        func total(data: @borrow DamageBuffer) -> Int {
            return data.values[0] + data.values[1];
        }

        func twice(read: @noescape () -> Int) -> Int {
            return read() + read();
        }

        func adjusted(data: @borrow DamageBuffer, scale: @noescape (Int) -> Int) -> Int {
            return scale(total(data));
        }

        func score() -> Int {
            var hits = DamageBuffer();
            hits.values[0] = 2;
            hits.values[1] = 3;
            return twice(func() { return total(hits); });
        }
        func main() -> Int {
            var data = DamageBuffer();
            data.values[0] = 2;
            data.values[1] = 3;
            return score() * 100 + adjusted(data, func(n) { return n * 3; });
        }
        """, expected: 1015)
    }

    @Test func sameRegionCyclesAndGrowth() throws {
        try exercise("""
        @frame class Node { var next = null; var point = 3; }
        @frame var total = [0];
        @scene var history = [0];
        func visit() -> Int {
            @frame var entries = [[1], [2]];
            var alias = entries;
            var count = alias.push([3]);
            var last = entries.pop();
            var a = Node();
            var b = Node();
            a.next = b;
            b.next = a;
            a.point = last[0] + count;
            for (var pair in entries) { total[0] = total[0] + pair[0]; }
            history[0] = history[0] + total[0];
            return a.point + entries.count + history[0];
        }
        func main() -> Int { return visit() * 100 + visit(); }
        """, expected: 1117)
    }

    @Test func exactBudgetAndReusedAddress() throws {
        #if canImport(AdaScripting)
        AdaScriptRuntimeCoordinator.lock.lock()
        defer { AdaScriptRuntimeCoordinator.lock.unlock() }
        #endif
        let vm = try #require(gravity_vm_new(nil))
        defer { gravity_vm_free(vm); gravity_core_free() }
        let owner = try #require(gravity_vm_lifetime(vm))
        let exact = MemoryLayout<gl_page>.stride + MemoryLayout<gl_node>.stride + MemoryLayout<gl_value>.stride
        owner.pointee.limit = exact
        try #require(gravity_vm_lifetime_begin_frame(vm))
        var value = gl_value()
        value.kind = UInt32(GL_INT)
        value.integer = 42
        let list = try #require(gl_new(owner, 1, nil, 0, &value, 1))
        let handle = list.pointee.identity
        #expect(gravity_vm_lifetime_reserved(vm) == exact)
        #expect(gl_push(owner, list, value) == 0)
        #expect(owner.pointee.error == GL_BUDGET)
        #expect(owner.pointee.remaining == 0)
        #expect(owner.pointee.requested > 0)
        #expect(list.pointee.count == 1)
        #expect(list.pointee.items.pointee.integer == 42)
        gravity_vm_lifetime_end_frame(vm)
        #expect(gravity_vm_lifetime_used(vm) == 0)
        try #require(gravity_vm_lifetime_begin_frame(vm))
        let recycled = try #require(gl_new(owner, 1, nil, 0, &value, 1))
        #expect(recycled == list)
        #expect(recycled.pointee.identity != handle)
        #expect(gl_resolve(owner, handle) == nil)
        #expect(owner.pointee.error == GL_EXPIRED)
        gravity_vm_lifetime_end_frame(vm)
    }

    @Test(arguments: [false, true])
    func noImplicitFrame(debug: Bool) throws {
        let authored = "func main() -> Int { /*🌊*/ @frame var pair = [2,3]; return pair[0]; }"
        let lowered = AdaScriptTypeAnnotationLowerer.lower(source: authored)
        #if canImport(AdaScripting)
        AdaScriptRuntimeCoordinator.lock.lock()
        defer { AdaScriptRuntimeCoordinator.lock.unlock() }
        #endif
        var message = ""
        var delegate = gravity_delegate_t()
        delegate.error_callback = { _, _, description, _, data in
            if let data, let description {
                data.assumingMemoryBound(to: String.self).pointee = String(cString: description)
            }
        }
        try withUnsafeMutablePointer(to: &message) { storage in
            delegate.xdata = UnsafeMutableRawPointer(storage)
            try withUnsafeMutablePointer(to: &delegate) { pointer in
                let vm = try #require(gravity_vm_new(pointer))
                defer { gravity_vm_free(vm); gravity_core_free() }
                let compiler = try #require(gravity_compiler_create(pointer))
                defer { gravity_compiler_free(compiler) }
                try lowered.withCString { source in
                    let entry = try #require(gravity_compiler_run(compiler, source, lowered.utf8.count, 0, true, debug))
                    gravity_compiler_transfer(compiler, vm)
                    #expect(!gravity_vm_runmain(vm, entry))
                }
            }
        }
        #expect(message.contains("lifetime.unavailable") && message.contains("@frame"))
        #expect(message.contains("Standalone.ada:1:47-1:52 create list"), "\(message)")
        #expect(message.contains("'pair' declared at Standalone.ada:1:"), "\(message)")
    }

    private func exercise(_ text: String, expected: Int) throws {
        let sources = [AdaScriptCompilerSource(path: "Example.ada", source: text)]
        let selected = try AdaScriptContractReport.prepare(sources, mode: .off)
        let interpreted = selected.map { AdaScriptTypeAnnotationLowerer.lower(source: $0.source) }.joined(separator: "\n")
        let native = try AdaScriptNativeSourceBuilder.prepare(sources: sources, constructors: [:], contracts: .off)
        let compiled = native.map(\.source).joined(separator: "\n")
        #expect(!interpreted.contains("@noescape") && !interpreted.contains("@borrow"))
        #expect(!compiled.contains("@noescape") && !compiled.contains("@borrow"))
        #if canImport(AdaScripting)
        AdaScriptRuntimeCoordinator.lock.lock()
        defer { AdaScriptRuntimeCoordinator.lock.unlock() }
        #endif
        try runVM(interpreted, expected: expected)
        #if os(Windows) || os(macOS) || os(Linux)
        try runNative(compiled, expected: expected)
        #endif
    }

    private func runVM(_ text: String, expected: Int) throws {
        var delegate = gravity_delegate_t()
        try withUnsafeMutablePointer(to: &delegate) { pointer in
            let vm = try #require(gravity_vm_new(pointer))
            defer { gravity_vm_free(vm); gravity_core_free() }
            let compiler = try #require(gravity_compiler_create(pointer))
            defer { gravity_compiler_free(compiler) }
            try text.withCString { source in
                let binary = gravity_compiler_run(compiler, source, text.utf8.count, 0, true, true)
                let entry = try #require(binary)
                gravity_compiler_transfer(compiler, vm)
                try #require(gravity_vm_lifetime_begin_frame(vm))
                try #require(gravity_vm_lifetime_begin_scene(vm))
                gravity_gc_set_allocation_budget(vm, 2)
                #expect(gravity_vm_runmain(vm, entry))
                let value = gravity_vm_result(vm)
                #expect(value.n == expected)
                gravity_vm_lifetime_end_frame(vm)
                gravity_vm_lifetime_end_scene(vm)
                #expect(gravity_vm_lifetime_used(vm) == 0)
            }
        }
    }

    #if os(Windows) || os(macOS) || os(Linux)
    private func runNative(_ text: String, expected: Int, resumed: Bool = false) throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: directory) }
        let source = directory.appendingPathComponent("checked.c")
        var delegate = gravity_delegate_t()
        try withUnsafeMutablePointer(to: &delegate) { pointer in
            let compiler = try #require(gravity_compiler_create(pointer))
            defer { gravity_compiler_free(compiler) }
            try text.withCString { buffer in
                try #require(gravity_compiler_prepare_native(compiler, buffer, text.utf8.count, 0))
                let output = try #require(fopen(source.path, "wb"))
                defer { fclose(output) }
                try #require(gravity_compiler_emit_c(compiler, output, "checked", pointer))
            }
        }
        let harness = """
        #include "checked.c"
        #include <string.h>
        static int check_values(void) {
            gravity_aot_context c = gravity_aot_context_init(100);
            gravity_aot_value lo = gravity_aot_int(INT64_MIN), max = gravity_aot_int(INT64_MAX);
            gravity_aot_value one = gravity_aot_int(1), neg = gravity_aot_int(-1), zero = gravity_aot_int(0);
            if (gravity_aot_binary(&c, GA_ADD, max, one).integer != INT64_MIN) return 31;
            if (gravity_aot_binary(&c, GA_DIV, lo, neg).integer != INT64_MIN) return 32;
            if (gravity_aot_binary(&c, GA_REM, lo, neg).integer != 0 || c.error) return 33;
            if (gravity_aot_binary(&c, GA_AND, one, zero).kind != GRAVITY_AOT_BOOL) return 34;
            (void)gravity_aot_binary(&c, GA_DIV, one, zero);
            if (c.error != GRAVITY_AOT_DIV_ZERO || gravity_aot_copy(&c, one).kind != GRAVITY_AOT_NULL) return 35;
            c.error = 0;
            one.kind = GRAVITY_AOT_HOST;
            one.length = c.host_generation + 1;
            // A dead register from an earlier resumption may retain an opaque
            // host token. The scan must not dereference it. Actual use must fail.
            void *path[64];
            if (!gravity_aot_suspend_value(&c, one, path, 0) || c.error) return 37;
            gravity_aot_value restricted = gravity_aot_null();
            restricted.kind = GRAVITY_AOT_CALLBACK;
            if (gravity_aot_suspend_value(&c, restricted, path, 0) || c.error != GRAVITY_AOT_TYPE) return 38;
            c.error = 0;
            restricted.kind = GRAVITY_AOT_REGION;
            if (gravity_aot_suspend_value(&c, restricted, path, 0) || c.error != GRAVITY_AOT_TYPE) return 39;
            c.error = 0;
            (void)gravity_aot_copy(&c, one);
            return c.error == GRAVITY_AOT_STALE_HANDLE ? 0 : 36;
        }
        int main(void) {
            int failure = check_values();
            if (failure) return failure;
            static unsigned char memory[1048576];
            gravity_aot_arena arena = {memory, sizeof memory, 0};
            gravity_aot_context ctx = gravity_aot_context_init(100000);
            ctx.allocate = gravity_aot_arena_allocate;
            ctx.allocation_data = &arena;
            const gravity_aot_module *module = checked_get_module();
            for (uint32_t i = 0; i < module->count; ++i) {
                if (strcmp(module->exports[i].name, "\(resumed ? "probe" : "main")")) continue;
                #ifdef GRAVITY_LIFETIME_ABI
                if (!gravity_aot_lifetime_begin_frame(&ctx) || !gravity_aot_lifetime_begin_scene(&ctx)) return 3;
                #endif
                gravity_aot_value value;
                if (\(resumed ? 1 : 0)) {
                    gravity_aot_value gate = gravity_aot_task_new(&ctx, NULL, 0, 0);
                    gravity_aot_value work = module->exports[i].call(&ctx, &gate, 1);
                    if (gravity_aot_task_poll(&ctx, work, &value) || ctx.error || ctx.callbacks) return 41;
                    for (uint32_t j = 0; j < work.task->value_count; ++j) {
                        uint32_t kind = work.task->values[j].kind;
                        if (kind == GRAVITY_AOT_CALLBACK || kind == GRAVITY_AOT_REGION) return 42;
                    }
                    gravity_aot_lifetime_end_frame(&ctx);
                    if (!gravity_aot_lifetime_begin_frame(&ctx)) return 43;
                    gate.task->state = GA_TASK_COMPLETE;
                    if (!gravity_aot_task_poll(&ctx, work, &value) || ctx.callbacks) return 44;
                } else {
                    value = module->exports[i].call(&ctx, NULL, 0);
                }
                #ifdef GRAVITY_LIFETIME_ABI
                gravity_aot_lifetime_end_frame(&ctx);
                gravity_aot_lifetime_end_scene(&ctx);
                if (gravity_aot_lifetime_used(&ctx)) return 4;
                gravity_aot_lifetime_destroy(&ctx);
                #endif
                if (ctx.error) return 10 + ctx.error;
                return value.kind == GRAVITY_AOT_INT && value.integer == \(expected) ? 0 : 1;
            }
            return 2;
        }
        """
        try harness.write(to: directory.appendingPathComponent("main.c"), atomically: true, encoding: .utf8)
        let headers = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("Sources/gravity-lang/src/shared")
        #if os(Windows)
        let clang = "clang.exe"
        let separator: Character = ";"
        #else
        let clang = "clang"
        let separator: Character = ":"
        #endif
        let paths = ProcessInfo.processInfo.environment.first { $0.key.caseInsensitiveCompare("PATH") == .orderedSame }?.value ?? ""
        let executable = paths.split(separator: separator).map { URL(fileURLWithPath: String($0)).appendingPathComponent(clang) }
            .first { FileManager.default.isExecutableFile(atPath: $0.path) }
        let command = try #require(executable, "A host C compiler is required for the native execution test.")
        let result = directory.appendingPathComponent("proof.exe")
        var arguments = ["-std=c11", "-O2", "-I", headers.path, "main.c", "-o", result.path]
        #if os(Linux)
        arguments += ["-lm"]
        #endif
        let build = Process()
        build.currentDirectoryURL = directory
        build.executableURL = command
        build.arguments = arguments
        try build.run()
        build.waitUntilExit()
        try #require(build.terminationStatus == 0)
        let run = Process()
        run.executableURL = result
        try run.run()
        run.waitUntilExit()
        #expect(run.terminationStatus == 0)
    }
    #endif

    @Test func interruptedLazySlot() throws {
        let authored = """
        @frame class Hit { var values = [2,3]; }
        @frame var first = Hit();
        func main() -> Int { return first.values[0]; }
        """
        let lowered = AdaScriptTypeAnnotationLowerer.lower(source: authored)
        #if canImport(AdaScripting)
        AdaScriptRuntimeCoordinator.lock.lock()
        defer { AdaScriptRuntimeCoordinator.lock.unlock() }
        #endif
        var delegate = gravity_delegate_t()
        delegate.error_callback = { _, _, _, _, _ in }
        try withUnsafeMutablePointer(to: &delegate) { pointer in
            let vm = try #require(gravity_vm_new(pointer))
            defer { gravity_vm_free(vm); gravity_core_free() }
            let compiler = try #require(gravity_compiler_create(pointer))
            defer { gravity_compiler_free(compiler) }
            try lowered.withCString { source in
                let entry = try #require(gravity_compiler_run(compiler, source, lowered.utf8.count, 0, true, true))
                gravity_compiler_transfer(compiler, vm)
                let owner = try #require(gravity_vm_lifetime(vm))
                let oneList = MemoryLayout<gl_node>.stride + 2 * MemoryLayout<gl_value>.stride
                owner.pointee.limit = MemoryLayout<gl_page>.stride + oneList
                try #require(gravity_vm_lifetime_begin_frame(vm))
                #expect(!gravity_vm_runmain(vm, entry))
                #expect(owner.pointee.error == GL_BUDGET)
                #expect(owner.pointee.requested > 0)
                #expect(owner.pointee.remaining == 0)
                #expect(owner.pointee.frame.roots == 0)
                #expect(owner.pointee.frame.live == 0)
                #expect(owner.pointee.frame.first?.pointee.used == 0)
                #expect(gravity_vm_lifetime_reserved(vm) == owner.pointee.limit)
                owner.pointee.limit = 4096
                try #require(gravity_vm_runmain(vm, nil))
                #expect(gravity_vm_result(vm).n == 2)
                #expect(owner.pointee.frame.roots == 1)
                gravity_vm_lifetime_end_frame(vm)
                #expect(gravity_vm_lifetime_used(vm) == 0)
            }
        }
    }

    @Test func typedEmptyListLoans() throws {
        try exercise("""
        func first(data: @borrow [Int]) -> Int { return data[0]; }
        func main() -> Int {
            var owned: [Int] = [];
            var alias = owned;
            alias.push(9);
            alias.push(4);
            var total = first(owned) + owned.pop() + alias.count;
            @frame var nested: [[Int]] = [[]];
            nested[0].push(7);
            @scene var cache: [Int] = [];
            cache.push(2);
            return total + first(nested[0]) + first(cache);
        }
        """, expected: 23)
    }

    @Test func checkedHelpersShareMethodNames() throws {
        try exercise("""
        class Apply {
            func value(f: @noescape () -> Int) -> Int { return f(); }
        }
        class Ordinary {
            func value(x: Int) -> Int { return x; }
        }
        func once(f: @noescape () -> Int) -> Int { return f(); }
        func nested(f: @noescape () -> Int) -> Int {
            return once(func() { return f() + once(f); });
        }
        func first(data: @borrow [Int]) -> Int { return data[0]; }
        func pass(data: [Int]) -> Int { return first(data); }
        func main() -> Int {
            var a = Apply();
            var b = Ordinary();
            var hits = [3];
            var count = 0;
            var n = a.value(func() { return pass(hits); });
            var more = nested(func() { count = count + 1; return 4; });
            return n + more + count + b.value(10);
        }
        """, expected: 23)
    }

    @Test func checkedRecordPositions() throws {
        let program = """
        class Hit { var first = 5; var amount = 0; var history = [1]; }
        func read(data: @borrow Hit) -> Int { return data.amount; }
        func main() -> Int {
            @frame var rec = Hit();
            rec.amount = rec.first + 3;
            rec.history[0] = rec.amount + 1;
            var owned = Hit();
            owned.amount = 7;
            return read(rec) * 100 + rec.history[0] * 10 + read(owned);
        }
        """
        let sources = [AdaScriptCompilerSource(path: "Hit.ada", source: program)]
        let lowered = try #require(AdaScriptLifetimeLowerer.storage(in: sources).first?.source)
        #expect(lowered.contains("rec[1] = rec[0] + 3"))
        #expect(lowered.contains("rec[2][0] = rec[1] + 1"))
        #expect(lowered.contains("return data.amount;"))
        #expect(lowered.contains("owned.amount = 7;"))
        let invalid = program.replacingOccurrences(of: "rec.first", with: "rec[0]")
        #expect(throws: AdaScriptContractReport.Failure.self) {
            _ = try AdaScriptContractReport.prepare([.init(path: "Bad.ada", source: invalid)], mode: .off)
        }
        try exercise(program, expected: 897)
    }

    @Test func receiverInImmediateCallback() throws {
        try exercise("""
        func once(f: @noescape () -> Int) -> Int { return f(); }
        class Ledger {
            var value = 5;
            func amount() -> Int { return value + 1; }
            func score() -> Int {
                var count = 0;
                var first = once(func() { count = count + 1; return self.value; });
                var second = once(func() { return value; });
                var third = once(func() { return once(func() { return self.amount(); }); });
                return first + second + third + count;
            }
        }
        func main() -> Int { return Ledger().score(); }
        """, expected: 17)
    }

    @Test func slotReceiverInImmediateCallback() throws {
        try exercise("""
        func once(f: @noescape () -> Int) -> Int { return f(); }
        @system(id: "ledger", scheduler: "update")
        class Ledger {
            @frame var history = [3];
            func update(context) { }
            func read() -> Int {
                return once(func() { return history[0] + self.history[0]; });
            }
        }
        func main() -> Int { return Ledger().read(); }
        """, expected: 6)
    }

    #if os(Windows) || os(macOS) || os(Linux)
    @Test func callbackInTaskResumption() throws {
        let authored = """
        func once(f: @noescape () -> Int) -> Int { return f(); }
        @frame var scratch = [4];
        async func probe(promise) {
            var calls = 0;
            var first = once(func() { calls = calls + 1; return scratch[0]; });
            await promise;
            scratch[0] = scratch[0] + 1;
            var second = once(func() { calls = calls + 1; return scratch[0]; });
            return first * 100 + second * 10 + calls;
        }
        """
        let sources = [AdaScriptCompilerSource(path: "Task.ada", source: authored)]
        let prepared = try AdaScriptNativeSourceBuilder.prepare(sources: sources, constructors: [:], contracts: .off)
        #if canImport(AdaScripting)
        AdaScriptRuntimeCoordinator.lock.lock()
        defer { AdaScriptRuntimeCoordinator.lock.unlock() }
        #endif
        try runNative(prepared.map(\.source).joined(separator: "\n"), expected: 452, resumed: true)
    }
    #endif
}
