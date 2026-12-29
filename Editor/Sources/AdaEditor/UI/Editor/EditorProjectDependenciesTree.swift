import AdaScriptCompilerCore
import Foundation

enum EditorProjectDependencyRow: Equatable, Sendable {
    case folder
    case source(installationPath: String)
    case status
}

enum EditorProjectDependenciesTree {
    typealias Item = EditorProjectSidebarViewModel.Item

    static let rootID = "dependency:"
    private static let storagePath = ".ada/libraries"
    static let restoreNeeded = "Restore needed"
    static let invalidLock = "Unable to read dependencies"
    static let unavailable = "Library source is unavailable"

    nonisolated static func ownsDocument(_ id: String) -> Bool {
        id.hasPrefix(rootID + "/")
    }

    nonisolated static func displayPath(for path: String) -> String {
        let prefix = "/" + rootID + "/"
        return path.hasPrefix(prefix) ? "@" + String(path.dropFirst(prefix.count)) : path
    }

    nonisolated static func containsStorage(_ url: URL, in projectURL: URL) -> Bool {
        let storage = projectURL.resolvingSymlinksInPath().appendingPathComponent(storagePath).standardizedFileURL.path
        let candidate = url.resolvingSymlinksInPath().standardizedFileURL.path
        #if os(Windows)
            let normalized = storage.lowercased()
            let path = candidate.lowercased()
            return path == normalized || path.hasPrefix(normalized + "/")
        #else
            return candidate == storage || candidate.hasPrefix(storage + "/")
        #endif
    }

    nonisolated static func items(at projectURL: URL?) -> [Item] {
        #if os(macOS) || os(Windows) || os(Linux)
            guard let projectURL else {
                return []
            }
            let root = row(id: rootID, title: "Dependencies", level: 0, dependency: .folder)
            do {
                let libraries = try AdaScriptLibraryLock.load(at: projectURL).orderedLibraries()
                guard !libraries.isEmpty else {
                    return []
                }
                return [root] + libraries.sorted { $0.manifest.id < $1.manifest.id }.flatMap { library in
                    libraryItems(for: library, at: projectURL)
                }
            } catch {
                return [root, row(id: rootID + "/:status", title: invalidLock, level: 1, dependency: .status)]
            }
        #else
            return []
        #endif
    }

    nonisolated private static func libraryItems(for library: AdaScriptLockedLibrary, at projectURL: URL) -> [Item] {
        let packageID = rootID + "/" + library.manifest.id
        var rows = [row(id: packageID, title: library.manifest.id, level: 1, dependency: .folder)]
        var addedFolders: Set<String> = []
        var needsRestore = false
        for path in library.manifest.sources.sorted() {
            let installationPath = "\(storagePath)/\(library.directory)/\(path)"
            guard readSource(at: installationPath, in: projectURL) != nil else {
                needsRestore = true
                continue
            }
            let components = path.split(separator: "/")
            guard let file = components.last else {
                continue
            }
            var parent = packageID
            for (depth, component) in components.dropLast().enumerated() {
                parent += "/" + component
                if addedFolders.insert(parent).inserted {
                    rows.append(row(id: parent, title: String(component), level: depth + 2, dependency: .folder))
                }
            }
            rows.append(row(
                id: packageID + "/" + path,
                title: String(file),
                level: components.count + 1,
                dependency: .source(installationPath: installationPath)
            ))
        }
        if needsRestore {
            rows.append(row(id: packageID + "/:status", title: restoreNeeded, level: 2, dependency: .status))
        }
        return rows
    }

    nonisolated private static func row(id: String, title: String, level: Int, dependency: EditorProjectDependencyRow) -> Item {
        let kind: EditorProjectFileKind = switch dependency {
        case .folder: .folder
        case .source: .text(.ada)
        case .status: .unsupported
        }
        return Item(
            id: id,
            disclosure: "",
            icon: "",
            title: title,
            relativePath: "/" + id,
            level: level,
            isActive: false,
            isFolder: dependency == .folder,
            kind: kind,
            dependency: dependency
        )
    }

    nonisolated private static func readSource(at installationPath: String, in projectURL: URL) -> String? {
        guard let url = try? AdaScriptLibraryLock.containedURL(installationPath, in: projectURL),
              let info = try? url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey]),
              info.isRegularFile == true, let size = info.fileSize, size <= 1_024 * 1_024 else {
            return nil
        }
        return try? String(contentsOf: url, encoding: .utf8)
    }

    nonisolated static func document(for item: Item, at projectURL: URL) -> EditorTextDocument {
        let content: String?
        if case let .source(installationPath) = item.dependency {
            content = readSource(at: installationPath, in: projectURL)
        } else {
            content = nil
        }
        return document(id: item.id, title: item.title, content: content)
    }

    nonisolated static func document(id: String, title: String, content: String? = nil) -> EditorTextDocument {
        EditorTextDocument(
            id: id,
            title: title,
            relativePath: "/" + id,
            language: .ada,
            content: content ?? "",
            lastSavedContent: content,
            isReadOnly: true,
            errorMessage: content == nil ? unavailable : nil,
            statusMessage: "Read-only library source"
        )
    }
}

extension EditorViewModel {
    func openProjectDependency(id: String) {
        guard let item = projectSidebar.dependencyItems.first(where: { $0.id == id }), let projectURL else {
            return
        }
        switch item.dependency {
        case .folder:
            projectSidebar.select(item)
            projectSidebar.toggleFolder(item)
        case .source:
            if interface.mode == .agent { interface.showsArtifact = true }
            projectSidebar.select(item)
            let document = EditorProjectDependenciesTree.document(for: item, at: projectURL)
            if let current = workbench.textDocument(id: id), current.content == document.content,
               current.errorMessage == document.errorMessage {
                selectWorkbenchDocument(id: id)
            } else {
                workbench.open(.text(document))
                refreshPreviewForActiveDocument()
            }
        case .status, nil:
            break
        }
    }

    func refreshProjectDependencies() {
        guard let projectURL else {
            return
        }
        let rows = EditorProjectDependenciesTree.items(at: projectURL)
        projectSidebar.replaceDependencyItems(rows)

        let sourceRows: [(String, EditorProjectSidebarViewModel.Item)] = rows.compactMap { item in
            if case .source = item.dependency {
                return (item.id, item)
            }
            return nil
        }
        let sources = Dictionary(uniqueKeysWithValues: sourceRows)
        for (index, document) in workbench.openDocuments.enumerated() {
            guard case let .text(current) = document,
                  EditorProjectDependenciesTree.ownsDocument(current.id) else {
                continue
            }
            let updated = sources[current.id].map { EditorProjectDependenciesTree.document(for: $0, at: projectURL) }
                ?? EditorProjectDependenciesTree.document(id: current.id, title: current.title)
            if updated.content != current.content || updated.errorMessage != current.errorMessage {
                workbench.textSelections.removeValue(forKey: current.id)
                workbench.openDocuments[index] = .text(updated)
            }
        }
    }
}
