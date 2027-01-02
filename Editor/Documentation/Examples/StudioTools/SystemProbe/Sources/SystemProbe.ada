@tool(id: "sample.system-probe", name: "System Probe", api: 5, version: "1.0.0",
      platforms: ["windows", "linux", "macos"], permissions: ["process", "sockets"])
class SystemProbe {
    @export var status = "Ready";
    @export var output = "";
    @export var diagnostic = "";
    @export var exitCode = 0;
    var active;
    var control;
    var mode;
    var data;

    func activate(editor) {
        editor.addPanel(id: "main", title: "System Probe", location: "right", ui: "Panel.ui");
    }

    func begin(editor, name) {
        if (active != null) { editor.system.cancel(active); }
        status = "Starting";
        mode = name;
        data = editor.bytes.utf8("");
        control = null;
        output = "";
        diagnostic = "";
    }

    func describe(editor) {
        begin(editor, "cli");
        active = editor.process.run("probe", ["--describe", "Мост с пробелами", "", "a\"b\\"], null);
    }

    func both(editor) { begin(editor, "both"); active = editor.process.run("probe", ["--both"], null); }
    func timeout(editor) { begin(editor, "cli"); active = editor.process.run("probe", ["--timeout"], null); }
    func denied(editor) { begin(editor, "cli"); active = editor.process.run("probe", ["--other"], null); }
    func interactive(editor) { begin(editor, "echo"); active = editor.process.spawn("probe", ["--echo"]); }
    func hold(editor) { begin(editor, "hold"); active = editor.process.spawn("probe", ["--hold"]); }

    func stop(editor) {
        if (active != null) { editor.process.stop(active); }
    }

    func cancel(editor) {
        if (active != null) { editor.system.cancel(active); }
    }

    func tcp(editor) { begin(editor, "tcp"); active = editor.sockets.connect("tcp"); }
    func udp(editor) { begin(editor, "udp"); active = editor.sockets.connect("udp"); }
    func web(editor) { begin(editor, "web"); active = editor.sockets.connect("web"); }
    func listen(editor) { begin(editor, "server"); active = editor.sockets.listen("listener"); }
    func bindPort(editor) { begin(editor, "server"); active = editor.sockets.bind("bound"); }
    func wrongDirection(editor) { begin(editor, "tcp"); active = editor.sockets.listen("tcp"); }
    func missing(editor) { begin(editor, "tcp"); active = editor.sockets.connect("missing"); }

    func socketEvent(editor, state, payload) {
        if (state == "ready") {
            if (mode == "server") { status = "Listening"; return; }
            if (mode == "web") { control = editor.sockets.sendText(active, "Привет"); return; }
            var packet = editor.bytes.of([3, 0, 0, 0, 0, 128, 255]);
            control = editor.sockets.send(active, packet);
        } else if (state == "data") {
            if (mode == "web") {
                if (payload != "Привет") { status = "Invalid text"; return; }
                mode = "binary";
                control = editor.sockets.send(active, editor.bytes.of([3, 0, 0, 0, 0, 128, 255]));
                return;
            }
            data = editor.bytes.concat(data, payload);
            if (editor.bytes.size(data) < 7) { return; }
            if (editor.bytes.read(data, 0, 4, "le") != 3 || editor.bytes.read(data, 3, 4, "be") != 33023) {
                status = "Invalid data";
                return;
            }
            output = "Frame verified";
            editor.sockets.close(active);
        } else if (state == "completed") {
            active = null;
            status = "Closed";
        }
    }

    func onSystemEvent(editor, reply) {
        var job = reply["ticket"];
        var state = reply["status"];
        var payload = reply["payload"];
        if (job != active && job != control) { return; }
        if (state == "failed" || state == "cancelled") {
            if (active != null && job != active) { editor.system.cancel(active); }
            status = reply["code"];
            active = null;
            control = null;
            return;
        }
        if (job == control) {
            if (reply["operation"] == "process.running" && payload) {
                control = editor.process.write(active, editor.bytes.utf8("Привет, Studio!"));
            } else if (reply["operation"] == "process.write") {
                control = editor.process.closeInput(active);
            }
            return;
        }
        if (mode != "cli" && mode != "both" && mode != "echo" && mode != "hold") {
            socketEvent(editor, state, payload);
            return;
        }
        if (state == "ready" && mode == "echo") {
            control = editor.process.running(active);
        } else if (state == "data") {
            if (payload["channel"] != "stdout") { return; }
            data = editor.bytes.concat(data, payload["data"]);
            if (mode == "hold" && editor.bytes.size(data) == 7) { status = "Holding"; }
        } else if (state == "completed") {
            exitCode = payload["exitCode"];
            if (mode == "cli") {
                output = editor.bytes.text(payload["stdout"]);
                diagnostic = editor.bytes.text(payload["stderr"]);
            } else if (mode == "both") {
                if (editor.bytes.size(payload["stdout"]) == 65536 && editor.bytes.size(payload["stderr"]) == 65536) {
                    output = "Both streams verified";
                }
            } else {
                output = editor.bytes.text(data);
            }
            active = null;
            status = "Exited";
        }
    }
}
