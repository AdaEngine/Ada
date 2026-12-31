#if os(iOS) && canImport(CTinyASR)
import Foundation
import Observation
import UIKit

@MainActor
@Observable
final class MobileEditorVoiceInput {
    static var isPad: Bool { UIDevice.current.userInterfaceIdiom == .pad }
    static let shared = MobileEditorVoiceInput()
    static let languages = ["en", "ru", "uk"]
    let models: EditorTinyASRModels
    var useApple = UserDefaults.standard.bool(forKey: "AdaEditor.voice.useApple") {
        didSet { UserDefaults.standard.set(useApple, forKey: "AdaEditor.voice.useApple") }
    }
    var language: String {
        didSet { UserDefaults.standard.set(language, forKey: "AdaEditor.voice.language") }
    }
    var capturing = false
    private(set) var ready = false
    private(set) var checking = false
    private(set) var percent: Int?
    private(set) var failed = false
    private var operation: Task<Void, Never>?
    private var request = UUID()

    private init() {
        let saved = UserDefaults.standard.string(forKey: "AdaEditor.voice.language") ?? ""
        language = Self.languages.contains(saved) ? saved : "en"
        models = EditorTinyASRModels(root: URL.applicationSupportDirectory.appendingPathComponent("AdaStudio/Speech/TinyASR"))
    }

    var languageTitle: String {
        switch language {
        case "ru": "Русский"
        case "uk": "Українська"
        default: "English"
        }
    }

    func check() {
        guard operation == nil else {
            return
        }
        checking = true
        operation = Task { [models] in
            ready = await Task.detached { models.isInstalled }.value
            checking = false
            operation = nil
        }
    }

    func remove() {
        guard !capturing, operation == nil else {
            return
        }
        do {
            try models.remove()
            ready = false
            failed = false
        } catch { failed = true }
    }

    func download() {
        guard !capturing, operation == nil else {
            return
        }
        request = UUID()
        let id = request
        percent = 0
        failed = false
        operation = Task { [models] in
            defer {
                percent = nil
                operation = nil
            }
            do {
                try await Self.fetch(models: models) { [weak self] value in
                    Task { @MainActor in
                        guard let self, self.request == id, let current = self.percent else {
                            return
                        }
                        self.percent = max(current, value)
                    }
                }
                ready = true
            } catch {
                failed = !Task.isCancelled
            }
        }
    }

    func cancelDownload() {
        if percent != nil { operation?.cancel() }
    }

    @concurrent
    private static func fetch(models: EditorTinyASRModels, progress: @escaping @Sendable (Int) -> Void) async throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: file) }
        let size = EditorTinyASRModels.downloadBytes
        try await EditorAssetStoreClient().download(
            id: "cfed3106-ce90-4723-8b35-c767d35c0d9a", to: file, maximumBytes: size
        ) { bytes, _ in progress(Int(min(99, bytes * 100 / size))) }
        try Task.checkCancellation()
        try models.install(Data(contentsOf: file, options: .mappedIfSafe))
    }
}
#endif
