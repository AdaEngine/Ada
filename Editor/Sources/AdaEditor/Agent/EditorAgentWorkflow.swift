import Crypto

/// Data proposed by Ada AI. No action, project path, or outcome can be assigned by the model.
import Foundation

struct EditorAgentWorkflowProposal: Codable, Equatable, Sendable {
    enum Kind: String, Codable, Hashable, Sendable {
        case goal
        case playtest
        case assets
    }

    struct AssetRole: Codable, Equatable, Sendable {
        let title: String
        let query: String
        let needsPrimary: Bool?
    }

    struct Assertion: Codable, Equatable, Sendable {
        let title: String
        let checkpoint: String
        let path: [String]
        let expected: EditorCloudValue

        var isValid: Bool {
            guard EditorAgentWorkflowProposal.isText(title, limit: 180), EditorAgentWorkflowProposal.isText(checkpoint, limit: 80),
                (1...12).contains(path.count), path.allSatisfy({ EditorAgentWorkflowProposal.isText($0, limit: 120) })
            else {
                return false
            }
            switch expected {
            case .string(let value): return value.utf8.count <= 256
            case .number, .integer, .bool, .null: return true
            default: return false
            }
        }
    }

    struct Scenario: Codable, Equatable, Sendable {
        let arguments: EditorCloudValue
        let assertions: [Assertion]
    }

    let kind: Kind
    let title: String
    let summary: String?
    let steps: [String]?
    let assumptions: [String]?
    let outOfScope: [String]?
    let roles: [AssetRole]?
    let scenario: Scenario?

    static func decode(_ data: Data) -> Self? {
        guard data.count <= 16_384, let value = try? JSONDecoder().decode(Self.self, from: data),
            isText(value.title, limit: 140), value.summary.map({ isText($0, limit: 800) }) != false
        else {
            return nil
        }
        switch value.kind {
        case .goal:
            guard value.summary != nil, validList(value.steps, min: 1, max: 8),
                validList(value.assumptions, min: 0, max: 4), validList(value.outOfScope, min: 0, max: 4),
                value.roles == nil, value.scenario == nil
            else {
                return nil
            }
        case .playtest:
            guard validList(value.steps, min: 1, max: 8), value.roles == nil else {
                return nil
            }
            if let scenario = value.scenario {
                guard !scenario.arguments.object.isEmpty, (1...8).contains(scenario.assertions.count),
                    scenario.assertions.allSatisfy(\.isValid)
                else {
                    return nil
                }
            }
        case .assets:
            guard let roles = value.roles, (1...4).contains(roles.count), value.scenario == nil,
                roles.allSatisfy({ isText($0.title, limit: 100) && isText($0.query, limit: 180) })
            else {
                return nil
            }
        }
        return value
    }

    private static func validList(_ list: [String]?, min: Int, max: Int) -> Bool {
        let values = list ?? []
        return (min...max).contains(values.count) && values.allSatisfy { isText($0, limit: 300) }
    }

    private static func isText(_ text: String, limit: Int) -> Bool {
        !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && text.utf8.count <= limit
    }
}
struct EditorAgentWorkflowRecord: Codable, Equatable, Identifiable, Sendable {
    enum Status: String, Codable, Sendable {
        case pending, running, completed, blocked, deferred, interrupted, dismissed
    }

    enum ManualResult: String, Codable, CaseIterable, Sendable {
        case unchecked, works, issue
    }

    struct AssertionResult: Codable, Equatable, Sendable {
        enum Outcome: String, Codable, Sendable {
            case passed, failed, unverified
        }

        let title: String
        let checkpoint: String
        let expected: EditorCloudValue
        let actual: EditorCloudValue?
        let outcome: Outcome

        static func evaluate(_ check: EditorAgentWorkflowProposal.Assertion, snapshot: EditorCloudValue?) -> Self {
            // These are copied from the requested scenario, not observed in the game.
            var value = check.path.first == "label" || check.path.first == "t" ? nil : snapshot
            for key in check.path {
                if case .array(let items) = value, let index = Int(key), items.indices.contains(index) {
                    value = items[index]
                } else {
                    value = value?.object[key]
                }
            }
            return .init(
                title: check.title,
                checkpoint: check.checkpoint,
                expected: check.expected,
                actual: value,
                outcome: value.map { $0 == check.expected ? .passed : .failed } ?? .unverified
            )
        }
    }

    struct Asset: Codable, Equatable, Identifiable, Sendable {
        let id: UUID
        let title: String
        let author: String
        let license: String
        let listing: URL?
        let artworkID: UUID?
        let bytes: Int64?
        var version: String?
        var selected = false
        var note = ""

