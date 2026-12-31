//
//  ProjectOpenPicker.swift
//  AdaEngine
//

import Foundation

#if canImport(UniformTypeIdentifiers)
    import UniformTypeIdentifiers
#endif
#if canImport(AppKit)
    import AppKit
#endif
#if (os(iOS) || os(visionOS))
    import UIKit
#endif
#if canImport(PhotosUI) && (os(iOS) || os(visionOS))
    import PhotosUI
#endif

enum ProjectLocationPickerResult: Equatable, Sendable {
    case selected(URL)
    case cancelled
    case unavailable(String)
}

enum AssetFilePickerResult: Equatable, Sendable {
    case selected([URL])
    case cancelled
    case unavailable(String)
}

enum ProjectOpenPicker {
    static let title = "Open Ada Project"
    static let prompt = "Open Project"
    static let message =
        EditorDistribution.current.supportsSwiftProjects
        ? "Choose an Ada project folder, .adaproject package, or SwiftPM Package.swift manifest."
        : "Choose an AdaScript project folder or .adaproject package."
    static let allowedFileNames = ["Package.swift"]
    static let projectLocationTitle = "Choose Project Location"
    static let projectLocationPrompt = "Choose"
    static let projectLocationMessage = "Choose the parent folder where AdaEditor should create the new project directory."
    static let assetImportTitle = "Import Assets"
    static let assetImportPrompt = "Import"
    static let assetImportMessage = "Choose asset files to copy into the project's Assets directory."
    static let atlasImageTitle = "Add Images to Atlas"
    static let atlasImagePrompt = "Add"
    static let atlasImageMessage = "Choose PNG images to include in the texture atlas."
    static let agentContextTitle = "Add Agent Context"
    static let agentContextPrompt = "Add"
    static let agentContextMessage = "Choose files or images to include in the next agent message."

    @MainActor
    static func presentProjectPicker(completion: @escaping @MainActor (URL?) -> Void) {
        #if canImport(AppKit)
            Task { completion(await pickProjectURL()) }
        #elseif os(Windows) || os(Linux)
            Task { completion(await pickProjectURL()) }
        #elseif (os(iOS) || os(visionOS))
            guard let presenter = activeViewController() else {
                completion(nil)
                return
            }
            let projectType = UTType("org.adaengine.project") ?? .folder
            let picker = UIDocumentPickerViewController(
                forOpeningContentTypes: [projectType, .folder],
                asCopy: false
            )
            let delegate = ProjectDocumentPickerDelegate(completion: completion)
            activeProjectPickerDelegate = delegate
            picker.delegate = delegate
            picker.allowsMultipleSelection = false
            presenter.present(picker, animated: true)
        #else
            completion(nil)
        #endif
    }

    @MainActor
    static func pickProjectURL() async -> URL? {
        #if canImport(AppKit)
            let panel = NSOpenPanel()
            panel.title = L10n.tr(title)
            panel.prompt = L10n.tr(prompt)
            panel.message = L10n.tr(message)
            panel.canChooseDirectories = true
            panel.canChooseFiles = true
            panel.treatsFilePackagesAsDirectories = false
            panel.allowsMultipleSelection = false
            panel.canCreateDirectories = false
            panel.resolvesAliases = true

            if #available(macOS 11.0, *) {
                panel.allowedContentTypes = []
            } else {
                panel.allowedFileTypes = nil
            }

            guard panel.runModal() == .OK, let selectedURL = panel.url else {
                return nil
            }

