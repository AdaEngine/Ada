import AdaEngine
import Foundation
import Observation

@Observable
@MainActor
final class EditorMovieMakerModel {
    enum Phase: String { case idle, preparing, recording, encoding, stopping, completed, cancelled, failed }
    var settings = EditorMovieMakerSettings()
    var isPresented = false
    private(set) var phase: Phase = .idle
    private(set) var savedFrames = 0
    private(set) var totalFrames = 0
    private(set) var errorMessage: String?
    private(set) var outputURL: URL?
    private(set) var jobID: UUID?
    private(set) var framesDirectory: URL?
    private(set) var metadata: MovieRecording?
    private(set) var encodedOutput = false
    private(set) var outputMedia: EditorMovieEncoder.Output?
    @ObservationIgnored private let recorder = MovieMaker()
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private let projectURL: URL?

    init(projectURL: URL? = nil) {
        self.projectURL = projectURL
        if let projectURL {
            do { settings = try EditorMovieMakerSettings.load(in: projectURL) }
            catch { errorMessage = L10n.text("Movie Maker settings could not be loaded: \(error.localizedDescription)") }
        }
    }

    deinit { task?.cancel() }

    var isBusy: Bool { phase == .preparing || phase == .recording || phase == .encoding || phase == .stopping }
    var progress: Float { totalFrames > 0 ? Float(savedFrames) / Float(totalFrames) : 0 }
    var validationMessage: String? {
        guard let projectURL else { return EditorMovieMakerError.noProject.message }
        do { _ = try settings.configuration(in: projectURL); return nil }
        catch let error as EditorMovieMakerError { return error.message }
        catch { return error.localizedDescription }
    }
    var statusText: String {
        switch phase {
        case .idle: L10n.text("Ready to record")
        case .preparing: L10n.text("Preparing the game…")
        case .recording: L10n.text("Recorded \(savedFrames) of \(totalFrames) frames")
        case .encoding: L10n.tr("Encoding movie…")
        case .stopping: L10n.text("Finishing the current frame…")
        case .completed: L10n.text("Movie saved · \(savedFrames) frames")
        case .cancelled: L10n.text("Recording cancelled. Completed frames were saved.")
        case .failed: L10n.text("Movie recording failed")
        }
    }

    func report(_ error: any Error) {
        phase = .failed
        switch error {
        case let error as EditorMovieMakerError: errorMessage = error.message
        case MovieMakerError.outputExists:
            errorMessage = L10n.text("A take already exists at this path. Choose another file name.")
        case MovieMakerError.noActiveCamera:
            errorMessage = EditorMovieMakerError.noScene.message
        case MovieMakerError.frameTimeout:
            errorMessage = L10n.text("The game frame took too long to render. Try recording again.")
        case MovieMakerError.unreadableFrame:
            errorMessage = L10n.text("The renderer could not read the movie frame.")
        case MovieMakerError.missingRenderWorld:
            errorMessage = L10n.text("The game needs a camera and a render pipeline to record a movie.")
        default: errorMessage = L10n.tr(error.localizedDescription)
        }
    }

    func saveSettings() {
        guard let projectURL else { return }
        do { try settings.save(in: projectURL) }
        catch { errorMessage = L10n.text("Movie Maker settings could not be saved: \(error.localizedDescription)") }
    }

    func start(source: EditorMovieMakerSource) {
        guard !isBusy, let projectURL else { return }
        let configuration: MovieRecordingConfiguration
        do {
            configuration = try settings.configuration(in: projectURL)
            try settings.save(in: projectURL)
        } catch { report(error); return }
        begin(source: source, configuration: configuration)
    }

    @discardableResult
    func start(
        source: EditorMovieMakerSource, sequence: EditorCinematicSequence, profile: EditorMovieProfiles.Profile,
        name: String, previewTime: Double? = nil, defaultCamera: String? = nil
    ) throws -> UUID {
        guard !isBusy else { throw MovieMakerError.recordingInProgress }
        guard let projectURL else { throw EditorMovieMakerError.noProject }
        var profile = profile
        if let previewTime {
            guard previewTime.isFinite, (0...sequence.duration).contains(previewTime) else { throw EditorCinematicSequence.Failure.invalidTimeline }
            profile.format = .png
            profile.audio = false
        }
        var configuration = try profile.configuration(in: projectURL, name: name, duration: sequence.duration)
        if previewTime != nil { configuration.frameCount = 1 }
        let playback = EditorCinematicPlayback(sequence, defaultCamera: defaultCamera)
        return begin(source: source, configuration: configuration, playback: playback, profile: profile, previewTime: previewTime)
    }

