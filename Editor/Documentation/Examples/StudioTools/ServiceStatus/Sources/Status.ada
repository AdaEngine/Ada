@tool(id: "sample.service-status", name: "Service Status", version: "1.0.0", api: 5,
      platforms: ["macos", "windows", "linux"], permissions: ["network"])
class Status {
    @export var status = "Ready";
    var pending;

    func activate(editor) {
        editor.addPanel(id: "catalog", title: "Service Status", location: "right", ui: "Panel.ui");
    }

    func checkService(editor) {
        if (pending != null) { return; }
        status = "Checking…";
        pending = editor.network.getJSON("catalog", "catalog-token");
    }

    func onSystemEvent(editor, reply) {
        if (reply["ticket"] != pending) { return; }
        pending = null;
        if (reply["httpStatus"] == 401) { status = "Check your credential"; return; }
        if (reply["httpStatus"] == 429) {
            var retry = reply["headers"]["retry-after"];
            status = "Rate limited";
            if (retry != null) { status = "Try again in " + retry + " seconds"; }
            return;
        }
        if (reply["status"] != "completed") { status = reply["message"]; return; }
        var body = reply["payload"];
        if (body == null || body["data"] == null) { status = "Invalid model catalog"; return; }
        status = "Model catalog available";
    }
}
