import GravityLanguageCore
import Testing

@Suite("Desktop plugin authoring")
struct SystemPluginLanguageTests {
    @Test func editorOffersTheSharedSignaturesOnlyOnTheVersionedContext() throws {
        let service = GravityLanguageService()
        let header = """
            @tool(id: "test.author", api: 5, platforms: ["windows"], permissions: ["network", "workspace.read", "process", "sockets", "native", "speech"])
            class Tool {
                func run(editor) {
            """
        for (family, member, permission) in [
            ("files", "read", "workspace.read"), ("network", "getJSON", "network"),
            ("process", "spawn", "process"), ("sockets", "connect", "sockets"), ("native", "open", "native"),
            ("json", "parse", "no additional permission"), ("system", "supports", "no additional permission"),
            ("bytes", "of", "no additional permission"), ("speech", "preview", "speech")
        ] {
            let prefix = "editor.\(family)."
            let text = header + "\n" + prefix + member + "(42);\n}\n}"
            let position = GravitySourcePosition(line: 3, utf16Column: prefix.utf16.count)
            let completion = try #require(service.completions(text: text, position: position).first { $0.label == member })
            #expect(completion.detail.contains("Studio API 5"))
            #expect(completion.detail.contains(permission))
            #expect(completion.detail.contains("Windows"))
            let hover = try #require(service.hover(text: text, position: .init(line: 3, utf16Column: prefix.utf16.count + 1)))
            #expect(hover.contents == completion.detail)
            #expect(service.analyze(text: text).diagnostics.contains { $0.message.contains("expects") })
        }
    }
}
