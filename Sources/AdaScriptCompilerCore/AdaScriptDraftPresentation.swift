import Foundation

/// A host's effective settings and immutable source revision. Shared by native
/// tools and the Web Player compiler bridge. Never reads files or runs scripts.
public struct AdaScriptDraftPresentation: Sendable {
    private let revision: String
    private let root: String
    private let typeMode: AdaScriptTypeCheckingMode
    private let contracts: AdaScriptContractMode
    private let entry: [String]
    private let plugins: [String]

    public init(
        revision: String,
        root: String,
        typeMode: AdaScriptTypeCheckingMode,
        contracts: AdaScriptContractMode,
        entry: [String],
        plugins: [String]
    ) {
        self.revision = revision
        self.root = root
        self.typeMode = typeMode
        self.contracts = contracts
        self.entry = entry
        self.plugins = plugins
    }

    public func context(
        _ facts: AdaScriptDraftAnalysis, symbol: String, conditions: String, examples: [[String: String]]
    ) throws -> String {
        guard symbol.utf8.count <= 256, conditions.utf8.count <= 768, examples.count <= 8,
              examples.allSatisfy({ item in
                  guard let input = item["input"], let expected = item["expected"] else {
                      return false
                  }
                  return item.count == 2 && input.utf8.count + expected.utf8.count <= 128
              }) else { throw AdaScriptContractReport.Failure(description: "Invalid or oversized context request.") }
        let schemas = facts.metadata?.schemas ?? []
        let parts = symbol.split(separator: ".", omittingEmptySubsequences: false)
        let matches = schemas.filter { schema in
            symbol.isEmpty || schema.name == symbol || schema.id == symbol || schema.aliases.contains(symbol)
                || schema.fields.contains { $0.name == symbol || schema.name + "." + $0.name == symbol }
        }
        let functions = facts.functions.filter { $0.name == symbol && $0.visibility == .public }.map { function in
            if let signature = function.lifetimeSignature { return signature }
            let parameters = function.parameters.map { $0.name + ": " + ($0.declaredType?.displayName ?? "unknown") }
            return function.name + "(" + parameters.joined(separator: ", ") + ") -> " + (function.returnType?.displayName ?? "unknown")
        }
        let environment = AdaScriptTypeEnvironment.standard
        var api = functions
        if let function = environment.functions[symbol] {
            api.append(symbol + "(" + function.parameters.map(\.displayName).joined(separator: ", ") + ") -> " + function.returnType.displayName)
        }
        if parts.count == 2, let member = environment.members[String(parts[0])]?[String(parts[1])] {
            api.append(member.detail ?? "\(symbol): \(member.type.displayName)")
        }
        let count = matches.count + api.count
        let catalog = try AdaScriptAgentSchemaCatalog.encoded(schemas: Array(matches.prefix(8)))
        let data = try JSONSerialization.jsonObject(with: catalog) as? [String: Any]
        var items = data?["schemas"] as? [[String: Any]] ?? []
        if parts.count == 2, let field = parts.last, !symbol.isEmpty {
            for index in items.indices where items[index]["name"] as? String == String(parts[0]) {
                let fields = items[index]["fields"] as? [[String: Any]] ?? []
                items[index]["fields"] = fields.filter { $0["name"] as? String == String(field) }
                items[index].removeValue(forKey: "defaultPayload")
            }
        }
        var enabled = facts.contracts.enabledPaths
        var clauses = facts.contracts.declarations[symbol] ?? []
        let totalClauses = clauses.count
        var result: [String: Any] = [
            "contracts": contracts.rawValue, "contractSupport": true,
            "revision": revision, "sourceRoot": root, "typeMode": typeMode.rawValue,
            "entry": entry,
            "plugins": plugins, "symbol": symbol,
            "resolution": symbol.isEmpty ? "overview" : count == 0 ? "missing" : count > 1 ? "ambiguous" : "found",
            "status": facts.findings.contains(where: \.blocking) ? "partial" : "static",
            "prerequisite": facts.findings.first(where: \.blocking)?.message ?? "",
            "rules": "Pass values to pure rules. Keep row and component views inside the loop. Write back once. Declare @access for opaque queries.",
            "requested": ["conditions": conditions, "examples": examples] as [String: Any],
            "testSupport": "Confirm requested rules with @test and expectEqual(actual, expected). Run editor.test.start separately.",
            "scope": "Source schemas and public functions, standard API. Check native registrations with editor.components.describe.",
            "followUp": "Request Type.field or a function name. Check complete drafts with editor.adascript.check before editing.",
        ]
        while true {
            result["checkedFiles"] = enabled
            result["clauses"] = clauses
            result["schemas"] = items
            result["api"] = api
            result["truncated"] = items.count + api.count < count || enabled.count < facts.contracts.enabledPaths.count || clauses.count < totalClauses
            let json = try encode(result)
            if json.utf8.count <= 4096 {
                return json
            }
            if !enabled.isEmpty {
                enabled.removeLast(max(1, enabled.count / 2))
            } else if !clauses.isEmpty {
                clauses.removeLast()
            } else if !items.isEmpty {
                items.removeLast()
            } else if !api.isEmpty {
                api.removeLast()
            } else {
                throw AdaScriptContractReport.Failure(description: "Context exceeds 4096 bytes. Request a shorter symbol or inspect project configuration.")
            }
        }
    }

