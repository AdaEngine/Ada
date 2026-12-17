import Foundation
import MCP

@MainActor
enum EditorCinematicCommands {
    static func run(_ action: String, arguments: [String: Value], workspace: EditorViewModel) throws -> String {
        let job = workspace.movieMaker
        if action == "status" || action == "cancel" {
            if let rawID = arguments["jobID"]?.stringValue {
                guard let id = UUID(uuidString: rawID), job.jobID == id else { throw EditorCinematicSequence.Failure.staleRevision }
            } else if action == "cancel" { throw EditorCinematicSequence.Failure.staleRevision }
            if action == "cancel" { job.cancel() }
            var status: [String: Any] = ["phase": job.phase.rawValue, "savedFrames": job.savedFrames, "totalFrames": job.totalFrames]
            status["jobID"] = job.jobID?.uuidString
            status["output"] = job.outputURL?.path
            status["framesDirectory"] = job.framesDirectory?.path
            status["error"] = job.errorMessage
            if let output = job.outputMedia { status["media"] = try JSONSerialization.jsonObject(with: JSONEncoder().encode(output)) }
            if let metadata = job.metadata, job.framesDirectory != nil {
                status["capture"] = try JSONSerialization.jsonObject(with: JSONEncoder().encode(metadata))
            }
            return try json(status)
        }
        let document: EditorSceneDocument?
        if let path = arguments["path"]?.stringValue {
            document = workspace.workbench.openDocuments.compactMap { item in
                if case let .scene(scene) = item, scene.relativePath == path { return scene }
                return nil
            }.first
        } else { document = workspace.workbench.activeSceneDocument }
        guard let document, let model = document.sceneModel, !document.isLoading else { throw EditorCinematicSequence.Failure.unavailable }
        let revision = EditorAgentSceneToolService.revision(for: document.content)
        let sequences = model.cinematics ?? []
        switch action {
        case "get":
            return try json(["path": document.relativePath, "revision": revision,
                             "sequences": JSONSerialization.jsonObject(with: JSONEncoder().encode(sequences))])
        case "apply":
            guard let raw = arguments["sequence"], let expectedRevision = arguments["expectedRevision"]?.stringValue else {
                throw EditorCinematicSequence.Failure.invalidTimeline
            }
            let sequence = try JSONDecoder().decode(EditorCinematicSequence.self, from: JSONEncoder().encode(raw))
            let updated = try workspace.saveCinematic(sequence, into: document, revision: expectedRevision)
            guard workspace.workbench.saveDocument(.scene(updated)) else { throw EditorMovieMakerError.saveFailed }
            return try json(["path": updated.relativePath, "revision": EditorAgentSceneToolService.revision(for: updated.content), "sequenceID": sequence.id])
        case "start":
            let id = arguments["sequenceID"]?.stringValue
            guard let sequence = id == nil ? sequences.first : sequences.first(where: { $0.id == id }),
                  let profile = EditorMovieProfiles.Preset(rawValue: arguments["profile"]?.stringValue ?? "final") else {
                throw EditorCinematicSequence.Failure.unavailable
            }
            let time = try arguments["time"].map { value -> Double in
                try JSONDecoder().decode(Double.self, from: JSONEncoder().encode(value))
            }
            let jobID = try workspace.renderCinematic(sequence, document: document, preset: profile, name: arguments["name"]?.stringValue, previewTime: time)
            return try json(["jobID": jobID.uuidString, "phase": job.phase.rawValue, "sequenceID": sequence.id, "revision": revision, "profile": profile.rawValue])
        default: throw EditorCinematicSequence.Failure.unavailable
        }
    }

    private static func json(_ data: [String: Any]) throws -> String {
        try String(decoding: JSONSerialization.data(withJSONObject: data, options: [.sortedKeys]), as: UTF8.self)
    }
}
