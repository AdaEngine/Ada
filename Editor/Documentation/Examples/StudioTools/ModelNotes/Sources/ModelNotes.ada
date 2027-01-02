@tool(id: "sample.model-notes", name: "Model Notes", version: "1.0.0", api: 5,
      platforms: ["macos", "windows", "linux"], permissions: ["network", "workspace.read", "workspace.write"])
class ModelNotes {
    @export var model = "llama3.2";
    @export var prompt = "";
    @export var answer = "";
    @export var filename = "answer.txt";
    @export var status = "Only the prompt and model name are sent to 127.0.0.1:11434.";
    @export var receiving = false;
    @export var generateLabel = "Generate";
    @export var canSave = false;
    @export var notes = "";
    var pending;
    var fileJob;
    var buffered;
    var done = false;
    var saveName;
    var saveText;
    var cursor = "";

    func activate(editor) {
        editor.addPanel(id: "model-notes", title: "Model Notes", location: "right", ui: "Panel.ui");
    }

    func generate(editor) {
        if (fileJob != null) { return; }
        if (prompt == "" || model == "") { status = "Choose a model and enter a prompt"; return; }
        if (pending != null) { editor.system.cancel(pending); }
        var body = ["model": model, "prompt": prompt, "stream": true];
        pending = editor.network.streamJSON("local-model", body, null);
        buffered = editor.bytes.utf8("");
        answer = "";
        canSave = false;
        notes = "";
        done = false;
        receiving = true;
        generateLabel = "Generate";
        status = "Generating…";
    }

    func cancel(editor) {
        if (pending != null) {
            editor.system.cancel(pending);
            pending = null;
            receiving = false;
            status = "Cancelled";
        }
    }

    func save(editor) {
        if (fileJob != null || pending != null || !canSave || filename == "") { return; }
        saveName = "Model Notes/" + filename;
        saveText = answer;
        fileJob = editor.files.mkdir("notes", "Model Notes");
        status = "Saving…";
    }

    func openNote(editor) {
        if (fileJob != null || pending != null || filename == "") { return; }
        fileJob = editor.files.readText("notes", "Model Notes/" + filename);
    }

    func listNotes(editor) {
        if (fileJob != null || pending != null) { return; }
        fileJob = editor.files.list("notes", "Model Notes", cursor, 30);
    }

    func fileReply(editor, reply) {
        fileJob = null;
        if (reply["status"] != "completed") { status = reply["message"]; return; }
        var op = reply["operation"];
        if (op == "files.mkdir") { fileJob = editor.files.writeText("notes", saveName, saveText); return; }
        if (op == "files.readText") {
            answer = reply["payload"];
            canSave = true;
            status = "Opened";
        } else if (op == "files.list") {
            var names = reply["payload"]["names"];
            cursor = reply["payload"]["cursor"];
            notes = "";
            var index = 0;
            while (index < names.count) {
                notes += names[index] + "\n";
                index += 1;
            }
            status = "Files in Model Notes";
        } else {
            cursor = "";
            status = "Saved";
        }
    }

    func record(editor, line) {
        if (editor.bytes.size(line) == 0) { return; }
        var text = editor.bytes.text(line);
        if (text == null) { status = "Invalid model response"; return; }
        var parsed = editor.json.parse(text);
        if (!parsed["ok"] || parsed["value"] == null || done) { status = "Invalid model response"; return; }
        var message = parsed["value"];
        if (message["error"] != null) { status = "Model error"; return; }
        if (message["response"] != null) { answer += message["response"]; }
        done = message["done"] == true;
    }

    func onSystemEvent(editor, reply) {
        if (reply["ticket"] == fileJob) { fileReply(editor, reply); return; }
        if (reply["ticket"] != pending) { return; }
        var state = reply["status"];
        if (state == "data") {
            buffered = editor.bytes.concat(buffered, reply["payload"]);
            var newline = editor.bytes.find(buffered, 10, 0);
            while (newline >= 0) {
                record(editor, editor.bytes.slice(buffered, 0, newline));
                if (status != "Generating…") {
                    editor.system.cancel(pending);
                    pending = null;
                    receiving = false;
                    generateLabel = "Retry";
                    return;
                }
                buffered = editor.bytes.slice(buffered, newline + 1, editor.bytes.size(buffered) - newline - 1);
                newline = editor.bytes.find(buffered, 10, 0);
            }
        } else if (state == "completed") {
            pending = null;
            receiving = false;
            record(editor, buffered);
            if (status != "Generating…") { return; }
            if (!done) { status = "Incomplete response"; return; }
            canSave = true;
            status = "Ready to save";
        } else if (state == "failed" || state == "cancelled") {
            pending = null;
            receiving = false;
            generateLabel = "Retry";
            status = reply["message"];
            if (reply["code"] == "transport") { status = "Local model unavailable. Start the server on port 11434 and try again."; }
        }
    }
}
