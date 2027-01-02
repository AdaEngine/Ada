import AdaScriptCompilerCore
import Testing

@Suite("System plugin signatures")
struct SystemPluginCatalogTests {
    @Test func everyFamilyChecksSignaturesBeforeActivation() {
        for (valid, invalid) in [
            ("system.supports(\"process.run\")", "system.supports(1)"),
            ("json.parse(\"true\")", "json.parse(1)"),
            ("bytes.pack(8, 4, \"le\")", "bytes.pack(\"8\", 4, \"le\")"),
            ("files.read(\"notes\", \"a\")", "files.read(7, \"a\")"),
            ("network.getJSON(\"model\", null)", "network.getJSON(false, null)"),
            ("sockets.connect(\"peer\")", "sockets.connect(4)"),
            ("process.spawn(\"cli\", [\"ok\"])", "process.spawn(1, [\"ok\"])"),
            ("native.open(\"clip\")", "native.open(0)"),
            ("speech.preview(\"ok\")", "speech.preview(true)")
        ] {
            #expect(analyze(valid).typeIssues.isEmpty, "\(valid)")
            #expect(analyze(invalid).typeIssues.contains { $0.kind == .argumentType }, "\(invalid)")
        }
        #expect(!analyze("files.read(\"notes\")").typeIssues.isEmpty)
        #expect(!analyze("process.spawn(\"cli\", [])", permissions: "").typeIssues.isEmpty)
        #expect(!analyze("files.read(\"notes\", \"a\")", api: 4).typeIssues.isEmpty)
        #expect(!analyze("native.open(\"clip\")", platform: "macos").typeIssues.isEmpty)
    }

    private func analyze(
        _ call: String,
        api: Int = 5,
        permissions: String = #""workspace.read", "network", "process", "sockets", "native", "speech""#,
        platform: String = "windows"
    ) -> AdaScriptSourceAnalysis {
        AdaScriptAnalyzer.analyze(source: """
            @tool(id: "test.system", api: \(api), platforms: ["\(platform)"], permissions: [\(permissions)])
            class Tool { func run(editor) { var value = editor.\(call); } }
            """)
    }
}