        func matches(_ listing: EditorAssetStoreClient.Asset) -> Bool {
            id == listing.id && listing.packageKind == .assetPack && title == listing.title
                && author == listing.authorName && license == listing.license && version == listing.version
                && bytes == listing.bytes && artworkID == listing.artwork.first
        }
    }

    struct ImportedChoice: Codable, Equatable, Sendable {
        let role: String
        let title: String
        let license: String
        let primary: Bool
        let note: String
        let paths: [String]
    }

    struct AssetGroup: Codable, Equatable, Sendable {
        var query: String
        var assets: [Asset]?
        var primary: UUID?
        var skipped = false
        var error: String?
    }

    let id: String
    let projectPath: String
    let sessionID: String
    let agentIdentity: String?
    var revision: String?
    let proposal: EditorAgentWorkflowProposal
    var status: Status = .pending
    var manualResults: [Int: ManualResult] = [:]
    var manualPlayActive: Bool?
    var reportedStep: Int?
    var updateSequence: UInt64?
    var committedActions: [String]?
    var assertionResults: [AssertionResult] = []
    var assetGroups: [AssetGroup] = []
    var importedPaths: [String] = []
    var importedFolder: String?
    var importReceipt: [ImportedChoice]?
    var error: String?
    var activeAsset: String?
    var receivedBytes: Int64?
    var totalBytes: Int64?

    init(id: String, projectURL: URL, sessionID: String, agentIdentity: String?, revision: String?, proposal: EditorAgentWorkflowProposal) {
        self.id = id
        projectPath = Self.canonicalPath(projectURL)
        self.sessionID = sessionID
        self.agentIdentity = agentIdentity
        self.revision = revision
        self.proposal = proposal
        assetGroups = (proposal.roles ?? []).map { .init(query: $0.query) }
    }

    func belongs(to project: URL, session: String, agent: String?) -> Bool {
        sessionID == session && agentIdentity == agent && projectPath == Self.canonicalPath(project)
    }

    func matchesSavedProject(_ project: URL) -> Bool {
        guard let revision else {
            return false
        }
        return revision == Self.savedRevision(project)
    }

    mutating func recordProgress(_ index: Int) -> Bool {
        guard proposal.kind == .goal, status == .running,
            index > (reportedStep ?? 0), (proposal.steps?.count ?? 0) >= index
        else {
            return false
        }
        reportedStep = index
        return true
    }

    var selectedAssetIDs: [UUID] {
        assetGroups.flatMap { group in
            group.skipped ? [] : (group.assets ?? []).filter(\.selected).map(\.id)
        }
    }

    func receipt(for paths: [String], in folder: String) -> [ImportedChoice] {
        zip(proposal.roles ?? [], assetGroups).flatMap { role, group -> [ImportedChoice] in
            guard !group.skipped else {
                return []
            }
            return (group.assets ?? []).filter(\.selected).map { asset in
                let assetFolder = asset.id.uuidString.lowercased()
                let files = paths.filter { path in
                    path.split(separator: "/").drop { $0 != folder }.dropFirst().first == Substring(assetFolder)
                }
                return .init(
                    role: role.title,
                    title: asset.title,
                    license: asset.license,
                    primary: group.primary == asset.id,
                    note: asset.note,
                    paths: files
                )
            }
        }
    }

    var canImportSelection: Bool {
        guard !selectedAssetIDs.isEmpty, let roles = proposal.roles, roles.count == assetGroups.count else {
            return false
        }
        return assetGroups.enumerated().allSatisfy { index, group in
            guard !group.skipped, roles[index].needsPrimary == true,
                let assets = group.assets, assets.contains(where: \.selected)
            else {
                return true
            }
            return assets.contains { $0.selected && $0.id == group.primary }
        }
    }

    mutating func recordCommittedAction(_ tool: String, path: String) {
        let operation = "\(tool) \(path)"
        guard operation.utf8.count <= 260, !operation.contains(where: \.isNewline) else {
            return
        }
        let previous = committedActions ?? []
        committedActions = Array((previous.filter { $0 != operation } + [operation]).suffix(16))
    }

