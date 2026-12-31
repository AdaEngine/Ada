#if (SAGA_NATIVE || SAGA_METAL) && canImport(AdaWGSLCompiler) && !os(WASI)
    @testable import AdaRender
    import Foundation
    import Testing

    @Suite("Studio built-in shader linking")
    struct BuiltinShaderLinkTests {
        @Test func installedPackageReusesSnapshotsButWritableNeighborsReload() throws {
            let manager = FileManager.default
            let root = manager.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            defer { try? manager.removeItem(at: root) }
            let installed = root.appendingPathComponent("Studio.app", isDirectory: true)
            let writable = root.appendingPathComponent("Studio.app-data", isDirectory: true)
            let alias = installed.appendingPathComponent("External", isDirectory: true)
            let bundleAlias = root.appendingPathComponent("Mounted.app", isDirectory: true)
            for directory in [installed, writable] {
                try manager.createDirectory(at: directory, withIntermediateDirectories: true)
                try """
                import package::color::tint;
                @fragment fn shade() -> @location(0) vec4f {
                    @if(bright) return tint() * 2.0;
                    @else return tint();
                }
                """.write(to: directory.appendingPathComponent("entry.wesl"), atomically: true, encoding: .utf8)
                try "fn tint() -> vec4f { return vec4f(0.25); }"
                    .write(to: directory.appendingPathComponent("color.wesl"), atomically: true, encoding: .utf8)
            }
            try manager.createSymbolicLink(at: alias, withDestinationURL: writable)
            // On device, Bundle.main uses /private/var while SwiftPM resource
            // bundles use the canonical /var spelling for that same bundle.
            try manager.createSymbolicLink(at: bundleAlias, withDestinationURL: installed)
            let cache = BuiltinShaderCache(immutableBundleRoot: bundleAlias)
            func source(_ directory: URL, defines: [String] = []) throws -> String {
                let url = directory.appendingPathComponent("entry.wesl")
                return try cache.linkedSource(at: url, defines: defines) { file, features in
                    try ShaderModule.linkedSource(from: file, features: features)
                }.wgsl
            }

            let resources = installed.resolvingSymlinksInPath().standardizedFileURL
            let original = try source(resources)
            let bright = try source(bundleAlias, defines: ["bright"])
            #expect(original != bright)
            #expect(try source(writable) == original)
            #expect(try source(alias) == original)

            // A changed import makes a second filesystem traversal observable. Only the
            // simulated installed package may rely on its process-lifetime snapshot.
            for directory in [installed, writable] {
                try "fn tint() -> vec4f { return vec4f(0.75); }"
                    .write(to: directory.appendingPathComponent("color.wesl"), atomically: true, encoding: .utf8)
            }
            #expect(try source(resources) == original, "A new scene must reuse immutable shader inputs")
            #expect(try source(bundleAlias, defines: ["bright", "bright"]) == bright)
            #expect(try source(writable).contains("0.75"))
            #expect(try source(alias).contains("0.75"))
        }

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
