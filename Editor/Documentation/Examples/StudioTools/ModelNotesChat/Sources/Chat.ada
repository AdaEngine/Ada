@tool(id: "sample.chat-notes", name: "Chat Notes", version: "1.0.0", api: 5,
      platforms: ["macos", "windows", "linux"], permissions: ["network", "workspace.read", "workspace.write"])
class Chat {
    @export var model = "local-writer";
    @export var prompt = "";
    @export var answer = "";
    @export var filename = "answer.txt";
    @export var status = "Only the prompt and model name are sent to 127.0.0.1:1234.";
    @export var receiving = false;
    @export var generateLabel = "Generate";
    @export var canSave = false;
    var pending;
    var fileJob;

    func activate(editor) {
        editor.addPanel(id: "chat-notes", title: "Chat Notes", location: "right", ui: "Panel.ui");
    }

    func generate(editor) {
        if (fileJob != null) { return; }
        if (prompt == "" || model == "") { status = "Choose a model and enter a prompt"; return; }
        if (pending != null) { editor.system.cancel(pending); }
        var messages = [["role": "user", "content": prompt]];
        var body = ["model": model, "messages": messages, "max_tokens": 96, "temperature": 0, "stream": false];
        pending = editor.network.postJSON("chat", body, null);
        answer = "";
        canSave = false;
        receiving = true;
        generateLabel = "Generate";
        status = "Generating…";
    }

    func cancel(editor) {
        if (pending == null) { return; }
        editor.system.cancel(pending);
        pending = null;
        receiving = false;
        status = "Cancelled";
    }

    func save(editor) {
        if (fileJob != null || pending != null || !canSave || filename == "") { return; }
        fileJob = editor.files.writeText("notes", filename, answer);
        status = "Saving…";
    }

    func openNote(editor) {
        if (fileJob != null || pending != null || filename == "") { return; }
        fileJob = editor.files.readText("notes", filename);
        status = "Opening…";
    }

    func onSystemEvent(editor, reply) {
        if (reply["ticket"] == fileJob) {
            fileJob = null;
            if (reply["status"] != "completed") { status = reply["message"]; return; }
            if (reply["operation"] == "files.readText") {
                answer = reply["payload"];
                status = "Opened";
                canSave = true;
            } else {
                status = "Saved";
            }
            return;
        }
        if (reply["ticket"] != pending) { return; }
        pending = null;
        receiving = false;
        if (reply["status"] != "completed") {
            generateLabel = "Retry";
            status = reply["message"];
            if (reply["code"] == "transport") { status = "Local model unavailable. Start the server on port 1234 and try again."; }
            return;
        }
        var result = reply["payload"];
        if (result == null || result["error"] != null) { status = "Model error"; return; }
        var choices = result["choices"];
        if (choices == null || choices.count == 0) { status = "No response"; return; }
        var message = choices[0]["message"];
        if (message == null || message["content"] == null) { status = "Invalid model response"; return; }
        answer = message["content"];
        canSave = true;
        status = "Ready to save";
    }
}
