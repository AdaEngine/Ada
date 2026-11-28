import { LibraryController } from "./LibraryController.ada";

@tool(
    id: "studio.external-asset-library",
    name: "External Asset Library",
    version: "2.1.0",
    api: 3,
    platforms: ["macos", "windows", "ipados"],
    permissions: ["editor.plugins.library"]
)
class ExternalAssetLibrary {
    func activate(editor) {}

    func identify_listing(request) {
        return LibraryController.identify(request);
    }

    func filter_assets(request) {
        var matches = [];
        for (var row in request["rows"]) {
            if (LibraryController.matches(row, request["query"], request["store"])) {
                matches.push(row["asset"]);
            }
        }
        return matches;
    }

    func change_attachment(request) {
        var action = request["action"];
        if (action == "attach") { return ["allow": request["kind"] == "model" || request["kind"] == "cover"]; }
        if (action == "import" || action == "remove") { return ["allow": request["localFile"]]; }
        return ["allow": false];
    }

    func search(request) {
        var assets = [];
        for (var row in request["rows"]) {
            if (assets.count == 20) { break; }
            if (LibraryController.matches(row, request["query"], request["store"])) {
                assets.push(LibraryController.reference(row));
            }
        }
        return ["assets": assets];
    }

    func details(request) {
        for (var row in request["rows"]) {
            if (row["asset"] == request["asset"]) { return LibraryController.reference(row); }
        }
        return null;
    }
}
