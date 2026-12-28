import AdaEngine
import Foundation
#if canImport(CoreGraphics) && canImport(ImageIO)
import ImageIO
import UniformTypeIdentifiers
#endif

/// Stores a scene thumbnail beside project metadata, independently of the client UI.
struct EditorProjectPreviewStore: Sendable {
    let projectURL: URL

    var imageURL: URL { projectURL.appendingPathComponent(".ada/preview.png") }

    func load() -> Image? {
        try? Image(contentsOf: imageURL)
    }

    @concurrent
    func save(_ image: Image) async throws {
        try Task.checkCancellation()
        guard image.width > 0, image.height > 0, !image.data.isEmpty else { throw Failure.invalidImage }
        #if canImport(CoreGraphics) && canImport(ImageIO)
        let data = try image.pngData()
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let thumbnail = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceThumbnailMaxPixelSize: 640
              ] as CFDictionary) else { throw Failure.invalidImage }
        let output = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(output, UTType.png.identifier as CFString, 1, nil) else {
            throw Failure.encodingFailed
        }
        CGImageDestinationAddImage(destination, thumbnail, nil)
        guard CGImageDestinationFinalize(destination) else { throw Failure.encodingFailed }
        let outputData = output as Data
        #else
        let outputData = try portableThumbnail(image).pngData()
        #endif
        try Task.checkCancellation()
        // Do not recreate a project deleted while this frame was being encoded.
        guard FileManager.default.fileExists(atPath: projectURL.path) else { throw Failure.projectUnavailable }
        let directory = imageURL.deletingLastPathComponent()
        if !FileManager.default.fileExists(atPath: directory.path) {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        }
        try outputData.write(to: imageURL, options: .atomic)
    }

    private func portableThumbnail(_ image: Image) -> Image {
        let scale = min(1, 640 / Float(max(image.width, image.height)))
        let width = max(1, Int(Float(image.width) * scale)), height = max(1, Int(Float(image.height) * scale))
        let channels = image.format == .gray ? 1 : image.format == .rgb8 ? 3 : 4
        var pixels = Data(count: width * height * channels)
        for y in 0..<height {
            for x in 0..<width {
                let source = (min(image.height - 1, Int(Float(y) / scale)) * image.width + min(image.width - 1, Int(Float(x) / scale))) * channels
                let target = (y * width + x) * channels
                for channel in 0..<channels { pixels[target + channel] = image.data[source + channel] }
            }
        }
        return Image(width: width, height: height, data: pixels, format: image.format)
    }

    enum Failure: Error, Equatable {
        case invalidImage
        case encodingFailed
        case projectUnavailable
    }
}

/// Reads only completed GPU frames; PNG encoding and disk writes run off the main actor.
@MainActor
final class EditorProjectPreviewCapture {
    let label = "mobile-game-\(UUID().uuidString)"
    var isPreviewVisible = true
    private let store: EditorProjectPreviewStore
    private var lastCaptureTime: ContinuousClock.Instant?
    private var saveTask: Task<Void, Never>?
    private var isStopped = false
    private var frameRequest: (@MainActor (Image) -> Void)?
    private var frameRequestID: UUID?
    private var frameFailure: (@MainActor (any Error) -> Void)?
    private var frameTimeout: Task<Void, Never>?

    init(projectURL: URL) {
        store = EditorProjectPreviewStore(projectURL: projectURL)
    }

    func framePublished() {
        guard isPreviewVisible, !isStopped, saveTask == nil else {
            return
        }
        let now = ContinuousClock.now
        let saveCover = lastCaptureTime.map { now - $0 >= .seconds(10) } ?? true
        let requestID = frameRequestID
        guard saveCover || requestID != nil, let source = SceneViewFrameRegistry.latest(label: label) else {
            return
        }
        if saveCover { lastCaptureTime = now }
        let sequence = max(0, source.frameSequence - 1)
        // SceneView owns the texture until its asynchronous SAGA readback completes.
        saveTask = Task { @MainActor [weak self, store] in
            defer { self?.saveTask = nil }
            do {
                let frame = try await source.captureFrame(after: sequence, maxDimension: requestID == nil ? 640 : nil)
                guard let self, !self.isStopped, !Task.isCancelled, source.isAlive,
                      SceneViewFrameRegistry.latest(label: self.label) === source else {
                    return
                }
                if let requestID, requestID == self.frameRequestID, let request = self.frameRequest {
                    self.frameRequest = nil
                    request(frame.image)
                    if self.frameRequestID == requestID { self.frameRequestID = nil }
                }
                if saveCover { try await store.save(frame.image) }
            } catch is CancellationError {
                return
            } catch {
                print("Unable to capture project frame: \(error)")
            }
        }
    }

    /// Reads the next completed frame, independently of thumbnail throttling.
    private func requestFrame(_ completion: @escaping @MainActor (Image) -> Void) {
        frameRequest = completion
    }

    func cancelFrameRequest() {
        failFrameRequest(CancellationError())
    }

    /// Waits for a completed GPU frame. Closing Play or cancelling resumes the waiter.
    func nextFrame() async throws -> Image {
        guard !isStopped, frameRequest == nil else { throw FrameError.unavailable }
        let id = UUID()
        return try await withTaskCancellationHandler {
            try Task.checkCancellation()
            return try await withCheckedThrowingContinuation { continuation in
                frameRequestID = id
                frameFailure = { continuation.resume(throwing: $0) }
                requestFrame { [weak self] image in
                    guard let self, self.frameRequestID == id else {
                        return
                    }
                    self.frameFailure = nil
                    self.frameRequestID = nil
                    self.frameTimeout?.cancel()
                    self.frameTimeout = nil
                    continuation.resume(returning: image)
                }
                frameTimeout = Task { @MainActor [weak self] in
                    do { try await Task.sleep(for: .seconds(3)) } catch { return }
                    guard let self, self.frameRequestID == id else {
                        return
                    }
                    self.failFrameRequest(FrameError.timeout)
                }
            }
        } onCancel: {
            // Cancellation callbacks cannot await the UI actor; the ID protects newer requests.
            Task { @MainActor [weak self] in
                guard let self, self.frameRequestID == id else {
                    return
                }
                self.cancelFrameRequest()
            }
        }
    }

    private func failFrameRequest(_ error: any Error) {
        let failure = frameFailure
        frameFailure = nil
        frameRequestID = nil
        frameTimeout?.cancel()
        frameTimeout = nil
        frameRequest = nil
        failure?(error)
    }

    private enum FrameError: LocalizedError {
        case unavailable, timeout
        var errorDescription: String? {
            switch self {
            case .unavailable: "Play is stopped or another frame capture is pending."
            case .timeout: "No completed game frame arrived within three seconds."
            }
        }
    }

    func stop() {
        isStopped = true
        cancelFrameRequest()
        saveTask?.cancel()
        saveTask = nil
    }
}