    @discardableResult
    private func begin(
        source: EditorMovieMakerSource, configuration: MovieRecordingConfiguration, playback: EditorCinematicPlayback? = nil,
        profile: EditorMovieProfiles.Profile? = nil, previewTime: Double? = nil
    ) -> UUID {
        let id = UUID()
        jobID = id
        phase = .preparing
        errorMessage = nil
        savedFrames = 0
        totalFrames = configuration.frameCount
        framesDirectory = nil
        metadata = nil
        encodedOutput = false
        outputMedia = nil
        outputURL = nil
        task = Task { [weak self] in
            guard let self else { return }
            defer { task = nil }
            do {
                var capture = configuration
                let encoder = EditorMovieEncoder()
                var destination: URL?
                let parent = capture.outputURL.deletingLastPathComponent()
                if let profile, profile.format != .png {
                    let final = capture.outputURL.deletingPathExtension().appendingPathExtension(profile.format.rawValue)
                    guard !FileManager.default.fileExists(atPath: final.path) else { throw MovieMakerError.outputExists(final) }
                    try FileManager.default.createDirectory(at: parent, withIntermediateDirectories: true)
                    try await encoder.preflight(profile, directory: parent)
                    let staging = parent.appendingPathComponent("\(final.deletingPathExtension().lastPathComponent)-frames-\(id.uuidString)", isDirectory: true)
                    try FileManager.default.createDirectory(at: staging, withIntermediateDirectories: false)
                    capture.outputURL = staging.appendingPathComponent("frame.png")
                    framesDirectory = staging
                    destination = final
                }
                let runtime = try await source.prepare()
                defer { runtime.finish() }
                try Task.checkCancellation()
                runtime.cinematic = playback
                framesDirectory = capture.outputURL.deletingLastPathComponent()
                let result = try await recorder.record(configuration: capture, make: { app in
                    try runtime.configure(app)
                }, update: { world, frame in
                    try await runtime.prepareScene(in: world)
                    let boundary = previewTime == nil && !frame.isWarmup ? Double(frame.index + 1) / Double(frame.framesPerSecond) : nil
                    try playback?.advance(in: world, time: previewTime ?? frame.time, cueBoundary: boundary)
                    if self.phase != .stopping { self.phase = .recording }
                }, progress: { count in self.savedFrames = count })
                savedFrames = result.frameCount
                metadata = result
                let directory = capture.outputURL.deletingLastPathComponent()
                framesDirectory = directory
                if let destination, let profile {
                    guard result.frameCount == totalFrames else { phase = .cancelled; return }
                    phase = .encoding
                    outputMedia = try await encoder.encode(result, from: directory, to: destination, profile: profile)
                    outputURL = destination
                    encodedOutput = true
                    if !profile.keepFrames {
                        discardTemporaryFrames(result, in: directory)
                        if !FileManager.default.fileExists(atPath: directory.path) { framesDirectory = nil }
                    }
                } else {
                    let filename = previewTime == nil ? capture.outputURL.deletingPathExtension().lastPathComponent + ".movie.json"
                        : result.imagePattern.replacingOccurrences(of: "%08d.png", with: "00000000.png")
                    outputURL = directory.appendingPathComponent(filename)
                }
                phase = .completed
            } catch is CancellationError {
                phase = .cancelled
            } catch { report(error) }
        }
        return id
    }

    private func discardTemporaryFrames(_ recording: MovieRecording, in directory: URL) {
        let manager = FileManager.default
        let prefix = String(recording.imagePattern.dropLast("%08d.png".count))
        for index in 0..<recording.frameCount {
            let digits = String(index)
            let frame = prefix + String(repeating: "0", count: max(0, 8 - digits.count)) + digits + ".png"
            try? manager.removeItem(at: directory.appendingPathComponent(frame))
        }
        if let audio = recording.audioFile { try? manager.removeItem(at: directory.appendingPathComponent(audio)) }
        try? manager.removeItem(at: directory.appendingPathComponent(prefix + ".movie.json"))
        if directory.resolvingSymlinksInPath().standardizedFileURL == directory.standardizedFileURL,
           (try? manager.contentsOfDirectory(atPath: directory.path).isEmpty) == true {
            try? manager.removeItem(at: directory)
        }
    }

    /// A normal stop finalizes the current frame; closing the workspace cancels preparation too.
    func stop() {
        guard isBusy else { return }
        if phase == .preparing || phase == .encoding { task?.cancel() }
        recorder.stop()
        phase = .stopping
    }

    func cancel() { task?.cancel() }
}