    public func report(original: AdaScriptDraftAnalysis, draft: AdaScriptDraftAnalysis) throws -> String {
        let prior = Set(original.findings)
        // Preserve source order within each group. Old warnings must not crowd out new errors.
        var groups = Array(repeating: [AdaScriptDraftAnalysis.Finding](), count: 4)
        for finding in draft.findings {
            let priority = (prior.contains(finding) ? 2 : 0) + (finding.blocking ? 0 : 1)
            if groups[priority].count < 100 { groups[priority].append(finding) }
        }
        var findings = groups.joined().prefix(100).map { issue -> [String: Any] in
            var value: [String: Any] = [
                "category": issue.category, "message": issue.message, "hint": issue.hint,
                "severity": issue.blocking ? "error" : "warning", "existing": prior.contains(issue),
            ]
            if let path = issue.path { value["path"] = path.hasPrefix("Libraries/") ? path : root + "/" + path }
            if let range = issue.range {
                value["range"] = [
                    "start": ["line": range.start.line, "character": range.start.utf16Column],
                    "end": ["line": range.end.line, "character": range.end.utf16Column],
                ]
            }
            return value
        }
        let systems = draft.metadata?.systemCapabilities ?? []
        var access = systems.prefix(64).map { system -> [String: Any] in
            let queries = system.queryUsage.map { usage -> [String: Any] in
                [
                    "query": usage.propertyName, "reads": usage.reads.sorted(), "writes": usage.writes.sorted(),
                    "opaque": usage.isOpaque, "requiresExplicitAccess": usage.isOpaque,
                ]
            }
            return ["system": system.systemName, "deferredCommands": system.usesDeferredCommands, "queries": queries]
        }
        var result: [String: Any] = [
            "contracts": contracts.rawValue,
            "unverified": draft.contracts.findings.filter { !$0.blocking }.count,
            "revision": revision, "status": draft.findings.contains(where: \.blocking) ? "blocked" : "static",
            "performed": ["imports", "delimiters", "schemas", "types", "lint"] + (contracts == .off ? [] : ["contracts"]),
            "omitted": ["full compilation", "native setup", "runtime", "tests"]
                + (contracts == .off ? ["contracts"] : []) + (draft.metadata == nil ? ["access", "schema type registration"] : []),
            "truncated": findings.count < draft.findings.count || access.count < systems.count,
            "findings": findings, "access": access,
        ]
        while true {
            result["findings"] = findings
            result["access"] = access
            let json = try encode(result)
            if json.utf8.count <= 28_000 {
                return json
            }
            result["truncated"] = true
            if !access.isEmpty {
                access.removeLast(max(1, access.count / 2))
            } else if !findings.isEmpty {
                findings.removeLast(max(1, findings.count / 4))
            } else {
                throw AdaScriptContractReport.Failure(description: "Draft report exceeds transport limits.")
            }
        }
    }

    private func encode(_ object: [String: Any]) throws -> String {
        let data = try JSONSerialization.data(withJSONObject: object, options: [.sortedKeys, .withoutEscapingSlashes])
        guard let text = String(data: data, encoding: .utf8) else { throw AdaScriptContractReport.Failure(description: "Invalid draft encoding.") }
        return text
    }
}
