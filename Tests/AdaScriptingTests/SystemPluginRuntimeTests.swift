import AdaScriptCompilerCore
import AdaScripting
import Testing

@Suite("System plugin runtime", .serialized)
@MainActor
struct SystemPluginRuntimeTests {
    @Test func restrictedToolsHaveNoAmbientFileOrEnvironmentAccess() throws {
        for readOnly in [false, true] {
            let runtime = try makeRuntime(
                """
                func check(data) {
                    if (File != null || ENV != null) { return "exposed"; }
                    return "restricted";
                }
                func inspect(editor) { status = check(""); }
                """,
                api: 4,
                readOnly: readOnly
            )
            defer { runtime.deactivate() }
            if readOnly {
                #expect(try runtime.performReadOnlyTool("check", inputJSON: "{}") == "restricted")
            } else {
                try runtime.activate()
                _ = try runtime.perform("inspect", inputs: [:], scene: nil)
                #expect(runtime.values["status"] == .string("restricted"))
            }
        }
    }

    @Test func apiFiveHandlesJSONAndBytesWithoutGrantingAmbientAccess() throws {
        let candidate = try? makeRuntime("""
            func inspect(editor) {
                var encoded = editor.json.encode(["number": 9007199254740993, "missing": null, "list": [true, false]]);
                var decoded = editor.json.parse(encoded["value"]);
                var invalid = editor.json.parse("[1,]");
                var small = editor.bytes.pack(258, 2, "le");
                var data = editor.bytes.concat(small, editor.bytes.utf8("Привет"));
                var text = editor.bytes.text(editor.bytes.slice(data, 2, 12));
                if (decoded["ok"] && decoded["value"]["number"] == 9007199254740993 &&
                    !invalid["ok"] && invalid["offset"] == 3 && editor.bytes.read(data, 0, 2, "be") == 513 &&
                    editor.bytes.slice(data, 14, 1) == null && editor.system.api() == 5) { status = text; }
            }
            """)
        #expect(candidate != nil)
        guard let runtime = candidate else {
            return
        }
        defer { runtime.deactivate() }
        try runtime.activate()
        _ = try runtime.perform("inspect", inputs: [:], scene: nil)
        #expect(runtime.values["status"] == .string("Привет"))
    }

    @Test func apiFiveReturnsOpaqueTicketsAndRejectsUngrantedJobs() throws {
        let methods = """
            var pending;
            func generate(editor) {
                pending = editor.network.streamJSON("local-model", ["model": "test", "stream": true], null);
                var encoded = editor.json.encode(pending);
                if (pending != null && !encoded["ok"]) { status = "started"; }
            }
            func cancel(editor) { editor.system.cancel(pending); }
            func forge(editor) { editor.system.cancel("invented"); }
            """
        let candidate = try? makeRuntime(methods, permissions: "\"network\"")
        #expect(candidate != nil)
        guard let runtime = candidate else {
            return
        }
        defer { runtime.deactivate() }
        try runtime.activate()
        _ = try runtime.perform("generate", inputs: [:], scene: nil)
        #expect(runtime.values["status"] == .string("started"))
        #expect(throws: (any Error).self) { try runtime.perform("forge", inputs: [:], scene: nil) }
        _ = try runtime.perform("cancel", inputs: [:], scene: nil)
        #expect {
            _ = try makeRuntime(methods)
        } throws: { error in
            String(describing: error).contains("network.streamJSON requires the network permission")
        }
        let denied = AdaScriptError.invalidManifest("The tool's requested permissions are unsupported or have not been granted.")
        #expect(throws: denied) {
            _ = try makeRuntime(methods, permissions: "\"network\"", grantPermissions: false)
        }
    }

    @Test func eventsStayWithTheirIssuingVMAndFailedCallbacksCommitNoJobs() throws {
        let runtime = try makeRuntime("""
            var pending;
            func start(editor) { pending = editor.network.getJSON("test", null); }
            func abort(editor) { start(editor); editor.system.cancel(42); }
            func onSystemEvent(editor, reply) {
                if (pending == reply["ticket"]) { status = reply["status"]; }
            }
            """, permissions: "\"network\"")
        defer { runtime.deactivate() }
        try runtime.activate()
        #expect(throws: (any Error).self) { try runtime.perform("abort", inputs: [:], scene: nil) }
        #expect(runtime.takeSystemRequests().isEmpty)
        _ = try runtime.perform("start", inputs: [:], scene: nil)
        let request = try #require(runtime.takeSystemRequests().first)
        #expect(request.operation == "network.getJSON")
        let ticket = try #require(request.ticket)
        let other = try makeRuntime("func onSystemEvent(editor, reply) { status = \"wrong\"; }", permissions: "\"network\"")
        defer { other.deactivate() }
        try other.activate()
        #expect(throws: (any Error).self) { try other.deliverSystemEvent(.init(ticket: ticket, status: .completed)) }
        try runtime.deliverSystemEvent(.init(ticket: ticket, status: .data, payload: .bytes(.init([0, 127, 255]))))
        #expect(runtime.values["status"] == .string("data"))
        try runtime.deliverSystemEvent(.init(ticket: ticket, status: .completed))
        #expect(runtime.values["status"] == .string("completed"))
        #expect(throws: (any Error).self) { try runtime.deliverSystemEvent(.init(ticket: ticket, status: .completed)) }
        _ = try runtime.perform("start", inputs: [:], scene: nil)
        let late = try #require(runtime.takeSystemRequests().first?.ticket)
        runtime.deactivate()
        #expect(throws: (any Error).self) { try runtime.deliverSystemEvent(.init(ticket: late, status: .data)) }
    }

    @Test func jsonIsDataOnlyAndPreservesIntegerRange() throws {
        let value = try AdaScriptSystemJSON.parse(#"{"number":9223372036854775807,"null":null,"text":"\u0410"}"#)
        #expect(value["number"] == .integer(.max))
        #expect(value["null"] == .null)
        #expect(value["text"] == .string("А"))
        for invalid in ["9223372036854775808", "1e999", "00", "null x", #"{"a":1,"a":2}"#, "[1,]", "false()", "NaN"] {
            #expect(throws: AdaScriptSystemJSON.Failure.self) { try AdaScriptSystemJSON.parse(invalid) }
        }
    }

    private func makeRuntime(
        _ methods: String,
        api: Int = 5,
        readOnly: Bool = false,
        permissions: String = "",
        grantPermissions: Bool = true
    ) throws -> AdaScriptToolRuntime {
        let source = AdaScriptSource(path: "Tool.ada", source: """
            @tool(id: "test.system", api: \(api), platforms: ["macos", "windows", "linux"], permissions: [\(permissions)])
            class Tool {
                @export var status = "";
                func activate(editor) { editor.addPanel(id: "main", title: "Test", location: "right", ui: "Panel.ui"); }
                \(methods)
            }
            """)
        let schema = try #require(AdaScriptSchemaParser.parseTools(sources: [source]).first)
        let grants = grantPermissions ? schema.permissions : []
        return try .init(sources: [source], schema: schema, grantedPermissions: grants, readOnlyTool: readOnly)
    }
}
