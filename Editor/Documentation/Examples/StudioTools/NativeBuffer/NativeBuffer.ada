@tool(id: "org.example.native-buffer", name: "Native Buffer", api: 5, version: "1.0.0",
      platforms: ["windows", "linux"], permissions: ["native"])
class NativeBuffer {
    @export var status = "Ready";
    var step;
    var active;
    var owner;
    var window;
    var keep = false;

    func activate(editor) {
        editor.addPanel(id: "main", title: "Native Buffer", location: "right", ui: "Panel.ui");
    }

    func begin(editor, retainBuffer) {
        if (active != null) { return; }
        status = "Opening";
        keep = retainBuffer;
        step = "open";
        active = editor.native.open("clip");
    }

    func verify(editor) { begin(editor, false); }
    func retain(editor) { begin(editor, true); }

    func dispose(editor) {
        if (active != null || owner == null) { return; }
        step = "dispose";
        active = editor.native.release(owner);
    }

    func checkFailure(editor, code) {
        if (step == "overflow" && code == "bounds") {
            step = "subrange";
            active = editor.native.subview(owner, 4, 4, false);
        } else if (step == "readonly" && code == "readOnly") {
            step = "viewRelease";
            active = editor.native.release(window);
        } else if (step == "viewRelease" && code == "denied") {
            step = "wrongType";
            active = editor.native.call("clip", "verifyBuffer", [42]);
        } else if (step == "wrongType" && code == "wrongType") {
            step = "nullArg";
            active = editor.native.call("clip", "verifyBuffer", [null]);
        } else if (step == "nullArg" && code == "wrongType") {
            step = "verify";
            active = editor.native.call("clip", "verifyBuffer", [owner]);
        } else if (step == "alias" && code == "expired") {
            step = "twice";
            active = editor.native.release(owner);
        } else if (step == "twice" && code == "expired") {
            step = "echo";
            active = editor.native.call("clip", "echo", ["Мост"]);
        } else {
            status = code;
        }
    }

    func onSystemEvent(editor, reply) {
        if (reply["ticket"] != active) { return; }
        active = null;
        if (reply["status"] != "completed") {
            checkFailure(editor, reply["code"]);
            return;
        }
        var result = reply["payload"];
        if (step == "open") {
            step = "allocate";
            active = editor.native.call("clip", "allocate", [8]);
        } else if (step == "allocate") {
            owner = result;
            if (keep) { status = "Retained"; return; }
            step = "write";
            active = editor.native.write(owner, 4, editor.bytes.of([0, 128, 254, 255]));
        } else if (step == "write") {
            step = "overflow";
            active = editor.native.write(owner, 5, editor.bytes.of([1, 2, 3, 4]));
        } else if (step == "subrange") {
            window = result;
            step = "read";
            active = editor.native.read(window, 0, 4);
        } else if (step == "read") {
            if (editor.bytes.read(result, 0, 4, "be") != 8453887) { status = "Invalid bytes"; return; }
            step = "readonly";
            active = editor.native.write(window, 0, editor.bytes.of([1]));
        } else if (step == "verify" && result == true) {
            step = "release";
            active = editor.native.release(owner);
        } else if (step == "release") {
            step = "alias";
            active = editor.native.read(window, 0, 1);
        } else if (step == "echo" && result == "Мост") {
            owner = null;
            window = null;
            status = "Verified";
        } else if (step == "dispose") {
            owner = null;
            status = "Released";
        } else {
            status = "Unexpected result";
        }
    }
}