            return retainSecurityScopedAccess(to: projectDirectoryURL(fromPickerSelection: selectedURL))
        #elseif os(Windows)
            if case let .selected(url) = await WindowsProjectFilePicker.folder(title: L10n.tr(title)) {
                return projectDirectoryURL(fromPickerSelection: url)
            }
            return nil
        #elseif os(Linux)
            if case let .selected(url) = await LinuxProjectFilePicker.folder(title: L10n.tr(title)) {
                return projectDirectoryURL(fromPickerSelection: url)
            }
            return nil
        #else
            return nil
        #endif
    }

    @MainActor
    static func presentProjectLocationPicker(
        title: String = projectLocationTitle,
        message: String = projectLocationMessage,
        completion: @escaping @MainActor (ProjectLocationPickerResult) -> Void
    ) {
        #if canImport(AppKit)
            let panel = NSOpenPanel()
            panel.title = L10n.tr(title)
            panel.prompt = L10n.tr(projectLocationPrompt)
            panel.message = L10n.tr(message)
            panel.canChooseDirectories = true
            panel.canChooseFiles = false
            panel.allowsMultipleSelection = false
            panel.canCreateDirectories = true
            panel.resolvesAliases = true

            guard panel.runModal() == .OK else {
                completion(.cancelled)
                return
            }
            guard let selectedURL = panel.url else {
                completion(.unavailable("The system picker did not return a selected folder."))
                return
            }
            completion(.selected(retainSecurityScopedAccess(to: projectLocationURL(fromPickerSelection: selectedURL))))
        #elseif os(Windows)
            Task { completion(await WindowsProjectFilePicker.folder(title: L10n.tr(title))) }
        #elseif os(Linux)
            Task { completion(await LinuxProjectFilePicker.folder(title: L10n.tr(title))) }
        #elseif (os(iOS) || os(visionOS))
            guard let presenter = activeViewController() else {
                completion(.unavailable("AdaEditor has no active window from which to open Files."))
                return
            }
            let picker = UIDocumentPickerViewController(
                forOpeningContentTypes: [.folder],
                asCopy: false
            )
            let delegate = ProjectLocationDocumentPickerDelegate(completion: completion)
            activeProjectLocationPickerDelegate = delegate
            picker.delegate = delegate
            picker.allowsMultipleSelection = false
            presenter.present(picker, animated: true)
        #else
            completion(.unavailable("Folder selection is not supported on this platform."))
        #endif
    }

    @MainActor
    static func pickAssetImportURLs() async -> [URL]? {
        #if canImport(AppKit)
            let panel = NSOpenPanel()
            panel.title = L10n.tr(assetImportTitle)
            panel.prompt = L10n.tr(assetImportPrompt)
            panel.message = L10n.tr(assetImportMessage)
            panel.canChooseDirectories = false
            panel.canChooseFiles = true
            panel.allowsMultipleSelection = true
            panel.canCreateDirectories = false
            panel.resolvesAliases = true

            guard panel.runModal() == .OK else {
                return nil
            }

            return panel.urls
        #elseif os(Windows)
            if case let .selected(urls) = await WindowsProjectFilePicker.files(title: L10n.tr(assetImportTitle)) { return urls }
            return nil
        #elseif os(Linux)
            if case let .selected(urls) = await LinuxProjectFilePicker.files(title: L10n.tr(assetImportTitle)) { return urls }
            return nil
        #else
            return nil
        #endif
    }

    @MainActor
    static func presentAgentContextPicker(
        completion: @escaping @MainActor (AssetFilePickerResult) -> Void
    ) {
        #if canImport(AppKit)
            let panel = NSOpenPanel()
            panel.title = L10n.tr(agentContextTitle)
            panel.prompt = L10n.tr(agentContextPrompt)
            panel.message = L10n.tr(agentContextMessage)
            panel.canChooseDirectories = false
            panel.canChooseFiles = true
            panel.allowsMultipleSelection = true
            panel.canCreateDirectories = false
            panel.resolvesAliases = true

            guard panel.runModal() == .OK else {
                completion(.cancelled)
                return
            }
            guard !panel.urls.isEmpty else {
                completion(.unavailable("The system picker did not return any files."))
                return
            }
            completion(.selected(panel.urls))
        #elseif os(Windows)
            Task { completion(await WindowsProjectFilePicker.files(title: L10n.tr(agentContextTitle))) }
        #elseif os(Linux)
            Task { completion(await LinuxProjectFilePicker.files(title: L10n.tr(agentContextTitle))) }
        #elseif (os(iOS) || os(visionOS))
            guard let presenter = activeViewController() else {
                completion(.unavailable("AdaEditor has no active window from which to open Files."))
                return
            }
            let picker = UIDocumentPickerViewController(
                forOpeningContentTypes: [.data, .image, .plainText],
                asCopy: true
            )
            let delegate = AgentContextDocumentPickerDelegate(completion: completion)
            activeAgentContextPickerDelegate = delegate
            picker.delegate = delegate
            picker.allowsMultipleSelection = true
            presenter.present(picker, animated: true)
        #else
            completion(.unavailable("File selection is not supported on this platform."))
        #endif
    }

    @MainActor
    static func presentAgentAttachmentSourcePicker(
        pickFiles: @escaping @MainActor () -> Void,
        pickPhotos: @escaping @MainActor () -> Void
    ) {
        #if (os(iOS) || os(visionOS))
            guard let presenter = activeViewController() else {
                return
            }
            let picker = UIAlertController(title: nil, message: nil, preferredStyle: .actionSheet)
            picker.addAction(UIAlertAction(title: L10n.text("Files"), style: .default) { _ in
                presenter.dismiss(animated: true, completion: pickFiles)
            })
            picker.addAction(UIAlertAction(title: L10n.text("Photos"), style: .default) { _ in
                presenter.dismiss(animated: true, completion: pickPhotos)
            })
            picker.addAction(UIAlertAction(title: L10n.text("Cancel"), style: .cancel))
            if let popover = picker.popoverPresentationController {
                popover.sourceView = presenter.view
                popover.sourceRect = CGRect(x: presenter.view.bounds.midX, y: presenter.view.bounds.maxY - 80, width: 1, height: 1)
            }
            presenter.present(picker, animated: true)
        #else
            pickFiles()
        #endif
    }

    @MainActor
    static func presentAgentPhotoPicker(
        completion: @escaping @MainActor (AssetFilePickerResult) -> Void
    ) {
        #if canImport(PhotosUI) && (os(iOS) || os(visionOS)) && (os(iOS) || os(visionOS))
            guard let presenter = activeViewController() else {
                completion(.unavailable("AdaEditor has no active window from which to open Photos."))
                return
            }
            var configuration = PHPickerConfiguration()
            configuration.filter = .images
            configuration.selectionLimit = 1
            let picker = PHPickerViewController(configuration: configuration)
            let delegate = AgentPhotoPickerDelegate(completion: completion)
            activeAgentPhotoPickerDelegate = delegate
            picker.delegate = delegate
            presenter.present(picker, animated: true)
        #else
            completion(.unavailable("Photo selection is not supported on this platform."))
        #endif
    }

    @MainActor
    static func presentBuildFilePicker(
        directoryURL: URL,
        completion: @escaping @MainActor (AssetFilePickerResult) -> Void
    ) {
        #if canImport(AppKit)
            let panel = NSOpenPanel()
            panel.title = L10n.text("Add Build Files and Directories")
            panel.prompt = L10n.text("Add")
            panel.message = L10n.text("Choose files or folders inside the project.")
            panel.directoryURL = directoryURL
            panel.canChooseDirectories = true
            panel.canChooseFiles = true
            panel.allowsMultipleSelection = true
            panel.canCreateDirectories = false
            panel.resolvesAliases = true
            panel.begin { response in
                completion(response == .OK ? .selected(panel.urls) : .cancelled)
            }
        #elseif os(Windows)
            Task { completion(await WindowsProjectFilePicker.files(title: L10n.text("Choose Build Files"), directory: directoryURL)) }
        #elseif os(Linux)
            Task { completion(await LinuxProjectFilePicker.files(title: L10n.text("Choose Build Files"), directory: directoryURL)) }
        #elseif (os(iOS) || os(visionOS))
            guard let presenter = activeViewController() else {
                completion(.unavailable("AdaEditor has no active window from which to open Files."))
                return
            }
            let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.item, .folder], asCopy: false)
            picker.directoryURL = directoryURL
            let delegate = BuildFileDocumentPickerDelegate(completion: completion)
            activeBuildFilePickerDelegate = delegate
            picker.delegate = delegate
            picker.allowsMultipleSelection = true
            presenter.present(picker, animated: true)
        #else
            completion(.unavailable("File selection is not supported on this platform."))
        #endif
    }

    @MainActor
    static func presentAtlasImagePicker(
        completion: @escaping @MainActor (AssetFilePickerResult) -> Void
    ) {
        #if canImport(AppKit)
            let panel = NSOpenPanel()
            panel.title = L10n.tr(atlasImageTitle)
            panel.prompt = L10n.tr(atlasImagePrompt)
            panel.message = L10n.tr(atlasImageMessage)
            panel.canChooseDirectories = false
            panel.canChooseFiles = true
            panel.allowsMultipleSelection = true
            panel.canCreateDirectories = false
            panel.resolvesAliases = true
            panel.allowedContentTypes = [.png]

            guard panel.runModal() == .OK else {
                completion(.cancelled)
                return
            }
            guard !panel.urls.isEmpty else {
                completion(.unavailable("The system picker did not return any images."))
                return
            }
            completion(.selected(panel.urls))
        #elseif os(Windows)
            Task { completion(await WindowsProjectFilePicker.files(title: L10n.tr(atlasImageTitle), extensions: ["png"])) }
        #elseif os(Linux)
            Task { completion(await LinuxProjectFilePicker.files(title: L10n.tr(atlasImageTitle), extensions: ["png"])) }
        #elseif (os(iOS) || os(visionOS))
            guard let presenter = activeViewController() else {
                completion(.unavailable("AdaEditor has no active window from which to open Files."))
                return
            }
            let picker = UIDocumentPickerViewController(
                forOpeningContentTypes: [.png],
                asCopy: true
            )
            let delegate = AtlasImageDocumentPickerDelegate(completion: completion)
            activeAtlasImagePickerDelegate = delegate
            picker.delegate = delegate
            picker.allowsMultipleSelection = true
            presenter.present(picker, animated: true)
        #else
            completion(.unavailable("Image selection is not supported on this platform."))
        #endif
    }

    @MainActor
    static func presentTileSetPicker(
        directoryURL: URL,
        completion: @escaping @MainActor (AssetFilePickerResult) -> Void
    ) {
        #if canImport(AppKit)
            let panel = NSOpenPanel()
            panel.title = L10n.text("Link Tile Source")
            panel.prompt = L10n.text("Link")
            panel.message = L10n.text("Choose a .tileset file inside this project's Assets folder.")
            panel.directoryURL = directoryURL
            panel.canChooseDirectories = false
            panel.canChooseFiles = true
            panel.allowsMultipleSelection = false
            panel.canCreateDirectories = false
            panel.resolvesAliases = true
            panel.begin { response in
                completion(response == .OK ? .selected(panel.urls) : .cancelled)
            }
        #elseif os(Windows)
            Task { completion(await WindowsProjectFilePicker.files(title: L10n.text("Link Tile Source"), extensions: ["tileset"], allowsMultipleSelection: false, directory: directoryURL)) }
        #elseif os(Linux)
            Task { completion(await LinuxProjectFilePicker.files(title: L10n.text("Link Tile Source"), extensions: ["tileset"], allowsMultipleSelection: false, directory: directoryURL)) }
        #elseif (os(iOS) || os(visionOS))
            guard let presenter = activeViewController() else {
                completion(.unavailable("AdaEditor has no active window from which to open Files."))
                return
            }
            let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.item], asCopy: false)
            picker.directoryURL = directoryURL
            let delegate = BuildFileDocumentPickerDelegate(completion: completion)
            activeBuildFilePickerDelegate = delegate
            picker.delegate = delegate
            picker.allowsMultipleSelection = false
            presenter.present(picker, animated: true)
        #else
            completion(.unavailable("Tile source selection is not supported on this platform."))
        #endif
    }

    static func projectDirectoryURL(fromPickerSelection selectedURL: URL) -> URL {
        if selectedURL.lastPathComponent == "Package.swift" {
            return selectedURL.deletingLastPathComponent().standardizedFileURL
        }

        if (try? selectedURL.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true {
            return selectedURL.standardizedFileURL
        }

        return selectedURL.deletingLastPathComponent().standardizedFileURL
    }

    static func projectLocationURL(fromPickerSelection selectedURL: URL) -> URL {
        if (try? selectedURL.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true {
            return selectedURL.standardizedFileURL
        }

        return selectedURL.deletingLastPathComponent().standardizedFileURL
    }

    #if (os(iOS) || os(visionOS))
        @MainActor
        private static var activeProjectPickerDelegate: ProjectDocumentPickerDelegate?
        @MainActor
        private static var activeAgentContextPickerDelegate: AgentContextDocumentPickerDelegate?
#if canImport(PhotosUI) && (os(iOS) || os(visionOS))
        @MainActor
        private static var activeAgentPhotoPickerDelegate: AgentPhotoPickerDelegate?
#endif
        @MainActor
        private static var activeProjectLocationPickerDelegate: ProjectLocationDocumentPickerDelegate?
        @MainActor
        private static var activeAtlasImagePickerDelegate: AtlasImageDocumentPickerDelegate?
        @MainActor
        private static var activeBuildFilePickerDelegate: BuildFileDocumentPickerDelegate?

        @MainActor
        private static func activeViewController() -> UIViewController? {
            let root = UIApplication.shared.connectedScenes
                .compactMap { $0 as? UIWindowScene }
                .flatMap(\.windows)
                .first(where: \.isKeyWindow)?
                .rootViewController
            var current = root
            while let presented = current?.presentedViewController {
                current = presented
            }
            return current
        }

        @MainActor
        private final class ProjectDocumentPickerDelegate: NSObject, UIDocumentPickerDelegate {
            private let completion: @MainActor (URL?) -> Void

            init(completion: @escaping @MainActor (URL?) -> Void) {
                self.completion = completion
            }

            func documentPicker(_: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
                finish(
                    with: urls.first.map {
                        projectDirectoryURL(fromPickerSelection: retainSecurityScopedAccess(to: $0))
                    }
                )
            }

            func documentPickerWasCancelled(_: UIDocumentPickerViewController) {
                finish(with: nil)
            }

            private func finish(with url: URL?) {
                completion(url)
                activeProjectPickerDelegate = nil
            }
        }

        @MainActor
        private final class ProjectLocationDocumentPickerDelegate: NSObject, UIDocumentPickerDelegate {
            private let completion: @MainActor (ProjectLocationPickerResult) -> Void

            init(completion: @escaping @MainActor (ProjectLocationPickerResult) -> Void) {
                self.completion = completion
            }

            func documentPicker(_: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
                guard let selectedURL = urls.first else {
                    finish(with: .unavailable("Files did not return a selected folder."))
                    return
                }
                let locationURL = projectLocationURL(fromPickerSelection: retainSecurityScopedAccess(to: selectedURL))
                finish(with: .selected(retainSecurityScopedAccess(to: locationURL)))
            }

            func documentPickerWasCancelled(_: UIDocumentPickerViewController) {
                finish(with: .cancelled)
            }

            private func finish(with result: ProjectLocationPickerResult) {
                completion(result)
                activeProjectLocationPickerDelegate = nil
            }
        }

        @MainActor
        private final class AgentContextDocumentPickerDelegate: NSObject, UIDocumentPickerDelegate {
            private let completion: @MainActor (AssetFilePickerResult) -> Void

            init(completion: @escaping @MainActor (AssetFilePickerResult) -> Void) {
                self.completion = completion
            }

            func documentPicker(_: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
                guard !urls.isEmpty else {
                    finish(with: .unavailable("Files did not return any selected files."))
                    return
                }
                finish(with: .selected(urls))
            }

            func documentPickerWasCancelled(_: UIDocumentPickerViewController) {
                finish(with: .cancelled)
            }

            private func finish(with result: AssetFilePickerResult) {
                completion(result)
                activeAgentContextPickerDelegate = nil
            }
        }

#if canImport(PhotosUI) && (os(iOS) || os(visionOS))
        @MainActor
        private final class AgentPhotoPickerDelegate: NSObject, PHPickerViewControllerDelegate {
            private let completion: @MainActor (AssetFilePickerResult) -> Void

            init(completion: @escaping @MainActor (AssetFilePickerResult) -> Void) {
                self.completion = completion
            }

            func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
                picker.dismiss(animated: true)
                guard let provider = results.first?.itemProvider else {
                    finish(with: .cancelled)
                    return
                }
                let destinationDirectory = FileManager.default.temporaryDirectory
                    .appendingPathComponent("AdaEditorAgentPhotos", isDirectory: true)
                let destinationName = UUID().uuidString
                provider.loadFileRepresentation(forTypeIdentifier: UTType.image.identifier) { [weak self] sourceURL, error in
                    guard let sourceURL, error == nil else {
                        Task { @MainActor in
                            self?.finish(with: .unavailable("The selected photo could not be loaded."))
                        }
                        return
                    }
                    do {
                        try FileManager.default.createDirectory(at: destinationDirectory, withIntermediateDirectories: true)
                        let destination = destinationDirectory
                            .appendingPathComponent(destinationName)
                            .appendingPathExtension(sourceURL.pathExtension.isEmpty ? "img" : sourceURL.pathExtension)
                        try FileManager.default.copyItem(at: sourceURL, to: destination)
                        Task { @MainActor in self?.finish(with: .selected([destination])) }
                    } catch {
                        Task { @MainActor in
                            self?.finish(with: .unavailable("The selected photo could not be saved."))
                        }
                    }
                }
            }

            private func finish(with result: AssetFilePickerResult) {
                completion(result)
                activeAgentPhotoPickerDelegate = nil
            }
        }
#endif

        @MainActor
        private final class AtlasImageDocumentPickerDelegate: NSObject, UIDocumentPickerDelegate {
            private let completion: @MainActor (AssetFilePickerResult) -> Void

            init(completion: @escaping @MainActor (AssetFilePickerResult) -> Void) {
                self.completion = completion
            }

            func documentPicker(_: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
                guard !urls.isEmpty else {
                    finish(with: .unavailable("Files did not return any images."))
                    return
                }
                finish(with: .selected(urls.map { retainSecurityScopedAccess(to: $0) }))
            }

            func documentPickerWasCancelled(_: UIDocumentPickerViewController) {
                finish(with: .cancelled)
            }

            private func finish(with result: AssetFilePickerResult) {
                completion(result)
                activeAtlasImagePickerDelegate = nil
            }
        }

        @MainActor
        private final class BuildFileDocumentPickerDelegate: NSObject, UIDocumentPickerDelegate {
            private let completion: @MainActor (AssetFilePickerResult) -> Void

            init(completion: @escaping @MainActor (AssetFilePickerResult) -> Void) {
                self.completion = completion
            }

            func documentPicker(_: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
                finish(with: .selected(urls))
            }

            func documentPickerWasCancelled(_: UIDocumentPickerViewController) {
                finish(with: .cancelled)
            }

            private func finish(with result: AssetFilePickerResult) {
                completion(result)
                activeBuildFilePickerDelegate = nil
            }
        }

    #endif

    @MainActor
    static func retainSecurityScopedAccess(to url: URL) -> URL {
        #if canImport(AppKit) || (os(iOS) || os(visionOS))
            let key = url.standardizedFileURL.path
            if securityScopedAccesses[key] == nil {
                let access = SecurityScopedURLAccess(url: url)
                if access.isAccessing {
                    securityScopedAccesses[key] = access
                }
            }
        #endif
        return url
    }

    #if canImport(AppKit) || (os(iOS) || os(visionOS))
        @MainActor
        private static var securityScopedAccesses: [String: SecurityScopedURLAccess] = [:]
        private final class SecurityScopedURLAccess {
            let isAccessing: Bool
            private let url: URL

            init(url: URL) {
                self.url = url
                self.isAccessing = url.startAccessingSecurityScopedResource()
            }

            deinit {
                if isAccessing {
                    url.stopAccessingSecurityScopedResource()
                }
            }
        }
    #endif
}
