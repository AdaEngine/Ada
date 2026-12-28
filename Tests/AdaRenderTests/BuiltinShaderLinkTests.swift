#if (SAGA_NATIVE || SAGA_METAL) && canImport(AdaWGSLCompiler) && !os(WASI)
    @testable import AdaRender
    import Foundation
    import Testing

    @Suite("Studio built-in shader linking")
    struct BuiltinShaderLinkTests {
        @Test func reusesExactActiveInputsAcrossWorlds() throws {
            let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: directory) }
            let main = directory.appendingPathComponent("main.wesl")
            let color = directory.appendingPathComponent("color.wesl")
            let tint = directory.appendingPathComponent("tint.wgsl")
            try """
            import package::color::colorValue;
            @fragment fn shade() -> @location(0) vec4f {
                @if(bright) return colorValue() * 2.0;
                @else return colorValue();
            }
            """.write(to: main, atomically: true, encoding: .utf8)
            try """
            import package::tint::tintValue;
            fn colorValue() -> vec4f { return vec4f(tintValue()); }
            """.write(to: color, atomically: true, encoding: .utf8)
            try "fn tintValue() -> f32 { return 0.1; }".write(to: tint, atomically: true, encoding: .utf8)
            let cache = BuiltinShaderCache()
            var linkCount = 0
            func source(_ defines: [String] = []) throws -> String {
                let linked = try cache.linkedSource(at: main, defines: defines) { file, features in
                    linkCount += 1
                    return try ShaderModule.linkedSource(from: file, features: features)
                }
                return try linked.validated().wgsl
            }

            let original = try source()
            #expect(original.contains("0.1"))
            #expect(try source() == original)
            #expect(linkCount == 1)
            let variant = try source(["bright", "blue"])
            #expect(variant != original)
            #expect(try source(["blue", "bright", "blue"]) == variant)
            #expect(try source() == original)
            #expect(linkCount == 2)

            let modification = try #require(tint.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate)
            try "fn tintValue() -> f32 { return 0.2; }".write(to: tint, atomically: true, encoding: .utf8)
            try FileManager.default.setAttributes([.modificationDate: modification], ofItemAtPath: tint.path)
            #expect(try source().contains("0.2"))
            #expect(try source(["blue", "bright"]).contains("0.2"))
            #expect(linkCount == 4)

            let preferred = directory.appendingPathComponent("tint.wesl")
            try "fn tintValue() -> f32 { return 0.3; }".write(to: preferred, atomically: true, encoding: .utf8)
            #expect(try source().contains("0.3"))
            try "invalid".write(to: tint, atomically: true, encoding: .utf8)
            #expect(try source().contains("0.3"))
            #expect(linkCount == 5)

            // A new module at the full import path takes precedence over an item of the same name.
            let nested = directory.appendingPathComponent("tint")
            try FileManager.default.createDirectory(at: nested, withIntermediateDirectories: true)
            let shadow = nested.appendingPathComponent("tintValue.wesl")
            try "fn other() -> f32 { return 0.4; }".write(to: shadow, atomically: true, encoding: .utf8)
            #expect(throws: (any Error).self) { try source() }
            try FileManager.default.removeItem(at: shadow)
            #expect(try source().contains("0.3"))
            try FileManager.default.removeItem(at: preferred)
            #expect(throws: (any Error).self) { try source() }
            try "fn tintValue() -> f32 { return 0.5; }".write(to: tint, atomically: true, encoding: .utf8)
            #expect(try source().contains("0.5"))
        }
    }
#endif
