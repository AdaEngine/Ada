import Foundation

// Use Ada Studio's dependency order and lowering passes. The host supplies
// spatial input and presentation instead of the window and ECS query loop.
let root = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
let entry = URL(fileURLWithPath: CommandLine.arguments[2])
let destination = URL(fileURLWithPath: CommandLine.arguments[3])
let roots = Array(CommandLine.arguments.dropFirst(4))
guard let paths = FileManager.default.enumerator(atPath: root.path), !roots.isEmpty else {
    throw CocoaError(.fileReadNoSuchFile)
}
var inputs = [AdaScriptCompilerSource]()
for case let path as String in paths where path.hasSuffix(".ada") {
    inputs.append(.init(path: path, source: try String(contentsOf: root.appendingPathComponent(path), encoding: .utf8)))
}
let graph = try AdaScriptModuleGraph(sources: inputs)
let order = try graph.order(roots: roots)
var output = AdaScriptStandardLibrary.source + "\nextern var __AdaTask; extern var __adaAwait; extern var Tasks; extern var Saves; extern var __adaComponentFactory;\n"
for path in order {
    guard let source = inputs.first(where: { $0.path == path }), let module = graph.modules[path] else { throw CocoaError(.fileReadCorruptFile) }
    let body = AdaScriptImportLowering.lower(source: source.source, tree: module.tree, stripTests: true)
    let typed = AdaScriptTypeAnnotationLowerer.lower(source: AdaScriptQueryLowerer.lower(source: body))
    let lowered = AdaScriptComponentLowerer.lower(source: typed, schemas: try AdaScriptSchemaParser.parse(sources: [source]))
    output += "\n// \(path)\n" + AdaScriptMathLowerer.lower(source: lowered) + "\n"
}
output += AdaScriptMathLowerer.lower(source: try String(contentsOf: entry, encoding: .utf8))
try output.write(to: destination, atomically: true, encoding: .utf8)
