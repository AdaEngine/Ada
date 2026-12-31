@tool(id: "sample.download", name: "Download", version: "1.0.0", api: 5,
      platforms: ["macos", "windows", "linux"], permissions: ["network", "workspace.write"])
class Download {
    @export var filename = "sample.bin";
    @export var status = "Choose a new file name.";
    @export var active = false;
    @export var paused = false;
    var transfer;
    var control;

    func activate(editor) {
        editor.addPanel(id: "download", title: "Download", location: "right", ui: "Panel.ui");
    }

    func fetch(editor) {
        if (transfer != null || filename == "") { return; }
        transfer = editor.network.download("asset", "destination", filename, null);
        status = "Connecting…";
        active = true;
        paused = false;
    }

    func togglePause(editor) {
        if (transfer == null || control != null) { return; }
        if (paused) {
            control = editor.network.resume(transfer);
            status = "Resuming…";
        } else {
            control = editor.network.pause(transfer);
            status = "Pausing…";
        }
    }

    func cancel(editor) {
        if (transfer != null) { editor.system.cancel(transfer); }
    }

    func onSystemEvent(editor, reply) {
        var state = reply["status"];
        if (reply["ticket"] == control) {
            control = null;
            if (state == "failed") { status = reply["message"]; }
            else if (reply["operation"] == "network.resume") { paused = false; }
            return;
        }
        if (reply["ticket"] != transfer) { return; }
        var result = reply["payload"];
        if (state == "progress") {
            var received = editor.json.encode(result["received"]);
            status = received["value"] + " bytes received";
            return;
        }
        if (state == "paused") {
            paused = true;
            status = "Paused";
            return;
        }
        transfer = null;
        control = null;
        active = false;
        paused = false;
        if (state == "completed") {
            var size = editor.json.encode(result);
            status = "Saved " + size["value"] + " bytes";
        } else if (state == "cancelled") { status = "Cancelled"; }
        else { status = reply["message"]; }
    }
}
