import Observation

/// Owns expensive runtime preparation independently of declarative view rebuilds.
/// Restart creates a fresh script runtime; ordinary redraws retain the current one.
@MainActor
@Observable
final class EditorAdaScriptProjectRuntimeSession {
    private let artifact: EditorAdaScriptProjectBuildArtifact
    private let previewCapture: EditorProjectPreviewCapture?
    @ObservationIgnored private var pausedForCover = false
    private(set) var playback: EditorGameWindowControls?
    private(set) var view: EditorAdaScriptProjectRuntimeView

    init(artifact: EditorAdaScriptProjectBuildArtifact, previewCapture: EditorProjectPreviewCapture? = nil, mobileControls: Bool = false) throws {
        self.artifact = artifact
        self.previewCapture = previewCapture
        let controls = mobileControls ? EditorGameWindowControls(projectSize: .zero) : nil
        self.playback = controls
        self.view = try EditorAdaScriptProjectRuntimeView(artifact: artifact, controls: controls, previewCapture: previewCapture)
    }

    func setPreviewVisible(_ visible: Bool) {
        previewCapture?.isPreviewVisible = visible
        guard let playback, playback.isReady else {
            return
        }
        if !visible && !playback.isPaused {
            pausedForCover = true
            playback.togglePause()
        } else if visible && pausedForCover {
            pausedForCover = false
            if playback.isPaused { playback.togglePause() }
        }
    }

    func restart() throws {
        let controls = playback.map { _ in EditorGameWindowControls(projectSize: .zero) }
        let freshView = try EditorAdaScriptProjectRuntimeView(artifact: artifact, controls: controls, previewCapture: previewCapture)
        playback?.finish()
        pausedForCover = false
        playback = controls
        view.performanceSession.stop()
        view = freshView
    }
}
