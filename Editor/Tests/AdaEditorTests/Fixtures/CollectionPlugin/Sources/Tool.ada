class FixtureRules {
    static func match(row, request) {
        return (request["store"] == "" || row["store"] == request["store"]) &&
            (request["query"] == "" || row["searchTitle"].contains(request["query"]));
    }

    static func entity(row) {
        return ["asset": row["asset"], "name": row["name"], "store": row["store"], "localFile": row["localFile"]];
    }
}

@tool(
    id: "studio.collection-fixture",
    name: "Collection fixture",
    version: "3.0.0",
    api: 3,
    platforms: ["macos", "windows", "ipados"],
    permissions: ["editor.plugins.library"]
)
class CollectionFixture {
    func identify(request) {
        var host = request["host"];
        var source = "";
        if (host == "models.example") { source = "demo"; }
        if (host == "archive.example") { source = "archive"; }
        if (host == "third.example") { source = "third"; }
        var segments = request["segments"];
        if (source == "" || segments.count != 2 || segments[0] != "items" || !request["simplePath"]) { return null; }
        return ["store": source, "key": segments[1], "url": "https://" + host + request["path"]];
    }

    func filter_assets(request) {
        var matches = [];
        for (var row in request["rows"]) {
            if (FixtureRules.match(row, request)) { matches.push(row["asset"]); }
        }
        return matches;
    }

    func attachment(request) {
        return ["allow": request["action"] == "attach" || request["localFile"]];
    }

    func search(request) {
        var assets = [];
        for (var row in request["rows"]) {
            if (FixtureRules.match(row, request)) { assets.push(FixtureRules.entity(row)); }
        }
        return ["assets": assets];
    }

    func details(request) {
        for (var row in request["rows"]) {
            if (row["asset"] == request["asset"]) { return FixtureRules.entity(row); }
        }
        return null;
    }
}
