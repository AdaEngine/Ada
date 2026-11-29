import AdaUIDescription
import Foundation
import Testing

@testable import AdaEditor

/// Drives the separate ExternalAssetsPlugin package through its controller callbacks with
/// deterministic provider responses. Set ADA_EXTERNAL_ASSETS_PLUGIN to the package directory.
@Suite(
    "External Assets plugin Fab flow",
    .enabled(if: ProcessInfo.processInfo.environment["ADA_EXTERNAL_ASSETS_PLUGIN"] != nil)
)
@MainActor
struct EditorStudioFabPluginTests {
    private static let listing = "0033e81b-d31d-49e2-bc3d-3e595d0ea9dd"

    /// Plugin callbacks exchange detached values, so tests state them as JSON.
    private static func ui(_ json: String) throws -> UIValue {
        try JSONDecoder().decode(UIValue.self, from: Data(json.utf8))
    }

    @Test func searchSignInDownloadAndAttachUseDetachedOperations() throws {
        let fixture = try PluginFixture()
        defer { fixture.remove() }
        let listing = Self.listing
        var state = UIValue.object([:])

        func run(_ action: String, _ input: UIValue) throws -> [UIValue] {
            guard case var .object(fields) = input else {
                return []
            }
            fields["state"] = state
            fields["wide"] = .bool(true)
            fields["language"] = .string("en")
            let result = try fixture.controller.call(action, .object(fields))
            if case let .object(update)? = result.value(at: ["state"]), case var .object(current) = state {
                current.merge(update) { _, new in new }
                state = .object(current)
            }
            return result.value(at: ["operations"])?.array ?? []
        }
        func event(_ json: String) throws -> [UIValue] {
            try run("networkResult", Self.ui(#"{"event": \#(json)}"#))
        }
        func context(_ operation: UIValue) throws -> String {
            let data = try JSONEncoder().encode(operation.value(at: ["context"]) ?? .null)
            return String(bytes: data, encoding: .utf8) ?? "null"
        }

        let opening = try event(#"{"kind": "open", "status": "completed"}"#)
        #expect(opening.map { $0.value(at: ["kind"]) } == [.string("session"), .string("json")])
        let search = try #require(opening.last)
        #expect(search.value(at: ["url"]) == .string("https://www.fab.com/i/listings/search"))
        #expect(search.value(at: ["query", "asset_formats"]) == .string("gltf"))
        let results = #"""
        {"next": null, "results": [{"uid": "\#(listing)", "title": "Wooden Vintage Bench", "isFree": true,
         "thumbnails": [{"images": [
           {"url": "https://media.fab.com/image_previews/a/160.jpg", "width": 160},
           {"url": "https://media.fab.com/image_previews/a/320.jpg", "width": 320}]}]}]}
        """#
        let images = try event(#"{"kind": "json", "status": "completed", "context": \#(context(search)), "response": {"status": 200, "body": \#(results)}}"#)
        #expect(images.count == 1)
        #expect(images.first?.value(at: ["url"]) == .string("https://media.fab.com/image_previews/a/320.jpg"))
        #expect(state.value(at: ["results"])?.array?.count == 1)

        _ = try run("fabSelect", Self.ui(#"{"value": "\#(listing)"}"#))
        #expect(state.value(at: ["primaryTitle"]) == .string("Sign in to Epic"))
        #expect(try run("fabPrimary", Self.ui(#"{"value": ""}"#)).first?.value(at: ["kind"]) == .string("signIn"))
        let credential = UUID().uuidString.lowercased()
        _ = try event(#"{"kind": "signInCode", "status": "completed", "response": {"signedIn": true, "credential": "\#(credential)", "name": "Ada"}}"#)
        #expect(state.value(at: ["primaryTitle"]) == .string("Download GLB"))

        let formats = try #require(try run("fabPrimary", Self.ui(#"{"value": ""}"#)).first)
        #expect(formats.value(at: ["url"]) == .string("https://www.fab.com/i/listings/\(listing)/asset-formats/gltf"))
        #expect(formats.value(at: ["credential"]) == nil || formats.value(at: ["credential"]) == .null)
        let files = #"{"files": [{"uid": "file-1", "status": "ready", "size": 2099175}]}"#
        let info = try #require(try event(#"{"kind": "json", "status": "completed", "context": \#(context(formats)), "response": {"status": 200, "body": \#(files)}}"#).first)
        #expect(info.value(at: ["credential"]) == .string(credential))
        #expect(info.value(at: ["capture"]) == .array([.string("downloadUrl")]))

        let unowned = try event(#"{"kind": "json", "status": "completed", "context": \#(context(info)), "response": {"status": 404, "body": null}}"#)
        #expect(unowned.isEmpty)
        #expect(state.value(at: ["messageText"])?.string?.contains("not in your Fab library") == true)

        let reference = UUID().uuidString.lowercased()
        let granted = #"{"downloadInfo": [{"downloadUrl": "\#(reference)"}]}"#
        let download = try #require(try event(#"{"kind": "json", "status": "completed", "context": \#(context(info)), "response": {"status": 200, "body": \#(granted)}}"#).first)
        #expect(download.value(at: ["kind"]) == .string("download"))
        #expect(download.value(at: ["reference"]) == .string(reference))
        #expect(download.value(at: ["id"]) == .string("fab-" + listing))
        #expect(download.value(at: ["credential"]) == nil || download.value(at: ["credential"]) == .null)

        _ = try event(#"""
        {"kind": "download", "status": "paused", "context": \#(context(download)), "bytes": 1048576, "total": 2099175,
         "fraction": 0.5, "bytesText": "1 MB", "totalText": "2.1 MB"}
        """#)
        #expect(state.value(at: ["primaryTitle"]) == .string("Resume download"))
        #expect(state.value(at: ["showDiscard"]) == .bool(true))
        #expect(state.value(at: ["progressText"]) == .string("1 MB / 2.1 MB"))

        let file = UUID().uuidString.lowercased()
        let attach = try #require(try event(#"{"kind": "download", "status": "completed", "context": \#(context(download)), "file": "\#(file)"}"#).first)
        #expect(attach.value(at: ["kind"]) == .string("attach"))
        #expect(attach.value(at: ["file"]) == .string(file))
        #expect(attach.value(at: ["link"]) == .string("https://www.fab.com/listings/" + listing))
        let shown = try event(#"{"kind": "attach", "status": "completed", "listing": "\#(UUID().uuidString)"}"#)
        #expect(shown.first?.value(at: ["kind"]) == .string("showListing"))
        #expect(state.value(at: ["savedMode"]) == .bool(true))
    }

    @Test func reopenedGalleryOffersResumeForPausedTransfer() throws {
        let fixture = try PluginFixture()
        defer { fixture.remove() }
        let listing = Self.listing
        let reopened = try Self.ui(#"""
        {"event": {"kind": "open", "status": "completed",
                   "transfers": [{"id": "fab-\#(listing)", "bytes": 1048576, "bytesText": "1 MB", "fraction": 0.5}]},
         "state": {}, "wide": true, "language": "en"}
        """#)
        let opened = try fixture.controller.call("networkResult", reopened)
        guard case var .object(fields)? = opened.value(at: ["state"]) else {
            Issue.record("No plugin state")
            return
        }
        fields["results"] = try Self.ui(#"""
        [{"id": "\#(listing)", "name": "Bench", "meta": "Fab · GLB", "thumb": "fab:\#(listing)",
          "link": "https://www.fab.com/listings/\#(listing)"}]
        """#)
        fields["signedIn"] = .bool(true)
        let selection = try Self.ui(#"{"value": "\#(listing)", "wide": true, "language": "en"}"#)
        guard case var .object(input) = selection else {
            return
        }
        input["state"] = .object(fields)
        let selected = try fixture.controller.call("fabSelect", .object(input))
        #expect(selected.value(at: ["state", "primaryTitle"]) == .string("Resume download"))
        #expect(selected.value(at: ["state", "showDiscard"]) == .bool(true))
    }

    @Test func russianLabelsAndAIStillUseSavedLibraryOnly() throws {
        let fixture = try PluginFixture()
        defer { fixture.remove() }
        let input = try Self.ui(#"""
        {"event": {"kind": "open", "status": "completed"}, "state": {}, "wide": false, "language": "ru"}
        """#)
        let result = try fixture.controller.call("networkResult", input)
        #expect(result.value(at: ["state", "primaryTitle"]) == .string("Войти в Epic"))
        #expect(result.value(at: ["state", "gridVisible"]) == .bool(true))
        #expect(throws: (any Error).self) { _ = try fixture.controller.callForAI("fabSearch", .object([:])) }
        let rows = try Self.ui(#"{"rows": [], "query": "", "store": ""}"#)
        let search = try fixture.controller.callForAI("search", rows)
        #expect(search.value(at: ["assets"]) == .array([]))
    }
}

@MainActor
private struct PluginFixture {
    let root: URL
    let controller: EditorStudioPluginWorkbenchController

    init() throws {
        let path = try #require(ProcessInfo.processInfo.environment["ADA_EXTERNAL_ASSETS_PLUGIN"])
        let source = URL(fileURLWithPath: path, isDirectory: true)
        root = FileManager.default.temporaryDirectory.appendingPathComponent("StudioFabPlugin-\(UUID())", isDirectory: true)
        let tool = root.appendingPathComponent("Tools/studio.external-asset-library", isDirectory: true)
        let target = tool.appendingPathComponent("Sources", isDirectory: true)
        try FileManager.default.createDirectory(at: target, withIntermediateDirectories: true)
        try FileManager.default.copyItem(
            at: source.appendingPathComponent("plugin.json"),
            to: tool.appendingPathComponent("plugin.json")
        )
        for name in ["ExternalAssetLibrary.ada", "LibraryController.ada", "FabProvider.ada", "AssetLibrary.ui"] {
            try FileManager.default.copyItem(
                at: source.appendingPathComponent("Sources/" + name),
                to: target.appendingPathComponent(name)
            )
        }
        let manifest: EditorStudioPluginManifest
        do {
            manifest = try EditorStudioPluginManifest.decode(Data(contentsOf: tool.appendingPathComponent("plugin.json")))
        } catch {
            Issue.record("The plugin manifest was rejected: \(error)")
            throw error
        }
        do {
            let layout = try Data(contentsOf: target.appendingPathComponent("AssetLibrary.ui"))
            _ = try EditorStudioPluginWorkbenchController.Layout.decode(layout, apiVersion: 4)
        } catch {
            Issue.record("The workbench document was rejected: \(error)")
            throw error
        }
        #expect(manifest.network?.authentication?.id == "epic")
        let definition = try #require(EditorStudioToolDiscovery.discover(at: root).first)
        controller = try EditorStudioPluginWorkbenchController(definition: definition)
    }

    func remove() {
        try? FileManager.default.removeItem(at: root)
    }
}
