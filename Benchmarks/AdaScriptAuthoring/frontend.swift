import AdaScriptCompilerCore
import Dispatch
import Foundation

func measure(_ label: String, _ work: () throws -> Int) rethrows {
  let check = try work()
  for _ in 0..<4 {
    let value = try work()
    precondition(value == check)
  }
  for i in 1...51 {
    let start = DispatchTime.now().uptimeNanoseconds
    let n = try work()
    let ns = DispatchTime.now().uptimeNanoseconds - start
    precondition(n == check)
    print("\(label),\(i),\(Double(ns) / 1e6),\(n)")
  }
}

func lint(_ input: [AdaScriptCompilerSource]) -> Int {
  input.reduce(0) { $0 + AdaScriptLinter.lint(source: $1.source).count }
}
func schemaCalls(_ s: [AdaScriptCompilerSource]) throws -> Int {
  var count = try AdaScriptSchemaParser.parse(sources: s).count
  count += try AdaScriptSchemaParser.parseNetworkCommands(sources: s).count
  count += try AdaScriptSchemaParser.parseResourceBindings(sources: s).count
  count += try AdaScriptSchemaParser.parseRemoteCommandBindings(sources: s).count
  count += try AdaScriptSchemaParser.parseRPCMethodBindings(sources: s).count
  count += try AdaScriptSchemaParser.parseSystemCapabilities(sources: s).count
  return count
}
let arena = "Editor/Tests/AdaEditorTests/Fixtures/MedievalArena/Sources/"
let paths = try FileManager.default.contentsOfDirectory(atPath: arena).sorted().filter {
  $0.hasSuffix(".ada")
}.map { arena + $0 }
print("case,iteration,ms,result")
for (name, files) in [
  ("starter", ["Editor/WebUI/assets/starter/ThirdPerson.ada"]), ("arena", paths),
] {
  let s = try files.map {
    AdaScriptCompilerSource(
      path: URL(fileURLWithPath: $0).lastPathComponent,
      source: try String(contentsOfFile: $0, encoding: .utf8)
    )
  }
  measure("\(name).lex") {
    s.reduce(0) { partial, f in
      var lexer = AdaScriptAnalysisLexer(source: f.source)
      return partial + lexer.lex().count
    }
  }
  measure("\(name).lint") { lint(s) }
  measure("\(name).analyze") { AdaScriptAnalyzer.analyze(sources: s).typeIssues.count }
  try measure("\(name).catalog") { try AdaScriptAgentSchemaCatalog.encoded(sources: s).count }
  try measure("\(name).schema") { try AdaScriptSchemaParser.parse(sources: s).count }
  let serial = try await AdaScriptDraftAnalysis.analyze(sources: s, mode: .dynamic, parallel: false)
  let parallel = try await AdaScriptDraftAnalysis.analyze(sources: s, mode: .dynamic)
  precondition(serial.findings == parallel.findings, "Parallel diagnostics differ")
  let metadata = try AdaScriptSchemaParser.runtimeMetadata(sources: s)
  let equal =
    try metadata.schemas == AdaScriptSchemaParser.parse(sources: s)
    && metadata.networkCommands == AdaScriptSchemaParser.parseNetworkCommands(sources: s)
    && metadata.resourceBindings == AdaScriptSchemaParser.parseResourceBindings(sources: s)
    && metadata.remoteCommandBindings
      == AdaScriptSchemaParser.parseRemoteCommandBindings(sources: s)
    && metadata.rpcMethodBindings == AdaScriptSchemaParser.parseRPCMethodBindings(sources: s)
    && metadata.systemCapabilities == AdaScriptSchemaParser.parseSystemCapabilities(sources: s)
  precondition(equal, "Runtime metadata differs from individual products")
  try measure("\(name).shared") {
    let facts = try AdaScriptSchemaParser.runtimeMetadata(sources: s)
    return facts.schemas.count + facts.networkCommands.count + facts.resourceBindings.count
      + facts.remoteCommandBindings.count + facts.rpcMethodBindings.count
      + facts.systemCapabilities.count
  }
  try measure("\(name).six") { try schemaCalls(s) }
  try measure("\(name).prepare") {
    try AdaScriptNativeSourceBuilder.prepare(sources: s, constructors: [:]).reduce(0) {
      $0 + $1.source.utf8.count
    }
  }
  if name == "arena" {
    let reference = s.map { AdaScriptLinter.lint(source: $0.source) }
    measure("arena.lint4") {
      DispatchQueue.concurrentPerform(iterations: s.count) { i in
        precondition(AdaScriptLinter.lint(source: s[i].source) == reference[i])
      }
      return reference.reduce(0) { $0 + $1.count }
    }
  }
}
