#if (os(Windows) || os(Linux)) && arch(x86_64)
import Foundation
import Testing

@testable import AdaEditor

@Suite("Signed native adapter ownership", .serialized)
@MainActor
struct SystemPluginNativeTests {
    private typealias Store = EditorStudioExtensionStore

    private struct Fixture {
        let test: SystemPluginTestProject
        let store: Store
        let model: EditorStudioExtensionViewModel
        let manifest: [String: Any]
        let payload: [String: Data]
        let signer = SystemPluginSigning()
        let marker: URL

        @MainActor
        init(_ test: SystemPluginTestProject) throws {
            self.test = test
            let sample = SystemPluginTestProject.examples.appendingPathComponent("NativeBuffer")
            let stage = test.base.appendingPathComponent("fixture")
            let build = Process()
            build.executableURL = SystemPluginTestProject.python
            build.arguments = [sample.appendingPathComponent("build.py").path, "--fixture", stage.path]
            try build.run()
            build.waitUntilExit()
            try #require(build.terminationStatus == 0)
            let data = try Data(contentsOf: stage.appendingPathComponent("manifest.json"))
            manifest = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
            var files: [String: Data] = [:]
            for file in try FileManager.default.contentsOfDirectory(at: stage, includingPropertiesForKeys: nil) where file.lastPathComponent != "manifest.json" {
                files[file.lastPathComponent] = try Data(contentsOf: file)
            }
            payload = files
            marker = test.base.appendingPathComponent("lifetime.log")
            store = Store(root: test.base.appendingPathComponent("store"), studioVersion: "1.0.0")
            model = EditorStudioExtensionViewModel(store: store, defaults: test.defaults)
        }

        func archive(changing key: String = "", to value: String = "") throws -> URL {
            var header = manifest
            header["publisherKey"] = signer.publisher.base64EncodedString()
            if !key.isEmpty {
                let original = try JSONSerialization.data(withJSONObject: header)
                let edited = try #require(String(data: original, encoding: .utf8)).replacingOccurrences(of: key, with: value)
                header = try #require(JSONSerialization.jsonObject(with: Data(edited.utf8)) as? [String: Any])
            }
            return try signer.archive(signer.sign(header, payload: payload), in: test.base)
        }

        @MainActor
        func mount(_ item: Store.InventoryItem) async throws -> EditorSystemExtension {
            await model.reload()
            model.enable(item, project: test.project)
            let package = try await store.toolPackage(for: item)
            return try EditorSystemExtension(item: item, package: package, model: model, workbench: test.editor.workbench, project: test.project)
        }

        @MainActor
        func lifetime() -> String {
            (try? String(contentsOf: marker, encoding: .utf8)) ?? ""
        }
    }

    @Test func pointerIdentityBoundsAndLifetime() async throws {
        let test = try SystemPluginTestProject()
        defer { test.close() }
        let fixture = try Fixture(test)
        let candidate = try await fixture.store.inspect(fixture.archive())
        let item = try await fixture.store.install(candidate)
        let session = try await fixture.mount(item)
        defer { session.close() }
        let panel = try #require(session.panel)
        #expect(fixture.lifetime().isEmpty)
        panel.session.context.perform("verify")
        try await test.wait(panel, for: "Verified", seconds: 30)
        #expect(fixture.lifetime() == "IAVD")
        panel.session.context.perform("retain")
        try await test.wait(panel, for: "Retained", seconds: 5)
        session.close()
        for _ in 0..<200 where fixture.lifetime() != "IAVDAD" {
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(fixture.lifetime() == "IAVDAD")
    }

    @Test func faultyWorkersExpireHandlesAndLeaveTheEditorAlive() async throws {
        let test = try SystemPluginTestProject()
        defer { test.close() }
        let fixture = try Fixture(test)
        let item = try await fixture.store.install(fixture.store.inspect(fixture.archive()))
        let session = try await fixture.mount(item)
        defer { session.close() }
        let panel = try #require(session.panel)
        for (command, code) in [("fault", "crash"), ("hang", "timeout")] {
            panel.session.context.perform("retain")
            try await test.wait(panel, for: "Retained", seconds: 30)
            panel.session.context.perform(command)
            try await test.wait(panel, for: code, seconds: 12)
            panel.session.context.perform("stale")
            try await test.wait(panel, for: "expired")
            #expect(!panel.isRetired)
        }
    }

    @Test func declarationAndDependencyIntegrity() async throws {
        let test = try SystemPluginTestProject()
        defer { test.close() }
        let fixture = try Fixture(test)
        let archive = try fixture.archive()
        let item = try await fixture.store.install(fixture.store.inspect(archive))
        let session = try await fixture.mount(item)
        defer { session.close() }
        let package = try await fixture.store.toolPackage(for: item)
        let dependency = try #require(item.manifest.system?.modules?.first?.dependencies.first)
        let file = package.root.appendingPathComponent(dependency)
        try Data([1]).write(to: file)
        let panel = try #require(session.panel)
        panel.session.context.perform("verify")
        try await test.wait(panel, for: "mismatch", seconds: 10)
        #expect(fixture.lifetime().isEmpty)
        try FileManager.default.removeItem(at: file)
        await #expect(throws: (any Error).self) { try await fixture.store.toolPackage(for: item) }
        #expect(fixture.lifetime().isEmpty)
        let altered = try fixture.archive(changing: "verifyBuffer", to: "otherName")
        let updated = try await fixture.store.install(fixture.store.inspect(altered))
        let replacement = try await fixture.mount(updated)
        defer { replacement.close() }
        let other = try #require(replacement.panel)
        other.session.context.perform("verify")
        try await test.wait(other, for: "mismatch", seconds: 30)
        #expect(fixture.lifetime() == "I")
    }
}
#endif
