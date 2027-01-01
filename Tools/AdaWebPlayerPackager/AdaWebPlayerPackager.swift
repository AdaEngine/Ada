import AdaScriptCompilerCore
import Foundation

@main
enum AdaWebPlayerPackager {
    static func main() throws {
        let arguments = Array(CommandLine.arguments.dropFirst())
        let configuration: AdaScriptBuildContext.Configuration?
        if arguments.count == 3 {
            configuration = nil
        } else if arguments.count == 5, arguments[3] == "--configuration",
                  let value = AdaScriptBuildContext.Configuration(rawValue: arguments[4]) {
            configuration = value
        } else {
            throw AdaWebPlayerProjectError.invalid(
                "Usage: AdaWebPlayerPackager <player-template> <project-directory> <new-output-directory> [--configuration debug|release]"
            )
        }
        try AdaWebPlayerBundle.assemble(
            template: URL(fileURLWithPath: arguments[0], isDirectory: true),
            project: URL(fileURLWithPath: arguments[1], isDirectory: true),
            output: URL(fileURLWithPath: arguments[2], isDirectory: true),
            configuration: configuration
        ) { issue in
            FileHandle.standardError.write(Data((issue.description + "\n").utf8))
        }
        print("Exported Web Player bundle to \(arguments[2])")
    }
}
