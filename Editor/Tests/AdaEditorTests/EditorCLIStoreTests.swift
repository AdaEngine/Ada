#if os(macOS) || os(Windows) || os(Linux)
@testable import AdaEditor
import Foundation
import Testing

@Suite("Store commands")
struct EditorCLIStoreTests {
    @Test func parsesStoreRequests() throws {
        let request = try? EditorCLIInvocation(arguments: ["store", "publish", "--manifest", "asset.json", "--dry-run", "--format", "json"])
        #expect(request?.options["dry-run"] == "true", "Store dry run must be accepted without a project")
        #expect(request?.format == .json)
        #expect(request?.operands == ["publish"])
        #expect(throws: EditorCLIError.self) {
            try EditorCLIInvocation(arguments: ["store", "publish", "--confirm-rights", "--confirm-rights"])
        }
    }

    @Test @MainActor func authenticatedLifecycle() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: root) }
        let file = root.appendingPathComponent("manifest.json")
        let initial: EditorCloudValue = [
            "title": "Voice", "description": "Example", "authorName": "Ada", "category": "tools", "license": "MIT",
            "version": "1", "tags": ["voice"], "assetType": "addon", "cover": "cover.png", "archive": "voice.zip",
            "gallery": ["image.png"], "sourceURL": "https://example.org"
        ]
        for image in ["cover", "image"] {
            try Data([137, 80, 78, 71, 13, 10, 26, 10]).write(to: root.appendingPathComponent(image + ".png"))
        }
        let zip = Data([80, 75, 3, 4] + Array(repeating: 0, count: 26) + [80, 75, 5, 6] + Array(repeating: 0, count: 18))
        try zip.write(to: root.appendingPathComponent("voice.zip"))
        func manifest(_ input: EditorCloudValue, update: Bool = true) throws -> EditorStoreManifest {
            try JSONEncoder().encode(input).write(to: file)
            return try EditorStoreManifest(file: file, updating: update)
        }
        let origin = try EditorStoreOrigin(server: "https://cloud-test.adaengine.org")
        let id = UUID().uuidString.lowercased()
        let ticket = UUID().uuidString.lowercased()
        var saved: EditorCloudValue?
        var calls: [String] = []
        let publisher = EditorAssetStorePublishing(
            origin: origin,
            request: { path, method, body, data in
                calls.append(method + " " + path)
                switch path {
                case "/store/mine": return .array(saved.map { [$0] } ?? [])
                case "/store/media":
                    #expect(data != nil)
                    return ["id": .string(UUID().uuidString)]
                case "/store/uploads":
                    #expect(body?["bytes"].int == Int64(zip.count))
                    return ["id": .string(ticket), "url": "https://store-storage-test.adaengine.org/package?test=1"]
                case "/store/uploads/" + ticket + "/complete": return ["id": .string(ticket), "status": "ready"]
                default:
                    var item = try #require(body)
                    item["id"] = .string(id)
                    item["owner"] = "server"
                    saved = item
                    return item
                }
            },
            put: { request in
                #expect(request.value(forHTTPHeaderField: "Authorization") == nil)
                #expect(request.httpBody == zip)
                calls.append("PUT")
            }
        )
        let first = try await publisher.publish(manifest(initial, update: false), updating: nil)
        #expect(calls == [
            "GET /store/mine", "POST /store/media", "POST /store/media", "POST /store/uploads",
            "PUT", "POST /store/uploads/" + ticket + "/complete", "POST /store/assets"
        ])
        calls = []
        let second = try await publisher.publish(manifest(["title": "Edited"]), updating: id)
        #expect(calls == ["GET /store/mine", "PATCH /store/assets/" + id])
        #expect(second["title"].string == "Edited")
        for key in ["id", "cover", "gallery", "tags", "version", "sourceURL"] { #expect(first[key] == second[key]) }
        #expect(second["uploadId"] == .null)
        #expect(throws: EditorCLIError.self) { try manifest(["verison": "2"]) }
        #expect(throws: EditorCLIError.self) { try manifest(["archive": "voice.zip"]) }
        #expect(throws: EditorCLIError.self) { try manifest(["archive": "voice.zip", "version": "1"]).merged(with: second) }
        let third = try await publisher.publish(manifest(["archive": "voice.zip", "version": "2"]), updating: id)
        #expect(third["id"].string == id && third["version"].string == "2")
        #expect(third["uploadId"].string == ticket)
        var writes = 0
        let interrupted = EditorAssetStorePublishing(origin: origin) { path, _, _, _ in
            if path == "/store/mine" {
                return .array([third])
            }
            writes += 1
            throw EditorCLIError.environment("private-server-response")
        }
        do {
            _ = try await interrupted.publish(manifest(["title": "Interrupted"]), updating: id)
            Issue.record("An unconfirmed write must fail.")
        } catch {
            #expect(error.localizedDescription.contains("store mine"))
            #expect(!error.localizedDescription.contains("private-server-response"))
            #expect(writes == 1)
        }
        await #expect(throws: EditorCLIError.self) {
            try await publisher.publish(manifest(["title": "Other"]), updating: UUID().uuidString)
        }
    }

    @Test @MainActor func dryRunAndRights() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: root) }
        try Data(#"{"description":"Revised"}"#.utf8).write(to: root.appendingPathComponent("update.json"))
        let args = ["store", "update", UUID().uuidString, "--manifest", "update.json"]
        var report = EditorCLIReport(command: "store")
        try await EditorCLIStore.execute(EditorCLIInvocation(arguments: args + ["--dry-run"], directory: root), report: &report)
        #expect(report.details["validation"] == "local")
        for flags in [[], ["--dry-run", "--confirm-rights"], ["--output", "file"]] {
            do {
                try await EditorCLIStore.execute(EditorCLIInvocation(arguments: args + flags, directory: root), report: &report)
                Issue.record("Missing or conflicting consent must be rejected.")
            } catch EditorCLIError.argument { }
        }
        for group in ["store", "auth"] {
            do {
                _ = try EditorCLIInvocation(arguments: [group, "--unknown=private-value"])
                Issue.record("Unexpected option accepted.")
            } catch {
                #expect(!error.localizedDescription.contains("private-value"))
            }
        }
    }

    @Test func rejectsUntrustedHosts() throws {
        #expect(throws: EditorCLIError.self) { try EditorStoreOrigin(server: "https://other.invalid") }
        let origin = try EditorStoreOrigin(server: "https://cloud.adaengine.org")
        for address in [
            "https://store-storage-test.adaengine.org/a?b", "https://user@store-storage.adaengine.org/a?b",
            "http://store-storage.adaengine.org/a?b", "https://store-storage.adaengine.org.invalid/a?b"
        ] {
            #expect(throws: EditorCLIError.self) { try origin.storage(address) }
        }
    }
}
#endif
