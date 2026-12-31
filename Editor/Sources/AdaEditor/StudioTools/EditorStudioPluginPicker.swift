#if os(iOS)
@_spi(Internal) import AdaUI
#endif
#if canImport(AppKit)
import AppKit
#endif
import Foundation
#if os(iOS)
import Synchronization
import UIKit
#endif
#if os(macOS) || os(iOS)
import UniformTypeIdentifiers
#endif

@MainActor
enum EditorStudioPluginPicker {
    static func pickFolder(title: String) async -> URL? {
        #if os(macOS)
        let panel = NSOpenPanel()
        panel.title = L10n.tr(title)
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        return await panel.begin() == .OK ? panel.url : nil
        #elseif os(Windows)
        if case let .selected(url) = await WindowsProjectFilePicker.folder(title: L10n.tr(title)) {
            return url
        }
        return nil
        #elseif os(Linux)
        if case let .selected(url) = await LinuxProjectFilePicker.folder(title: L10n.tr(title)) {
            return url
        }
        return nil
        #elseif os(iOS)
        return await pickFromFiles(types: [.folder], directory: nil)
        #else
        return nil
        #endif
    }

    static func pick(title: String, extensions: [String], directory: URL? = nil) async -> URL? {
        #if os(macOS)
        let panel = NSOpenPanel()
        panel.title = L10n.tr(title)
        panel.allowedContentTypes = extensions.compactMap { UTType(filenameExtension: $0) }
        panel.directoryURL = directory
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        return await panel.begin() == .OK ? panel.url : nil
        #elseif os(Windows)
        if case let .selected(urls) = await WindowsProjectFilePicker.files(
            title: L10n.tr(title), extensions: extensions, allowsMultipleSelection: false, directory: directory
        ) {
            return urls.first
        }
        return nil
        #elseif os(Linux)
        if case let .selected(urls) = await LinuxProjectFilePicker.files(
            title: L10n.tr(title), extensions: extensions, allowsMultipleSelection: false, directory: directory
        ) {
            return urls.first
        }
        return nil
        #elseif os(iOS)
        let types: [UTType] = extensions.compactMap { UTType(filenameExtension: $0) }
        return await pickFromFiles(types: types.isEmpty ? [.data] : types, directory: directory)
        #else
        return nil
        #endif
    }

    static func openAccess(_ url: URL) -> () -> Void {
        #if os(macOS) || os(iOS)
        let scoped = url.startAccessingSecurityScopedResource()
        return { if scoped { url.stopAccessingSecurityScopedResource() } }
        #else
        return {}
        #endif
    }

    static func withReadableFile(
        _ url: URL,
        limit: Int,
        use: @MainActor (URL) async throws -> Void
    ) async throws {
        try Task.checkCancellation()
        let finishAccess = openAccess(url)
        defer { finishAccess() }
        #if os(iOS)
        let staged = try await stageFile(url, limit: limit)
        defer { try? FileManager.default.removeItem(at: staged.deletingLastPathComponent()) }
        try Task.checkCancellation()
        try await use(staged)
        #else
        try await use(url)
        #endif
    }

    #if os(iOS)
    private static var activeSelection: FileSelection?

    // A copyable reference lets the coordinator capture the same noncopyable mutex.
    private final class CoordinatedRead: Sendable {
        let result = Mutex<Result<Data, any Error>?>(nil)
    }

    @concurrent
    nonisolated private static func stageFile(_ url: URL, limit: Int) async throws -> URL {
        let readState = CoordinatedRead()
        var coordinationError: NSError?
        NSFileCoordinator(filePresenter: nil).coordinate(readingItemAt: url, options: [], error: &coordinationError) { readableURL in
            readState.result.withLock { bytes in
                bytes = Result { try EditorStudioPluginManifest.readFile(readableURL, limit: limit) }
            }
        }
        if let coordinationError { throw coordinationError }
        guard let read = readState.result.withLock({ $0 }) else { throw CocoaError(.fileReadUnknown) }
        let bytes = try read.get()
        try Task.checkCancellation()
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("studio-picker-\(UUID().uuidString)", isDirectory: true)
        let file = directory.appendingPathComponent("selected").appendingPathExtension(url.pathExtension)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        do {
            try bytes.write(to: file, options: .atomic)
            return file
        } catch {
            try? FileManager.default.removeItem(at: directory)
            throw error
        }
    }

    private static func pickFromFiles(types: [UTType], directory: URL?) async -> URL? {
        guard EditorStudioToolsPlatform.usesTouchLayout, activeSelection == nil, !Task.isCancelled,
              let window = UIWindowManager.shared?.activeWindow?.systemWindow as? UIKit.UIWindow,
              window.windowScene?.activationState == .foregroundActive,
              let presenter = window.rootViewController,
              presenter.viewIfLoaded?.window === window,
              presenter.presentedViewController == nil, presenter.transitionCoordinator == nil else { return nil }
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: types, asCopy: false)
        picker.directoryURL = directory
        picker.allowsMultipleSelection = false
        picker.modalPresentationStyle = .pageSheet
        let selection = FileSelection(picker: picker)
        activeSelection = selection
        defer { activeSelection = nil }
        return await withTaskCancellationHandler {
            await selection.present(from: presenter)
        } onCancel: {
            Task { @MainActor in selection.cancel() }
        }
    }

    @MainActor
    private final class FileSelection: NSObject, UIDocumentPickerDelegate, UIAdaptivePresentationControllerDelegate {
        private let picker: UIDocumentPickerViewController
        private var completion: CheckedContinuation<URL?, Never>?
        private var dismissing = false
        private var selectedURL: URL?

        init(picker: UIDocumentPickerViewController) { self.picker = picker }

        func present(from presenter: UIViewController) async -> URL? {
            guard !Task.isCancelled else {
                return nil
            }
            return await withCheckedContinuation { continuation in
                completion = continuation
                picker.delegate = self
                presenter.present(picker, animated: true)
                picker.presentationController?.delegate = self
                if picker.presentingViewController == nil { finish() }
            }
        }

        func cancel() {
            selectedURL = nil
            dismiss()
        }

        func documentPicker(_: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
            guard !dismissing else {
                return
            }
            selectedURL = urls.first
            dismiss()
        }

        func documentPickerWasCancelled(_: UIDocumentPickerViewController) { cancel() }
        func presentationControllerDidDismiss(_: UIPresentationController) { finish() }

        private func dismiss() {
            guard !dismissing else {
                return
            }
            dismissing = true
            if picker.isBeingDismissed, let transition = picker.transitionCoordinator,
               transition.animate(alongsideTransition: nil, completion: { _ in self.finish() }) {
                return
            }
            guard picker.presentingViewController != nil else {
                finish()
                return
            }
            picker.dismiss(animated: true) { self.finish() }
        }

        private func finish() {
            let continuation = completion
            completion = nil
            continuation?.resume(returning: selectedURL)
        }
    }
    #endif
}
