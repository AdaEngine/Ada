class LibraryController {
    static func matches(row, query, store) {
        return (store == "" || row["store"] == store) &&
            (query == "" || row["searchTitle"].contains(query));
    }

    static func decimal(value) {
        if (value.length == 0) { return false; }
        var i = 0;
        while (i < value.length) {
            if (!"0123456789".contains(value[i])) { return false; }
            i += 1;
        }
        return true;
    }

    static func identify(link) {
        var parts = link["segments"];
        var host = link["host"];
        if ((host == "fab.com" || host == "www.fab.com") && parts.count == 2 &&
            parts[0] == "listings" && link["lastUUID"] != "") {
            var identifier = link["lastUUID"];
            return ["store": "fab", "key": identifier, "url": "https://www.fab.com/listings/" + identifier];
        }
        if (host == "assetstore.unity.com" && parts.count >= 2 && parts[0] == "packages" && link["simplePath"]) {
            var partsOfName = parts[parts.count - 1].split("-");
            var identifier = partsOfName[partsOfName.count - 1];
            if (LibraryController.decimal(identifier)) {
                return ["store": "unity", "key": identifier, "url": "https://assetstore.unity.com" + link["path"]];
            }
        }
        return null;
    }

    static func reference(row) {
        return ["asset": row["asset"], "name": row["name"], "store": row["store"], "localFile": row["localFile"]];
    }
}
