@_spi(AdaEngine) import AdaEngine
import Foundation

/// Coalesces filesystem events before refreshing the observable project tree.
@MainActor
final class EditorProjectFileWatcher {
    /// The watched folder.
    private let root: URL
    /// Its path inside the project, when it is not the project itself.
    private let folder: String?
    private let includesPortableMetadata: Bool
    private let onChange: @MainActor ([String]) -> Void
    private var watcher: FileWatcher?
    private var pendingTask: Task<Void, Never>?
    private var pendingPaths = Set<String>()
    private var generation = UUID()
    private var rootAliases: Set<String> = []

    init(root: URL, folder: String? = nil, includesPortableMetadata: Bool = false, onChange: @escaping @MainActor ([String]) -> Void) {
        let project = root.resolvingSymlinksInPath()
        self.root = folder.map { project.appendingPathComponent($0, isDirectory: true) } ?? project
        self.folder = folder
        self.includesPortableMetadata = includesPortableMetadata
        self.onChange = onChange
    }

    deinit {
        pendingTask?.cancel()
        watcher?.stop()
    }

    func start() throws {
        var isDirectory: ObjCBool = false
        // The Windows backend cannot open a folder that does not exist.
        guard watcher == nil, FileManager.default.fileExists(atPath: root.path, isDirectory: &isDirectory), isDirectory.boolValue else {
            return
        }
        let token = generation
        let watcher = FileWatcher(paths: [try AbsolutePath(validating: root.path)], latency: 0.15) { [weak self] paths in
            Task { @MainActor [weak self] in
                guard let self, self.generation == token, self.watcher != nil else {
                    return
                }
                self.enqueue(paths)
            }
        }
        self.watcher = watcher
        do {
            try watcher.start()
        } catch {
            self.watcher = nil
            throw error
        }
    }

    func stop() {
        generation = UUID()
        pendingTask?.cancel()
        pendingTask = nil
        pendingPaths.removeAll()
        watcher?.stop()
        watcher = nil
    }

    private func relativePath(for path: AbsolutePath) -> String? {
        let absolute = Self.withForwardSlashes(path.pathString)
        for alias in rootAliases.union([Self.withForwardSlashes(root.path)]) {
            if absolute == alias {
                return ""
            }
            if absolute.hasPrefix(alias + "/") {
                return String(absolute.dropFirst(alias.count + 1))
            }
        }
        // FSEvents uses physical paths such as /private/var; Foundation may use
        // /var. Resolve the surviving root, never a file that was just deleted.
        var ancestor = URL(fileURLWithPath: absolute)
        // Counted, because a Windows drive root never becomes "/".
        for _ in ancestor.pathComponents.dropFirst() {
            if ancestor.resolvingSymlinksInPath().path == root.path {
                let alias = ancestor.path
                rootAliases.insert(alias)
                return absolute == alias ? "" : String(absolute.dropFirst(alias.count + 1))
            }
            ancestor.deleteLastPathComponent()
        }
        return nil
    }

    private static func withForwardSlashes(_ path: String) -> String {
        #if os(Windows)
            return path.replacingOccurrences(of: "\\", with: "/")
        #else
            return path
        #endif
    }

    private func enqueue(_ paths: [AbsolutePath]) {
        let ignored: Set<String> = [".git", ".lore", ".build", ".builds", ".swiftpm", "DerivedData", ".DS_Store"]
        let relativePaths = paths.compactMap { path -> String? in
            guard let relative = relativePath(for: path) else {
                return nil
            }
            guard !relative.split(separator: "/").contains(where: { ignored.contains(String($0)) }) else {
                return nil
            }
            if relative.split(separator: "/").contains(".ada") {
                guard includesPortableMetadata,
                      relative == ".ada" || relative == ".ada/project.json" ||
                      relative == ".ada/skills" || relative.hasPrefix(".ada/skills/") else {
                    return nil
                }
            }
            guard let folder else {
                return relative
            }
            return relative.isEmpty ? folder : "\(folder)/\(relative)"
        }
        guard !relativePaths.isEmpty else {
            return
        }
        pendingPaths.formUnion(relativePaths)
        pendingTask?.cancel()
        pendingTask = Task { [weak self] in
            do {
                try await Task.sleep(for: .milliseconds(200))
            } catch { return }
            guard let self else {
                return
            }
            let changed = self.pendingPaths.sorted()
            self.pendingPaths.removeAll()
            self.pendingTask = nil
            self.onChange(changed)
        }
    }
}

extension EditorViewModel {
    func startProjectFileWatching() {
        #if os(macOS) || os(Windows) || os(Linux)
            guard projectFileWatcher == nil, let projectURL else {
                return
            }
            // Linux needs one watch per directory, so watching the whole project would walk build folders on the
            // main thread and could exceed the system limit. Only the tweak folder is followed there.
            #if os(Linux)
                let folder: String? = EditorTweakStore.directoryName
            #else
                let folder: String? = nil
            #endif
            let watcher = EditorProjectFileWatcher(root: projectURL, folder: folder) { [weak self] paths in
                self?.watchedFilesDidChange(paths, in: projectURL)
            }
            do {
                try watcher.start()
                projectFileWatcher = watcher
                #if os(macOS)
                    refreshProjectFiles(logsRefresh: false)
                #endif
            } catch {
                appendOutput("Unable to watch project files: \(error.localizedDescription)")
            }
        #endif
    }

    func stopProjectFileWatching() {
        projectFileWatcher?.stop()
        projectFileWatcher = nil
    }

    /// Windows and Linux follow tweak files only; the rest of the project refreshes on demand there.
    private func watchedFilesDidChange(_ paths: [String], in projectURL: URL) {
        tweaksStorage?.projectFilesDidChange(paths)
        #if os(macOS)
            refreshProjectFiles(logsRefresh: false)
            refreshSourceControl()
            sourceReferenceFilesDidChange(paths.filter { !$0.isEmpty }.map { projectURL.appendingPathComponent($0) })
            for path in paths where !path.isEmpty {
                reloadOpenProjectFile(relativePath: path)
            }
            if paths.contains(where: { $0.isEmpty || $0.lowercased().hasSuffix(".ada") }) {
                scheduleAdaScriptHotReload()
            }
        #endif
    }
}
