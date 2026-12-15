#if os(Windows) || os(macOS) || os(Linux)
@testable import AdaEditor
import Foundation
import Testing

@Suite("Studio shader host")
struct ShaderStudioTests {
    private func folder() throws -> URL {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("Effects \(UUID())", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
        return root
    }

    @Test func rejectsInvalidSourcesBeforeInvokingTools() async throws {
        let root = try folder()
        defer { try? FileManager.default.removeItem(at: root) }
        let source = root.appendingPathComponent("demo.wesl")
        #expect(EditorShaderImporter.status(source: source, root: root, camera: true) == .unimported)
        for (path, text) in [("../escape.wesl", ""), ("bad.wgsl", ""), ("large.wesl", String(repeating: "x", count: 65537))] {
            await #expect(throws: EditorShaderImporter.Failure.invalidSource) {
                try await EditorShaderImporter.compile(source: root.appendingPathComponent(path), root: root, text: text, camera: true)
            }
        }
        let output = source.appendingPathExtension("cameraeffect")
        try Data("last".utf8).write(to: output)
        #expect(throws: (any Error).self) {
            try EditorShaderImporter.publish(data: Data(), source: source, root: root, camera: true)
        }
        #expect(try Data(contentsOf: output) == Data("last".utf8))
        #expect(EditorShaderImporter.status(source: source, root: root, camera: true) == .failed)
    }

    @Test func cancellationPrecedesHostLaunch() async throws {
        let root = try folder()
        defer { try? FileManager.default.removeItem(at: root) }
        let source = root.appendingPathComponent("cancel.wesl")
        let task = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return try await EditorShaderImporter.compile(source: source, root: root, text: "", camera: true)
        }
        await #expect(throws: CancellationError.self) {
            try await task.value
        }
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["ADA_CANVAS_BAKER"] != nil))
    func unsavedCompileAndTransactionalPublish() async throws {
        let root = try folder()
        defer { try? FileManager.default.removeItem(at: root) }
        let helper = root.appendingPathComponent("lib.wesl")
        try Data("fn color() -> vec4f { return vec4f(1.0); }".utf8).write(to: helper)
        for (name, camera, text) in [
            ("camera.wesl", true, "import package::lib::color;\nfn effect(uv: vec2f) -> vec4f { return scene(uv) * color(); }"),
            ("sprite.wesl", false, "fn sprite(uv: vec2f, tint: vec4f) -> vec4f { return sample_sprite(uv) * tint; }"),
            ("sprite.gdshader", false, "shader_type canvas_item;\nvoid fragment() { COLOR.rgb = COLOR.rgb; }"),
            ("camera.gdshader", true, """
            shader_type canvas_item;
            uniform sampler2D image : hint_screen_texture, filter_nearest, repeat_disable;
            void fragment() { COLOR = textureLod(image, SCREEN_UV, 0.0); }
            """)
        ] {
            let source = root.appendingPathComponent(name)
            let output = source.appendingPathExtension(camera ? "cameraeffect" : "canvasmaterial")
            try Data("before".utf8).write(to: source)
            let data = try await EditorShaderImporter.compile(source: source, root: root, text: text, camera: camera)
            #expect(try String(contentsOf: source, encoding: .utf8) == "before")
            #expect(!FileManager.default.fileExists(atPath: output.path))
            #expect(throws: EditorShaderImporter.Failure.stale) {
                try EditorShaderImporter.publish(data: data, source: source, root: root, camera: camera)
            }
            try Data(text.utf8).write(to: source)
            try EditorShaderImporter.publish(data: data, source: source, root: root, camera: camera)
            #expect(EditorShaderImporter.status(source: source, root: root, camera: camera) == .ready)
            if name == "camera.wesl" {
                try Data("changed".utf8).write(to: helper)
                #expect(EditorShaderImporter.status(source: source, root: root, camera: camera) == .stale)
                #expect(throws: EditorShaderImporter.Failure.stale) {
                    try EditorShaderImporter.publish(data: data, source: source, root: root, camera: camera)
                }
            }
            try Data("invalid".utf8).write(to: source)
            #expect(EditorShaderImporter.status(source: source, root: root, camera: camera) == .stale)
            await #expect(throws: (any Error).self) {
                try await EditorShaderImporter.compile(source: source, root: root, text: "invalid", camera: camera)
            }
            #expect(try Data(contentsOf: output) == data)
        }
    }
}
#endif
