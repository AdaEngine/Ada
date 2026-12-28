/// One pending Play build per workspace. A newer request supersedes a slower
/// one even if the earlier compiler invocation has already finished.
@MainActor
final class MobileEditorPlayPreparation {
    private var pending: Task<EditorAdaScriptProjectBuildArtifact, Error>?

    func cancel() {
        pending?.cancel()
        pending = nil
    }

    func run(
        _ prepare: @escaping @MainActor () async throws -> EditorAdaScriptProjectBuildArtifact
    ) async throws -> EditorAdaScriptProjectBuildArtifact {
        try Task.checkCancellation()
        pending?.cancel()
        let request = Task {
            try Task.checkCancellation()
            return try await prepare()
        }
        pending = request
        let result = await withTaskCancellationHandler {
            await request.result
        } onCancel: {
            request.cancel()
        }
        guard pending == request else { throw CancellationError() }
        pending = nil
        try Task.checkCancellation()
        return try result.get()
    }
}
