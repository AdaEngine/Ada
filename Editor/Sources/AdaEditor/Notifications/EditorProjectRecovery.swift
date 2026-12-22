import Foundation

/// Scoped to a single SwiftPM invocation and the workspace steps it awaits.
enum EditorRecoveryOption: Sendable, Equatable {
    case bypassCache
    case visualCpp

    @TaskLocal static var current: CommandOptions?

    enum CommandOptions: Sendable {
        case bypassCache
        case environment([String: String])

        func apply(to command: inout EditorProcessCommand) {
            switch self {
            case .bypassCache:
                guard let subcommand = command.arguments.first, ["package", "build"].contains(subcommand) else {
                    return
                }
                command.arguments.insert("--disable-dependency-cache", at: 1)
                command.displayName = ([URL(fileURLWithPath: command.executablePath).lastPathComponent] + command.arguments).joined(separator: " ")
            case .environment(let overrides):
                command.environment = EditorHostTools.mergedEnvironment(overrides, inheriting: command.environment)
            }
        }
    }

    /// The supported Windows Swift 6.3.1 host uses VS 2022 x64. Never execute a path from a diagnostic.
    static var visualCppDirectory: URL? {
        #if os(Windows) && arch(x86_64)
        let manager = FileManager.default
        for key in ["ProgramFiles(x86)", "ProgramFiles"] {
            guard let base = EditorHostTools.environmentValue(key) else {
                continue
            }
            for edition in ["BuildTools", "Community", "Professional", "Enterprise"] {
                let root = URL(fileURLWithPath: base).appendingPathComponent("Microsoft Visual Studio/2022/\(edition)/VC")
                let directory = root.appendingPathComponent("Auxiliary/Build", isDirectory: true)
                guard manager.fileExists(atPath: directory.appendingPathComponent("vcvars64.bat").path) else {
                    continue
                }
                let tools = root.appendingPathComponent("Tools/MSVC")
                let versions = (try? manager.contentsOfDirectory(atPath: tools.path)) ?? []
                for version in versions where version.hasPrefix("14.44.") {
                    let required = ["include/yvals_core.h", "lib/x64/msvcprt.lib", "bin/Hostx64/x64/cl.exe", "bin/Hostx64/x64/link.exe"]
                    let installed = tools.appendingPathComponent(version)
                    if required.allSatisfy({ manager.fileExists(atPath: installed.appendingPathComponent($0).path) }) {
                        return directory
                    }
                }
            }
        }
        #endif
        return nil
    }

    static func visualCppOptions() async -> CommandOptions? {
        #if os(Windows) && arch(x86_64)
        guard let directory = visualCppDirectory, let system = EditorHostTools.environmentValue("SystemRoot") else {
            return nil
        }
        // vcvars selects matching SDK headers, linker and CRT. Only import toolchain variables.
        let allowed = [
            "PATH", "LIB", "LIBPATH", "INCLUDE", "VCTOOLSINSTALLDIR", "VCTOOLSVERSION", "WINDOWSSDKDIR",
            "WINDOWSSDKVERSION", "VCINSTALLDIR", "UNIVERSALCRTSDKDIR", "UCRTVERSION"
        ]
        let fields = allowed.flatMap { ["&&", "set", $0] }
        let command = EditorProcessCommand(
            executablePath: URL(fileURLWithPath: system).appendingPathComponent("System32/cmd.exe").path,
            arguments: ["/d", "/c", "call", "vcvars64.bat", "-vcvars_ver=14.44", ">nul"] + fields,
            workingDirectory: directory
        )
        let result = await EditorProcessRunner().run(command)
        guard result.succeeded else {
            return nil
        }
        var overrides: [String: String] = [:]
        for line in result.standardOutput.split(whereSeparator: \.isNewline) {
            let parts = line.split(separator: "=", maxSplits: 1)
            guard parts.count == 2, allowed.contains(parts[0].uppercased()) else {
                continue
            }
            overrides[String(parts[0])] = String(parts[1])
        }
        guard EditorHostTools.environmentValue("VCToolsVersion", in: overrides)?.hasPrefix("14.44.") == true,
              EditorHostTools.environmentValue("INCLUDE", in: overrides)?.lowercased().contains("ucrt") == true,
              EditorHostTools.environmentValue("LIB", in: overrides) != nil else {
                  return nil
              }
        return .environment(overrides)
        #else
        return nil
        #endif
    }
}

