import AdaEngine
import Foundation

struct EditorMovieEncoder: Sendable {
    typealias Profile = EditorMovieProfiles.Profile

    enum Failure: LocalizedError {
        case unavailable
        case unsupported(String)
        case encode(String)
        case invalidMedia

        var errorDescription: String? {
            switch self {
            case .unavailable: "Install FFmpeg and ffprobe on PATH, or choose PNG + WAV."
            case let .unsupported(detail): "The encoder rejected this movie profile: \(detail)"
            case let .encode(detail): "Movie encoding failed: \(detail)"
            case .invalidMedia: "The encoded movie does not match the recorded take."
            }
        }
    }

    private let runner = EditorProcessRunner()
    private let ffmpeg = EditorHostTools.executable("ffmpeg")
    private let ffprobe = EditorHostTools.executable("ffprobe")

    struct Output: Codable, Sendable {
        let container: String
        let videoCodec: String
        let audioCodec: String?
        let width: Int
        let height: Int
        let framesPerSecond: Int
        let videoFrames: Int
        let audioSampleRate: Int?
        let audioChannels: Int?
    }

    func preflight(_ profile: Profile, directory: URL) async throws {
        guard FileManager.default.isExecutableFile(atPath: ffmpeg), FileManager.default.isExecutableFile(atPath: ffprobe) else {
            throw Failure.unavailable
        }
        guard profile.width.isMultiple(of: 2), profile.height.isMultiple(of: 2) else {
            throw Failure.unsupported("Video width and height must be even.")
        }
        let input = "color=black:size=\(profile.width)x\(profile.height):rate=\(profile.fps)"
        var args = ["-f", "lavfi", "-i", input]
        if profile.audio { args += ["-f", "lavfi", "-i", "anullsrc=r=48000:cl=stereo"] }
        args += codecArguments(for: profile) + ["-frames:v", "1", "-t", "0.1", "-f", "null", "-"]
        let result = try await run(ffmpeg, args, directory: directory)
        guard result.succeeded else { throw Failure.unsupported(result.standardError) }
        let probe = try await run(ffprobe, ["-version"], directory: directory)
        guard probe.succeeded else { throw Failure.unavailable }
    }

    @discardableResult
    func encode(_ take: MovieRecording, from directory: URL, to destination: URL, profile: Profile) async throws -> Output {
        let temporary = destination.deletingLastPathComponent().appendingPathComponent(".\(UUID().uuidString)").appendingPathExtension(profile.format.rawValue)
        defer { try? FileManager.default.removeItem(at: temporary) }
        // Use relative input names so even a parent path containing '%' is literal.
        let pattern = take.imagePattern.dropLast("%08d.png".count).replacingOccurrences(of: "%", with: "%%") + "%08d.png"
        var args = ["-n", "-framerate", String(take.framesPerSecond), "-start_number", "0", "-i", "./" + pattern]
        if let audio = take.audioFile { args += ["-i", "./" + audio, "-map", "0:v:0", "-map", "1:a:0"] }
        args += codecArguments(for: profile)
        if profile.format == .mp4 { args += ["-movflags", "+faststart"] }
        args += [temporary.path]
        let result = try await run(ffmpeg, args, directory: directory)
        guard result.succeeded else { throw Failure.encode(result.standardError) }
        let probe = try await run(ffprobe, ["-v", "error", "-show_streams", "-of", "json", temporary.path], directory: directory)
        guard probe.succeeded, let media = try? JSONDecoder().decode(Media.self, from: Data(probe.standardOutput.utf8)),
              let output = media.validate(take: take, format: profile.format) else { throw Failure.invalidMedia }
        try Task.checkCancellation()
        try FileManager.default.moveItem(at: temporary, to: destination)
        return output
    }

    private func codecArguments(for profile: Profile) -> [String] {
        switch profile.format {
        case .mp4:
            ["-c:v", "libx264", "-crf", profile.quality == .high ? "15" : "23", "-pix_fmt", "yuv420p", "-c:a", "aac", "-b:a", "256k"]
        case .avi:
            ["-c:v", "mjpeg", "-q:v", profile.quality == .high ? "2" : "5", "-pix_fmt", "yuvj420p", "-c:a", "pcm_s16le"]
        case .png:
            []
        }
    }

    private func run(_ executable: String, _ args: [String], directory: URL) async throws -> EditorProcessResult {
        let quiet = executable == ffmpeg ? ["-nostdin", "-hide_banner", "-loglevel", "error"] : []
        let command = EditorProcessCommand(executablePath: executable, arguments: quiet + args, workingDirectory: directory, captureLimit: 256_000)
        let result = await withTaskCancellationHandler {
            await runner.run(command)
        } onCancel: {
            Task { await runner.cancelAll() }
        }
        try Task.checkCancellation()
        return result
    }

    private struct Media: Decodable {
        struct Stream: Decodable {
            var codec_type: String
            var codec_name: String?
            var width: Int?
            var height: Int?
            var avg_frame_rate: String?
            var nb_frames: String?
            var sample_rate: String?
            var channels: Int?
        }

        var streams: [Stream]

        func validate(take: MovieRecording, format: Profile.Format) -> Output? {
            guard let video = streams.first(where: { $0.codec_type == "video" }),
                  let codec = video.codec_name, codec == (format == .mp4 ? "h264" : "mjpeg"),
                  video.width == take.width, video.height == take.height,
                  video.nb_frames.flatMap(Int.init) == take.frameCount,
                  let rate = video.avg_frame_rate?.split(separator: "/").compactMap(Double.init),
                  rate.count == 2, rate[1] > 0, rate[0] / rate[1] == Double(take.framesPerSecond) else { return nil }
            let audio = streams.first { $0.codec_type == "audio" }
            if take.audioFile == nil {
                guard audio == nil else { return nil }
            } else {
                guard audio?.codec_name == (format == .mp4 ? "aac" : "pcm_s16le"), audio?.sample_rate == "48000", audio?.channels == 2 else { return nil }
            }
            return Output(container: format.rawValue, videoCodec: codec, audioCodec: audio?.codec_name, width: take.width, height: take.height,
                          framesPerSecond: take.framesPerSecond, videoFrames: take.frameCount, audioSampleRate: audio?.sample_rate.flatMap(Int.init),
                          audioChannels: audio?.channels)
        }
    }
}
