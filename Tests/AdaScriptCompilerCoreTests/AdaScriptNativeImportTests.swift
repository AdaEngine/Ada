import Foundation
import Testing

@testable import AdaScriptCompilerCore

@Suite("Native source module preparation")
struct AdaScriptNativeImportTests {
    @Test
    func onlyActiveStandardPrintNeedsTheInterpreter() throws {
        let sources = [
            AdaScriptCompilerSource(path: "Spawn.ada", source: """
            #if DEBUG
            func traceSpawn() { print("spawn-debug-only"); }
            #endif
            func spawnLabel() {
                #if DEBUG
                traceSpawn();
                #endif
                return "Android";
            }
            """)
        ]
        let debug = AdaScriptBuildContext(configuration: .debug, target: .init(platform: .android))
        let release = AdaScriptBuildContext(configuration: .release, target: .init(platform: .android))
        #expect(AdaScriptNativeSourceBuilder.requiresInterpretedRuntime(sources: sources, context: debug))
        #expect(!AdaScriptNativeSourceBuilder.requiresInterpretedRuntime(sources: sources, context: release))
        let native = try AdaScriptNativeSourceBuilder.prepare(sources: sources, constructors: [:], context: release)
        #expect(!native.contains { $0.source.contains("spawn-debug-only") || $0.source.contains("traceSpawn") })
        #expect(AdaScriptNativeSourceBuilder.requiresInterpretedRuntime(sources: [
            .init(path: "Stored.ada", source: "func output() { var log = print; log(42); }")
        ]))
    }

    @Test
    func authoredAndQualifiedPrintDoNotChangeTheBackend() {
        let library = AdaScriptCompilerSource(path: "Logging.ada", source: "func emit(message) { return message; }")
        for text in [
            "func label() { return \"print(42)\"; } // print(42)",
            "func print(message) { return message; } func testIt() { print(42); }",
            "func send(print) { print(42); }",
            "func send(printer) { printer.print(42); }",
            "class Logger { func print(value) {} func send() { print(42); } }",
            "import { emit as print } from \"./Logging.ada\"; func send() { print(42); }"
        ] {
            let client = AdaScriptCompilerSource(path: "Client.ada", source: text)
            #expect(!AdaScriptNativeSourceBuilder.requiresInterpretedRuntime(sources: [library, client]), Comment(rawValue: text))
        }
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["ADAENGINE_GRAVITY_PACKAGE_PATH"] != nil))
    func nativeAvailabilityRunsOnTheDeviceAndGuardsExports() throws {
        let compiler = URL(fileURLWithPath: try #require(ProcessInfo.processInfo.environment["ADAENGINE_GRAVITY_PACKAGE_PATH"]))
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("NativeAvailability-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let context = AdaScriptBuildContext(configuration: .release, target: .init(platform: .iOS, osVersion: .init(18)))
        let text = """
        extern var mark;
        #if DEBUG || available(iOS, 27, *)
        func trace() { return "private-marker"; }
        #endif
        @available(iOS, 27, *)
        func latest() { mark(); return 27; }
        @deprecated(renamed: "latest")
        func legacy() { return 18; }
        func probe() {
            if (#os(iOS) && #available(iOS, 27, *)) { return latest(); }
            return legacy();
        }
        """
        let sources = try AdaScriptNativeSourceBuilder.prepare(
            sources: [.init(path: "Device.ada", source: text)], constructors: [:], context: context
        )
        let game = try #require(sources.first { $0.path == "Device.ada" }?.source)
        #expect(!game.contains("private-marker"))
        try #require(!game.contains("#available"))
        #expect(!game.contains("@available"))
        #expect(!game.contains("@deprecated"))
        #expect(throws: AdaScriptConditionDiagnostic.self) {
            _ = try AdaScriptNativeSourceBuilder.prepare(
                sources: [.init(path: "Device.ada", source: text + "\nfunc unsafe() { return latest(); }")],
                constructors: [:],
                context: context
            )
        }
        let paths = try sources.enumerated().map { index, source in
            let path = root.appendingPathComponent("\(index).ada")
            try source.source.write(to: path, atomically: true, encoding: .utf8)
            return path.path
        }
        #if os(Windows)
        let host = compiler.appendingPathComponent("gravity.exe")
        let output = root.appendingPathComponent("probe.exe")
        #else
        let host = compiler.appendingPathComponent("gravity")
        let output = root.appendingPathComponent("probe")
        #endif
        let generated = root.appendingPathComponent("availability.c")
        try run(executable("python"), [compiler.appendingPathComponent("tools/aot_build.py").path] + paths + [
            "--module", "availability", "--output", generated.path, "--gravity", host.path
        ])
        let driver = root.appendingPathComponent("probe.c")
        try """
        #include "availability.h"
        #include <string.h>
        static int version = 26, effects = 0;
        static int invoke(void *data, gravity_aot_value receiver, const char *name, const gravity_aot_value *args, uint32_t n, gravity_aot_value *out) {
            if (!strcmp(name, "mark")) { effects++; *out = gravity_aot_null(); return 1; }
            if (!n || args[0].kind != GRAVITY_AOT_STRING || strcmp(args[0].string, "iOS")) return 0;
            if (!strcmp(name, "__adaOS")) { *out = gravity_aot_bool(1); return 1; }
            if (n < 4 || args[1].integer != 27 || args[2].integer || args[3].integer) return 0;
            *out = gravity_aot_bool(version >= 27);
            if (!strcmp(name, "__adaRequireAvailable")) return version >= 27;
            return !strcmp(name, "__adaAvailable");
        }
        static int run(const char *name, int expected, int fail) {
            const gravity_aot_module *module = availability_get_module();
            gravity_aot_context context = gravity_aot_context_init(100000);
            gravity_aot_host host = {0};
            host.call = invoke;
            context.host = &host;
            for (unsigned i = 0; i < module->count; ++i) {
                if (strcmp(module->exports[i].name, name)) continue;
                gravity_aot_value value = module->exports[i].call(&context, 0, 0);
                if (fail) return context.error != 0;
                return !context.error && value.kind == GRAVITY_AOT_INT && value.integer == expected;
            }
            return 0;
        }
        int main(void) {
            if (!run("probe", 18, 0) || !run("latest", 0, 1) || effects) return 1;
            version = 27;
            return (!run("probe", 27, 0) || effects != 1) ? 2 : 0;
        }
        """.write(to: driver, atomically: true, encoding: .utf8)
        try compileAndRun(driver: driver, generated: generated, output: output)
    }

    @Test("Static runtime selection ignores comments and string contents")
    func staticSelection() {
        #expect(AdaScriptNativeSourceBuilder.requiresInterpretedRuntime(sources: [
            .init(path: "State.ada", source: "class State { static var count = 0; }")
        ]))
        #expect(!AdaScriptNativeSourceBuilder.requiresInterpretedRuntime(sources: [
            .init(path: "Label.ada", source: "// static var count = 0;\nfunc label() { return \"static\"; }")
        ]))
    }

    @Test("Selected and namespace imports compile and execute through the real native compiler",
          .enabled(if: ProcessInfo.processInfo.environment["ADAENGINE_GRAVITY_PACKAGE_PATH"] != nil))
    func nativeImports() throws {
        let compiler = URL(fileURLWithPath: try #require(ProcessInfo.processInfo.environment["ADAENGINE_GRAVITY_PACKAGE_PATH"]))
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("NativeImports-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let sources = try AdaScriptNativeSourceBuilder.prepare(sources: [
            .init(path: "Main.ada", source: """
            import { answer as renamed } from "./ZLibrary.ada";
            import * as Library from "./ZLibrary.ada";
            func probe() { return renamed() + Library.answer(); }
            """),
            .init(path: "ZLibrary.ada", source: "func answer() { return 42; }")
        ], constructors: [:])
        let paths = try sources.enumerated().map { index, source in
            let path = root.appendingPathComponent("\(index).ada")
            try source.source.write(to: path, atomically: true, encoding: .utf8)
            return path.path
        }
        #if os(Windows)
        let host = compiler.appendingPathComponent("gravity.exe")
        let output = root.appendingPathComponent("probe.exe")
        #else
        let host = compiler.appendingPathComponent("gravity")
        let output = root.appendingPathComponent("probe")
        #endif
        try run(executable("python"), [compiler.appendingPathComponent("tools/aot_build.py").path] + paths + [
            "--module", "native_imports", "--output", root.appendingPathComponent("native_imports.c").path, "--gravity", host.path
        ])
        let driver = root.appendingPathComponent("probe.c")
        try """
        #include "native_imports.h"
        #include <string.h>
        int main(void) {
            const gravity_aot_module *module = native_imports_get_module();
            gravity_aot_context context = gravity_aot_context_init(100000);
            for (unsigned i = 0; i < module->count; ++i) {
                if (strcmp(module->exports[i].name, "probe")) continue;
                gravity_aot_value value = module->exports[i].call(&context, 0, 0);
                return context.error || value.kind != GRAVITY_AOT_INT || value.integer != 84;
            }
            return 2;
        }
        """.write(to: driver, atomically: true, encoding: .utf8)
        try compileAndRun(driver: driver, generated: root.appendingPathComponent("native_imports.c"), output: output)
    }

    private func compileAndRun(driver: URL, generated: URL, output: URL) throws {
        var arguments = [driver.path, generated.path, "-o", output.path]
        #if os(Linux)
        // The generated Gravity arithmetic helpers call remainder from libm.
        arguments.append("-lm")
        #endif
        try run(executable("clang"), arguments)
        try run(output, [])
    }

    private func executable(_ name: String) throws -> URL {
        #if os(Windows)
        let separator: Character = ";"
        let filename = name + ".exe"
        #else
        let separator: Character = ":"
        let filename = name == "python" ? "python3" : name
        #endif
        let path = ProcessInfo.processInfo.environment.first { $0.key.caseInsensitiveCompare("PATH") == .orderedSame }?.value ?? ""
        return try #require(path.split(separator: separator).map {
            URL(fileURLWithPath: String($0)).appendingPathComponent(filename)
        }.first { FileManager.default.isExecutableFile(atPath: $0.path) })
    }

    private func run(_ executable: URL, _ arguments: [String]) throws {
        let process = Process()
        let pipe = Pipe()
        process.executableURL = executable
        process.arguments = arguments
        process.standardOutput = pipe
        process.standardError = pipe
        try process.run()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        let output = String(data: data, encoding: .utf8) ?? "The compiler emitted non-UTF-8 diagnostics."
        try #require(process.terminationStatus == 0, Comment(rawValue: output))
    }
}