struct EditorProjectFailure: Equatable, Sendable {
    enum Step: Sendable { case resolve, describe, index, build }
    enum Cause: Equatable, Sendable { case cache(String?), compiler, other }
    let step: Step
    let cause: Cause
    let exitCode: Int32

    init(step: Step, result: EditorProcessResult) {
        self.step = step
        exitCode = result.exitCode
        guard !result.succeeded else {
            cause = .other
            return
        }
        let output = result.combinedOutput
        let lower = output.lowercased()
        if step != .resolve, lower.contains("error stl1000: unexpected compiler version, expected clang 22") {
            cause = .compiler
            return
        }
        let competing = [
            "authentication", "permission denied", "could not resolve host", "unable to access", "repository not found",
            "timed out", "connection refused", "failed to connect", "certificate", "could not read username"
        ]
        let lines = output.split(whereSeparator: \.isNewline)
        guard step != .describe, !competing.contains(where: lower.contains),
              let terminal = lines.last(where: { $0.contains("error:") || $0.contains("fatal:") })?
                .lowercased().replacingOccurrences(of: "\\", with: "/"),
              terminal.contains("not a git repository") || terminal.contains("corrupt") || terminal.contains("unreadable"),
              terminal.contains("cache/") || terminal.contains("caches/") || terminal.contains("/swiftpm/"),
              let path = terminal.components(separatedBy: "/repositories/").dropFirst().last else {
            cause = .other
            return
        }
        // Never echo arbitrary quoted fields. Correlate a simple SwiftPM identity
        // with the affected repository and omit ambiguous names and token formats.
        let package = lines.reversed().compactMap { line -> String? in
            guard line.hasPrefix("warning: '") else {
                return nil
            }
            let parts = line.split(separator: "'", maxSplits: 2)
            guard parts.count == 3, parts[2].hasPrefix(": skipping cache") else {
                return nil
            }
            let name = String(parts[1])
            let identity = name.lowercased()
            guard name.count <= 24, name.first?.isLetter == true,
                  name.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-") }),
                  !["token", "secret", "password", "akia", "sk-"].contains(where: identity.hasPrefix),
                  path == identity || path.hasPrefix(identity + "-") || path.hasPrefix(identity + "'") else {
                return nil
            }
            return name
        }.first
        cause = .cache(package)
    }

    @MainActor var remedy: EditorRecoveryOption? {
        switch cause {
        case .cache: .bypassCache
        case .compiler: EditorRecoveryOption.visualCppDirectory == nil ? nil : .visualCpp
        case .other: nil
        }
    }

    @MainActor var title: String {
        if case .cache(let name?) = cause {
            return L10n.text("Could not fetch \(name)")
        }
        switch step {
        case .resolve: return L10n.tr("Could not fetch dependencies")
        case .describe: return L10n.tr("Could not read the package description")
        case .index: return L10n.tr("Could not build the workspace index")
        case .build: return L10n.tr("Could not build the project")
        }
    }

    @MainActor func advice(hasToolset: Bool) -> String {
        switch cause {
        case .cache:
            L10n.tr("Git could not read the shared cache. Retry from the server without deleting the cache.")
        case .compiler:
            if hasToolset {
                L10n.tr("The installed MSVC requires a newer Clang. Try MSVC 14.44 for this run.")
            } else {
                L10n.tr("MSVC requires a newer Clang. Install MSVC 14.44 or select a compatible Swift toolchain.")
            }
        case .other:
            L10n.text("The command exited with code \(exitCode). Check the first error in the log.")
        }
    }

    @MainActor var request: String {
        let diagnostic = cause == .compiler ? "STL1000" : advice(hasToolset: false)
        return "\(title). \(diagnostic)\n" + L10n.tr("Investigate in this project, apply the smallest fix and rerun the failing check. Report the result.")
    }
}

extension SwiftPMBootstrapResult {
    var failedStep: (EditorProjectFailure.Step, EditorProcessResult)? {
        if !resolveResult.succeeded {
            return (.resolve, resolveResult)
        }
        if !describeResult.succeeded {
            return (.describe, describeResult)
        }
        if let indexBuildResult, !indexBuildResult.succeeded {
            return (.index, indexBuildResult)
        }
        return nil
    }
}
