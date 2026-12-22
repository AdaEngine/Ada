import AdaEngine
import Foundation

enum EditorMovieMakerTarget: String, Codable, CaseIterable, Sendable {
    case project, currentScene
    var title: String { self == .project ? "Project" : "Current Scene" }
}

public struct EditorMovieProfiles: Codable, Equatable, Sendable {
    enum Preset: String, CaseIterable, Sendable { case draft, final }

    struct Profile: Codable, Equatable, Sendable {
        enum Format: String, Codable, CaseIterable, Sendable {
            case mp4, avi, png

            var title: String {
                switch self {
                case .mp4: "MP4 · H.264 + AAC"
                case .avi: "AVI · MJPEG + PCM"
                case .png: "PNG + WAV"
                }
            }
        }

        enum Quality: String, Codable, CaseIterable, Sendable {
            case standard, high
        }

        var format: Format = .mp4
        var width: Int
        var height: Int
        var fps: Int
        var quality: Quality = .high
        var audio = true
        var keepFrames = false
        var outputFolder = "Movies"

        func configuration(in project: URL, name: String, duration: Double) throws -> MovieRecordingConfiguration {
            let folder = outputFolder.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !folder.isEmpty, !EditorHostTools.isAbsolutePath(folder), !name.isEmpty, name != ".", name != "..",
                  name.rangeOfCharacter(from: CharacterSet(charactersIn: "/\\<>:\"|?*").union(.controlCharacters)) == nil else {
                throw EditorMovieMakerError.invalidPath
            }
            let root = project.resolvingSymlinksInPath().standardizedFileURL
            let directory = root.appendingPathComponent(folder, isDirectory: true).resolvingSymlinksInPath().standardizedFileURL
            let prefix = root.path.hasSuffix("/") ? root.path : root.path + "/"
            guard directory.path == root.path || directory.path.hasPrefix(prefix) else { throw EditorMovieMakerError.invalidPath }
            let count = (duration * Double(fps)).rounded(.up)
            guard count.isFinite, count >= 1, count < Double(Int.max) else { throw EditorMovieMakerError.invalidDuration }
            let config = MovieRecordingConfiguration(
                outputURL: directory.appendingPathComponent(name).appendingPathExtension("png"),
                framesPerSecond: fps, width: width, height: height, frameCount: Int(count), includesAudio: audio
            )
            try config.validate()
            return config
        }
    }

    var draft = Profile(width: 1280, height: 720, fps: 30, quality: .standard)
    var final = Profile(width: 3840, height: 2160, fps: 60)

    public init() {}

    subscript(preset: Preset) -> Profile {
        get { preset == .draft ? draft : final }
        set {
            switch preset {
            case .draft: draft = newValue
            case .final: final = newValue
            }
        }
    }

    static func resolve(_ project: AdaProject, at root: URL) -> Self {
        if let profiles = project.editor.movieProfiles { return profiles }
        var profiles = Self()
        guard FileManager.default.fileExists(atPath: EditorMovieMakerSettings.settingsURL(in: root).path),
              let legacy = try? EditorMovieMakerSettings.load(in: root), let config = try? legacy.configuration(in: root) else { return profiles }
        profiles.final.width = config.width
        profiles.final.height = config.height
        profiles.final.fps = config.framesPerSecond
        profiles.final.audio = config.includesAudio
        let parent = config.outputURL.deletingLastPathComponent().standardizedFileURL.path
        let rootPath = root.standardizedFileURL.path
        if parent == rootPath { profiles.final.outputFolder = "." }
        else if parent.hasPrefix(rootPath + "/") { profiles.final.outputFolder = String(parent.dropFirst(rootPath.count + 1)) }
        return profiles
    }
}

/// Project-local capture preferences retain editable text, including custom resolutions.
struct EditorMovieMakerSettings: Codable, Equatable, Sendable {
    var target: EditorMovieMakerTarget = .project
    var framesPerSecond = "60"
    var width = "1920"
    var height = "1080"
    var duration = "10"
    var outputPath = "Movies/clip.png"
    var includesAudio = true

    static func settingsURL(in project: URL) -> URL {
        project.appendingPathComponent(".ada/workspace/movie-maker.json")
    }

    static func load(in project: URL) throws -> Self {
        let url = settingsURL(in: project)
        guard FileManager.default.fileExists(atPath: url.path) else { return Self() }
        return try JSONDecoder().decode(Self.self, from: Data(contentsOf: url))
    }

    func save(in project: URL) throws {
        let url = Self.settingsURL(in: project)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(self).write(to: url, options: .atomic)
    }

    func configuration(in project: URL) throws -> MovieRecordingConfiguration {
        guard let fps = Int(framesPerSecond), (1...1000).contains(fps) else {
            throw EditorMovieMakerError.invalidFPS
        }
        guard let width = Int(width), let height = Int(height), (1...8192).contains(width), (1...8192).contains(height) else {
            throw EditorMovieMakerError.invalidResolution
        }
        guard let seconds = Double(duration.replacingOccurrences(of: ",", with: ".")), seconds.isFinite, seconds > 0,
              (seconds * Double(fps)).isFinite, seconds * Double(fps) < Double(Int.max) else {
            throw EditorMovieMakerError.invalidDuration
        }
        let path = outputPath.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !path.isEmpty, URL(fileURLWithPath: path).pathExtension.lowercased() == "png" else {
            throw EditorMovieMakerError.invalidPath
        }
        let configuration = MovieRecordingConfiguration(
            outputURL: URL(fileURLWithPath: path, relativeTo: project).standardizedFileURL,
            framesPerSecond: fps,
            width: width,
            height: height,
            frameCount: max(1, Int((seconds * Double(fps)).rounded(.up))),
            includesAudio: includesAudio
        )
        do { try configuration.validate() } catch { throw EditorMovieMakerError.audioLimit }
        return configuration
    }
}

enum EditorMovieMakerError: LocalizedError {
    case invalidFPS, invalidResolution, invalidDuration, invalidPath, audioLimit
    case noProject, noScene, unsupportedProject, saveFailed, runtime(String)

    var errorDescription: String? {
        key
    }

    var key: String {
        switch self {
        case .invalidFPS: "Choose a frame rate from 1 to 1000 FPS."
        case .invalidResolution: "Width and height must be between 1 and 8192 pixels."
        case .invalidDuration: "Enter a recording duration greater than zero."
        case .invalidPath: "Enter a PNG output path, such as Movies/clip.png."
        case .audioLimit: "This take exceeds the WAV size limit. Choose a shorter duration."
        case .noProject: "Open a project before recording a movie."
        case .noScene: "Open a scene with a game camera before recording."
        case .unsupportedProject: "For Swift projects, choose Current Scene to record Scene Play."
        case .saveFailed: "Save the project documents before recording."
        case .runtime: "The game could not start."
        }
    }

    @MainActor var message: String {
        if case let .runtime(detail) = self { return L10n.text("The game could not start: \(detail)") }
        return L10n.tr(key)
    }
}