    func planPrompt(retry: Bool) -> String {
        let steps = (proposal.steps ?? []).map { "- " + $0 }.joined(separator: "\n")
        let assumptions = (proposal.assumptions ?? []).joined(separator: "\n")
        let deferred = (proposal.outOfScope ?? []).joined(separator: "\n")
        let instruction =
            retry
            ? "Inspect the current project and prior tool outcomes. Resume this approved plan without replaying committed edits."
            : "Run this approved plan. Follow existing project permissions and report what you verified."
        let savedActions = retry ? (committedActions ?? []).suffix(8).joined(separator: "\n") : ""
        return """
            \(instruction)
            Previously committed tool actions (inspect files before retrying):
            \(savedActions)
            During this approved goal, report the current step using an ada-workflow fence containing {"step":1},
            with the 1-based position in the ordered plan. Report observed checks and errors in the usual tool receipts.
            Goal: \(proposal.title)
            \(proposal.summary ?? "")
            \(steps)
            Assumptions: \(assumptions)
            Out of scope: \(deferred)
            """
    }

    static func pinnedGoal(in events: [EditorAgentEvent]) -> Self? {
        guard let goal = events.reversed().compactMap(\.workflow).first(where: { $0.proposal.kind == .goal }) else {
            return nil
        }
        switch goal.status {
        case .running, .blocked, .interrupted:
            return goal
        case .pending:
            let latestContent = events.last { $0.kind == .message || $0.kind == .workflow }
            return latestContent?.workflow?.id == goal.id ? nil : goal
        case .completed, .dismissed, .deferred:
            return nil
        }
    }

    private static func canonicalPath(_ url: URL) -> String {
        url.resolvingSymlinksInPath().standardizedFileURL.path
    }

    /// The project manifest and saved project files participate. Session and cache files do not.
    static func savedRevision(_ projectURL: URL) -> String? {
        let root = projectURL.resolvingSymlinksInPath().standardizedFileURL
        let manifest = root.appendingPathComponent(".ada/project.json")
        guard let projectData = try? Data(contentsOf: manifest), projectData.count <= 1_048_576,
            let files = FileManager.default.enumerator(
                at: root,
                includingPropertiesForKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey, .contentModificationDateKey],
                options: [.skipsHiddenFiles, .skipsPackageDescendants]
            )
        else {
            return nil
        }
        var entries: [String] = []
        var visited = 0
        for case let file as URL in files {
            visited += 1
            guard visited <= 20_000 else {
                return nil
            }
            guard let info = try? file.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey, .contentModificationDateKey]) else {
                return nil
            }
            if info.isSymbolicLink == true {
                files.skipDescendants()
                continue
            }
            guard info.isRegularFile == true, file.path.hasPrefix(root.path + "/") else {
                continue
            }
            let name = String(file.path.dropFirst(root.path.count + 1))
            entries.append("\(name.utf8.count):\(name):\(info.fileSize ?? 0):\(info.contentModificationDate?.timeIntervalSinceReferenceDate ?? 0)")
        }
        var digest = SHA256()
        digest.update(data: projectData)
        for entry in entries.sorted() { digest.update(data: Data(entry.utf8)) }
        return digest.finalize().map { String(format: "%02x", $0) }.joined()
    }
}
enum EditorAgentWorkflowPrompt {
    static func guidance(canRunScenario: Bool) -> String {
        let scenario =
            canRunScenario
            ? "For a meaningful measurable scenario, add scenario with arguments for editor.play.run_scenario and assertions "
                + "array of {title,checkpoint,path:[key or zero-based array index],expected:scalar}. "
                + "Use a named snapshot and paths relative to its contents. Never report model estimates as observed results."
            : "This host offers manual guided Play. Omit scenario."
        return """
            [Native Studio chat]
            For a meaningful unanswered choice or an explicit design interview, use the existing a2ui fence and wait for an answer.
            Name the primary interview action continue and an optional skip action skip.
            For an explicit plan request or after a design interview, propose a goal and brief steps. Wait for Run plan before editing.
            After a substantial gameplay change, offer a short playtest with observable checks. \(scenario)
            For asset recommendations, offer search queries grouped by role. Studio verifies the listings and asks the user to select files.
            Do not include purchase commands, URLs or Store IDs in a proposal. A proposal does not authorize actions.
            In the final reply use at most one ```ada-workflow fenced JSON object per kind, on its own lines. Omit unused fields.
            Goal: {"kind":"goal","title":"A short goal","summary":"A playable outcome","steps":["One step"],"assumptions":["One decision"],"outOfScope":["A deferred item"]}
            Playtest: {"kind":"playtest","title":"Check the result","steps":["An observable check"]}
            Assets: {"kind":"assets","title":"Choose assets","roles":[{"title":"Environment","query":"sci-fi terminal","needsPrimary":false}]}
            """
    }
}
