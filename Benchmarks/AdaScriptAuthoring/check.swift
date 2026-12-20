import AdaScriptCompilerCore
import Foundation

let invalid = AdaScriptCompilerSource(
  path: "Conflicts.ada",
  source: """
    @component(id: "game.health", aliases: ["game.hp"]) struct Health { @export var hp = 5; }
    @component(id: "game.hp") struct Bar { @export var value = 5; }
    @network_command(id: "net.move") struct Move { @network_field(1) var x: Float = 0.0; }
    @network_command(id: "net.move") struct Dash { @network_field(1) var x: Float = 0.0; }
    """
)
func failure(_ action: () throws -> Void) throws -> AdaScriptSchemaError? {
  do {
    try action()
    return nil
  } catch let error as AdaScriptSchemaError {
    return error
  }
}
let dataFailure = try failure { _ = try AdaScriptSchemaParser.parse(sources: [invalid]) }
let networkFailure = try failure { _ = try AdaScriptSchemaParser.parseNetworkCommands(sources: [invalid]) }
let sharedFailure = try failure { _ = try AdaScriptSchemaParser.runtimeMetadata(sources: [invalid]) }
precondition(dataFailure == .duplicateName("game.hp") && networkFailure == .duplicateID("net.move"))
precondition(sharedFailure == dataFailure, "Schema conflicts must precede network command conflicts")
let path = CommandLine.arguments[1]
let file = try String(contentsOfFile: path, encoding: .utf8)
for source in [file.replacingOccurrences(of: "damage(5, 2)", with: "damage(5, \"two\")"), file] {
  let result = AdaScriptAnalyzer.analyze(source: source, path: "Damage.ada")
  if source == file {
    precondition(result.typeIssues.isEmpty)
  } else {
    precondition(result.typeIssues.map(\.kind) == [.argumentType])
  }
  print("issues", result.typeIssues.count)
  for issue in result.typeIssues {
    print(issue.kind, issue.range.start.line, issue.range.start, issue.message)
  }
  print("lint", AdaScriptLinter.lint(source: source).count)
}
try AdaScriptTypeAnnotationLowerer.lower(source: file).write(
  toFile: path + ".lowered",
  atomically: false,
  encoding: .utf8
)
let dir = "Editor/Tests/AdaEditorTests/Fixtures/MedievalArena/Sources/"
let input = try FileManager.default.contentsOfDirectory(atPath: dir).sorted().filter {
  $0.hasSuffix(".ada")
}.map {
  AdaScriptCompilerSource(path: $0, source: try String(contentsOfFile: dir + $0, encoding: .utf8))
}
for system in try AdaScriptSchemaParser.parseSystemCapabilities(sources: input) {
  for q in system.queryUsage {
    print(system.systemName, q.propertyName, "read", q.reads.sorted(), "write", q.writes.sorted(), "opaque", q.isOpaque)
  }
}
