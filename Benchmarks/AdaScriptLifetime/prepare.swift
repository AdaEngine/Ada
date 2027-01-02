import AdaScriptCompilerCore
import Foundation

// Compile exactly the authored input used by the corresponding host. The game VM
// takes the original source through AdaScriptPlugin during its startup instead.
let arguments = CommandLine.arguments
let input = URL(fileURLWithPath: arguments[2])
let source = AdaScriptCompilerSource(
    path: input.lastPathComponent,
    source: try String(contentsOf: input, encoding: .utf8)
)
let prepared: String
if arguments[1] == "aot" {
    let chunks = try AdaScriptNativeSourceBuilder.prepare(sources: [source], constructors: [:])
    prepared = chunks.map(\.source).joined(separator: "\n")
} else {
    let chunks = try AdaScriptContractReport.prepare([source], mode: .auto)
    prepared = chunks.map { AdaScriptTypeAnnotationLowerer.lower(source: $0.source) }.joined(separator: "\n")
}
try prepared.write(toFile: arguments[3], atomically: true, encoding: .utf8)
