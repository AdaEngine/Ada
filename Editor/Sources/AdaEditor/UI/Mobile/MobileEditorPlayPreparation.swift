/// One pending Play build per workspace. A newer request supersedes a slower
/// one even if the earlier compiler invocation has already finished.
@MainActor
final class MobileEditorPlayPreparation {
    private var pending: Task<EditorAdaScriptProjectBuildArtifact, Error>?
    private var isPreview = false

    func cancelPreview() {
        if isPreview { cancel() }
    }

    func cancel() {
        pending?.cancel()
        pending = nil
        isPreview = false
    }

    func run(
        preview: Bool = false,
        _ prepare: @escaping @MainActor () async throws -> EditorAdaScriptProjectBuildArtifact
    ) async throws -> EditorAdaScriptProjectBuildArtifact {
        try Task.checkCancellation()
        pending?.cancel()
        let request = Task {
            try Task.checkCancellation()
            return try await prepare()
        }
        pending = request
        isPreview = preview
        let result = await withTaskCancellationHandler {
            await request.result
        } onCancel: {
            request.cancel()
        }
        guard pending == request else { throw CancellationError() }
        pending = nil
        isPreview = false
        try Task.checkCancellation()
        return try result.get()
    }
}
