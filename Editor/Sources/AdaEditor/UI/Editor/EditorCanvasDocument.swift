@_spi(AdaEngine) import AdaEngine
import Foundation
import Observation

struct EditorCanvasDocument: Codable, Equatable, Sendable {
    enum Kind: String, Codable, Equatable, Sendable, CaseIterable {
        case note, text, table, document, image, video, audio, model, scene, asset

        static func assetKind(for url: URL) -> Self {
            let ext = url.pathExtension.lowercased()
            if ["mp4", "m4v", "mov", "webm", "avi", "mkv", "mpeg", "mpg"].contains(ext) {
                return .video
            }
            if EditorModelResource.extensions.contains(ext) {
                return .model
            }
            switch EditorViewModel.fileKind(for: url, isDirectory: false) {
            case .image: return .image
            case .audio: return .audio
            case .scene: return .scene
            case .text(.markdown), .text(.plainText): return .document
            default: return .asset
            }
        }

        var suppliesReference: Bool {
            self == .note || self == .text || self == .document || self == .image
        }

        var isText: Bool { self == .text || self == .note }

        var supportsComposer: Bool {
            switch self {
            case .image, .model, .scene, .video, .audio: true
            default: false
            }
        }

        var cardSize: Size {
            switch self {
            case .note, .text, .document: Size(width: 248, height: 156)
            case .image, .video, .model, .scene: Size(width: 248, height: 220)
            case .table: Size(width: 312, height: 174)
            case .audio, .asset: Size(width: 248, height: 126)
            }
        }
    }

    enum Tint: String, Codable, CaseIterable, Sendable {
        case blue, green, amber, purple, rose
    }

    struct TextSize: Codable, Equatable, Sendable {
        var width: Float
        var height: Float

        var size: Size {
            Size(
                width: min(680, max(180, width.isFinite ? width : 248)),
                height: min(580, max(104, height.isFinite ? height : 156))
            )
        }
    }

    struct Node: Codable, Equatable, Identifiable, Sendable {
        var id: String
        var text: String
        var x: Float
        var y: Float
        var kind: Kind?
        var assetPath: String?
        var cells: [String]?
        var generates: Bool?
        var inputs: [String]?
        var draftScene: String?
        var textSize: TextSize?
        var tint: Tint?
        var modelID: String?
        var imageSize: String?
        var imageQuality: String?

        var cardSize: Size {
            type.isText ? textSize?.size ?? type.cardSize : type.cardSize
        }

        var type: Kind { kind ?? .note }
    }

    static let fileExtension = "canvas"
    static let currentVersion = 4
    static let legacyAssetVersion = 3
    static let emptyContents = "{\"version\":1,\"nodes\":[]}\n"
    static let tableCellCount = 6
    static let titleHeight: Float = 27

    var version: Int
    var nodes: [Node]
}

@Observable
@MainActor
final class EditorCanvasDocumentModel {
    let canvas = EditorNodeCanvasState()
    let interaction = EditorNodeCanvasInteraction()
    private(set) var document: EditorCanvasDocument?
    private(set) var selection: Set<String> = []
    private(set) var isReadOnly = true
    private(set) var issue: String?
    private(set) var generationIssues: [String: String] = [:]
    private var jobs: [String: GenerationJob] = [:]
    private var pendingResize: (id: String, size: Size)?

    private struct GenerationJob {
        var token: UUID
        var task: Task<Void, Never>
    }
    @ObservationIgnored var onChange: (() -> Void)?
    var viewportSize: Size = .zero

    private let url: URL?
    private let projectURL: URL?
    private var savedDocument: EditorCanvasDocument?
    @ObservationIgnored private var savedBytes: Data?

    var isDirty: Bool { document != savedDocument }

    var selectedNote: EditorCanvasDocument.Node? {
        guard selection.count == 1, let id = selection.first else {
            return nil
        }
        return document?.nodes.first { $0.id == id }
    }

    init(url: URL?, projectURL: URL? = nil) {
        self.url = url
        self.projectURL = projectURL
        interaction.select = { [weak self] in self?.selection = $0 }
        interaction.move = { [weak self] positions in
            guard let self, !self.isReadOnly else {
                return
            }
            self.canvas.setPreviewPositions(positions)
        }
        interaction.resize = { [weak self] id, size in
            guard let self, !self.isReadOnly else {
                return
            }
            self.pendingResize = (id, EditorCanvasDocument.TextSize(width: size.width, height: size.height).size)
        }
        interaction.commit = { [weak self] in
            guard let self else {
                return
            }
            if let pendingResize = self.pendingResize {
                self.resizeText(pendingResize.id, to: pendingResize.size)
                self.pendingResize = nil
            } else {
                self.moveCards(self.canvas.previewPositions)
                self.canvas.setPreviewPositions([:])
            }
        }
        interaction.cancel = { [weak self] in
            self?.pendingResize = nil
            self?.canvas.setPreviewPositions([:])
        }
        interaction.replacesExistingInput = false
        interaction.connect = { [weak self] source, target in self?.connect(source.node, to: target.node) }
        load()
    }

    func addNote() {
        addCard(.note)
    }

    func addText() {
        addCard(.text)
    }

    func addTable() {
        addCard(.table)
    }

    func addMedia(_ kind: EditorCanvasDocument.Kind) {
        guard kind.supportsComposer else {
            return
        }
        addCard(kind, generates: true)
    }

    func selectCard(_ id: String) {
        selection = [id]
    }

    func size(for node: EditorCanvasDocument.Node) -> Size {
        pendingResize?.id == node.id ? pendingResize?.size ?? node.cardSize : node.cardSize
    }

    func resizeText(_ id: String, to size: Size) {
        let clamped = EditorCanvasDocument.TextSize(width: size.width, height: size.height).size
        editCard(id) { node in
            guard node.type.isText, node.cardSize != clamped else {
                return
            }
            node.textSize = .init(width: clamped.width, height: clamped.height)
        }
    }

    func setTint(_ tint: EditorCanvasDocument.Tint?, for id: String) {
        editCard(id) { $0.tint = tint }
    }

    func setModel(_ modelID: String?, for id: String) {
        editCard(id) { $0.modelID = modelID }
    }

    func setImageSize(_ size: String?, for id: String) {
        editCard(id) { $0.imageSize = size }
    }

    func setImageQuality(_ quality: String?, for id: String) {
        editCard(id) { $0.imageQuality = quality }
    }

    var wires: [EditorNodeCanvasWire] {
        let nodes = document?.nodes ?? []
        let sources = Set(nodes.filter(\.type.suppliesReference).map(\.id))
        return nodes.filter(\.type.supportsComposer).flatMap { target in
            (target.inputs ?? []).filter { sources.contains($0) }.map { source in
                EditorNodeCanvasWire(
                    source: .init(node: source, port: "reference", isOutput: true),
                    target: .init(node: target.id, port: "context", isOutput: false),
                    type: "canvas-reference"
                )
            }
        }
    }

    func node(_ id: String) -> EditorCanvasDocument.Node? {
        document?.nodes.first { $0.id == id }
    }

    func connect(_ source: String, to target: String) {
        guard source != target, node(source)?.type.suppliesReference == true, !references(source, include: target) else {
            return
        }
        editCard(target) { node in
            guard node.type.supportsComposer, !(node.inputs ?? []).contains(source) else {
                return
            }
            node.inputs = (node.inputs ?? []) + [source]
        }
    }

    private func references(_ source: String, include target: String) -> Bool {
        let byID = Dictionary(uniqueKeysWithValues: (document?.nodes ?? []).map { ($0.id, $0) })
        var pending = byID[source]?.inputs ?? []
        var visited: Set<String> = []
        while let id = pending.popLast() {
            if id == target {
                return true
            }
            if visited.insert(id).inserted {
                pending.append(contentsOf: byID[id]?.inputs ?? [])
            }
        }
        return false
    }

    func disconnect(_ source: String, from target: String) {
        editCard(target) { node in
            guard node.inputs?.contains(source) == true else {
                return
            }
            node.inputs?.removeAll { $0 == source }
        }
    }

    func editPrompt(_ id: String, text: String) {
        editCard(id) { node in
            guard node.type.supportsComposer else {
                return
            }
            node.text = text
        }
    }

    func isGenerating(_ id: String) -> Bool { jobs[id] != nil }

    func cancelGeneration(_ id: String) {
        jobs.removeValue(forKey: id)?.task.cancel()
    }

    func cancelGenerations() {
        for job in jobs.values { job.task.cancel() }
        jobs.removeAll()
    }

    @discardableResult
    func generate(
        _ id: String, author: @escaping EditorCanvasGenerationService.Author, onAsset: @escaping (String) -> Void
    ) -> Task<Void, Never>? {
        guard let projectURL else {
            return nil
        }
        let run: EditorCanvasGenerationService.Run = { request in
            let script = try await author(request)
            return { try EditorCanvasGenerationService(projectURL: projectURL).render(script, kind: request.kind) }
        }
        return generate(id, run: run, onAsset: onAsset)
    }

    @discardableResult
    func generate(
        _ id: String, run: @escaping EditorCanvasGenerationService.Run, onAsset: @escaping (String) -> Void
    ) -> Task<Void, Never>? {
        guard !isReadOnly, let projectURL, !isGenerating(id) else {
            return nil
        }
        let request: EditorCanvasGenerationRequest
        do {
            request = try generationRequest(id, projectURL: projectURL)
        } catch {
            generationIssues[id] = error.localizedDescription
            return nil
        }
        let token = UUID()
        generationIssues[id] = nil
        let task = Task { @MainActor [weak self] in
            do {
                let publish = try await run(request)
                try Task.checkCancellation()
                guard let self, self.jobs[id]?.token == token else {
                    return
                }
                guard try self.generationRequest(id, projectURL: projectURL) == request else {
                    throw EditorCanvasGenerationFailure("The references changed. Generate again to use the latest version.")
                }
                let output = try publish()
                self.editCard(id) {
                    $0.assetPath = output.assetPath
                    $0.draftScene = output.sceneYAML
                }
                onAsset(output.assetPath)
            } catch {
                if self?.jobs[id]?.token == token {
                    self?.generationIssues[id] = error.localizedDescription
                }
            }
            if self?.jobs[id]?.token == token {
                self?.jobs[id] = nil
            }
        }
        jobs[id] = GenerationJob(token: token, task: task)
        return task
    }

    func saveScene(_ id: String) -> String? {
        guard !isReadOnly, !isGenerating(id), let projectURL, let yaml = node(id)?.draftScene else {
            return nil
        }
        guard let node = node(id), assetURL(for: node) != nil else {
            generationIssues[id] = "The generated scene model is missing."
            return nil
        }
        do {
            let path = try EditorCanvasGenerationService(projectURL: projectURL).saveScene(yaml)
            editCard(id) { node in
                node.assetPath = path
                node.draftScene = nil
            }
            generationIssues[id] = nil
            return path
        } catch {
            generationIssues[id] = error.localizedDescription
            return nil
        }
    }

    private func generationRequest(_ id: String, projectURL: URL) throws -> EditorCanvasGenerationRequest {
        guard let target = node(id), target.type == .model || target.type == .scene || target.type == .image else {
            throw EditorCanvasGenerationFailure("Select a generation card.")
        }
        let byID = Dictionary(uniqueKeysWithValues: (document?.nodes ?? []).map { ($0.id, $0) })
        var references: [EditorCanvasGenerationRequest.Reference] = []
        var imageBytes = 0
        var textBytes = target.text.utf8.count
        for input in target.inputs ?? [] {
            guard let card = byID[input], card.type.suppliesReference else {
                throw EditorCanvasGenerationFailure("A linked reference is missing.")
            }
            if card.type == .image {
                guard let url = assetURL(for: card),
                      let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize,
                      size > 0, size <= 24 * 1024 * 1024 - imageBytes else {
                    throw EditorCanvasGenerationFailure("The linked images are missing or exceed 24 MB in total.")
                }
                imageBytes += size
                var attachment = EditorAgentAttachmentContext.attachment(forFileAt: url, projectURL: projectURL)
                guard attachment.mimeType.hasPrefix("image/") else {
                    throw EditorCanvasGenerationFailure("The linked image format is unsupported.")
                }
                attachment.id = card.id
                let bytes = try Data(contentsOf: url)
                guard bytes.count == size else {
                    throw EditorCanvasGenerationFailure("The linked image changed. Generate again to use the latest version.")
                }
                references.append(.image(attachment, bytes))
            } else {
                var text = card.text
                if card.type == .document {
                    guard let url = assetURL(for: card),
                          let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize,
                          size <= 64 * 1024 else {
                        throw EditorCanvasGenerationFailure("A linked document is missing or larger than 64 KB.")
                    }
                    text = try String(contentsOf: url, encoding: .utf8)
                }
                textBytes += text.utf8.count
                if !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    references.append(.text(text))
                }
            }
        }
        guard textBytes <= 64 * 1024 else {
            throw EditorCanvasGenerationFailure("The brief and text references exceed 64 KB in total.")
        }
        guard !target.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !references.isEmpty else {
            throw EditorCanvasGenerationFailure("Write a brief or link a reference first.")
        }
        return .init(
            kind: target.type,
            prompt: target.text,
            references: references,
            modelID: target.modelID,
            imageSize: target.imageSize,
            imageQuality: target.imageQuality
        )
    }

    func addAssets(_ urls: [URL]) {
        for url in urls {
            guard let path = relativeAssetPath(url) else {
                continue
            }
            addCard(EditorCanvasDocument.Kind.assetKind(for: url), assetPath: path)
        }
    }

    func attachAsset(_ url: URL, to id: String) {
        guard let path = relativeAssetPath(url), let target = node(id), target.type == .assetKind(for: url) else {
            return
        }
        cancelGeneration(id)
        generationIssues[id] = nil
        editCard(id) { node in
            node.assetPath = path
            node.draftScene = nil
        }
    }

    private func relativeAssetPath(_ url: URL) -> String? {
        let resolved = url.resolvingSymlinksInPath().standardizedFileURL
        guard let prefix = projectPathPrefix, resolved.path.hasPrefix(prefix),
              resolved != self.url?.resolvingSymlinksInPath().standardizedFileURL,
              (try? resolved.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true else {
            return nil
        }
        return String(resolved.path.dropFirst(prefix.count))
    }

    func assetURL(for node: EditorCanvasDocument.Node) -> URL? {
        guard let projectURL, let prefix = projectPathPrefix, let path = node.assetPath, !path.isEmpty else {
            return nil
        }
        let candidate = projectURL.resolvingSymlinksInPath().appendingPathComponent(path).resolvingSymlinksInPath().standardizedFileURL
        guard candidate.path.hasPrefix(prefix),
              (try? candidate.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true else {
            return nil
        }
        return candidate
    }

    private var projectPathPrefix: String? {
        guard let path = projectURL?.resolvingSymlinksInPath().standardizedFileURL.path else {
            return nil
        }
        return path.hasSuffix("/") ? path : path + "/"
    }

    private func addCard(_ kind: EditorCanvasDocument.Kind, assetPath: String? = nil, generates: Bool? = nil) {
        guard !isReadOnly, let document else {
            return
        }
        let geometry = EditorNodeCanvasGeometry(nodes: [], pan: canvas.pan, zoom: canvas.zoom)
        let inset = Vector2(24, 24)
        let viewport = Rect(x: 0, y: 0, width: viewportSize.width, height: viewportSize.height)
        let visibleCard = document.nodes.last { card in
            let point = geometry.screen([card.x, card.y])
            return viewport.contains(point: Point(point.x, point.y))
        }
        let position = visibleCard.map { card in
            if generates == true {
                return Vector2(card.x + card.cardSize.width + 66, card.y)
            }
            return Vector2(card.x, card.y + card.cardSize.height + 24)
        } ?? geometry.world(inset)
        let node = EditorCanvasDocument.Node(
            id: UUID().uuidString,
            text: "",
            x: position.x,
            y: position.y,
            kind: kind == .note ? nil : kind,
            assetPath: assetPath,
            cells: kind == .table ? Array(repeating: "", count: EditorCanvasDocument.tableCellCount) : nil,
            generates: generates
        )
        edit {
            if kind != .note {
                $0.version = max($0.version, EditorCanvasDocument.legacyAssetVersion)
            }
            $0.nodes.append(node)
        }
        selection = [node.id]
        let screenPosition = geometry.screen(position)
        var pan = canvas.pan
        if viewportSize.height > 0, screenPosition.y + node.cardSize.height * canvas.zoom > viewportSize.height {
            pan.y = inset.y - position.y * canvas.zoom
        }
        if viewportSize.width > 0, screenPosition.x + node.cardSize.width * canvas.zoom > viewportSize.width {
            let edge = max(inset.x, viewportSize.width - node.cardSize.width * canvas.zoom - inset.x)
            pan.x = edge - position.x * canvas.zoom
        }
        canvas.setPan(pan)
    }

    func editNote(_ id: String, text: String) {
        editCard(id) { node in
            guard node.type == .note || node.type == .text else {
                return
            }
            node.text = text
        }
    }

    func editCell(_ id: String, index: Int, text: String) {
        editCard(id) { node in
            guard node.type == .table, var cells = node.cells, cells.indices.contains(index) else {
                return
            }
            cells[index] = text
            node.cells = cells
        }
    }

    private func editCard(_ id: String, _ update: (inout EditorCanvasDocument.Node) -> Void) {
        edit { content in
            guard let index = content.nodes.firstIndex(where: { $0.id == id }) else {
                return
            }
            let original = content.nodes[index]
            update(&content.nodes[index])
            let node = content.nodes[index]
            let hasNewOptions = node.textSize != nil || node.tint != nil || node.modelID != nil || node.imageSize != nil || node.imageQuality != nil
            let hasNewMediaInputs = node.type != .model && node.type != .scene && !(node.inputs ?? []).isEmpty
            if original != node && (hasNewOptions || hasNewMediaInputs) {
                content.version = EditorCanvasDocument.currentVersion
            }
        }
    }

    private func moveCards(_ positions: [String: Vector2]) {
        edit { content in
            for index in content.nodes.indices {
                guard let point = positions[content.nodes[index].id], point.x.isFinite, point.y.isFinite else { continue }
                content.nodes[index].x = point.x
                content.nodes[index].y = point.y
            }
        }
    }

    private func edit(_ update: (inout EditorCanvasDocument) -> Void) {
        guard !isReadOnly, var content = document else {
            return
        }
        update(&content)
        guard content != document else {
            return
        }
        document = content
        onChange?()
    }

    func reloadFromDisk(discardChanges: Bool = false) {
        guard !isDirty || discardChanges else {
            return
        }
        interaction.abort()
        cancelGenerations()
        generationIssues = [:]
        document = nil
        savedDocument = nil
        savedBytes = nil
        selection = []
        isReadOnly = true
        issue = nil
        load()
        onChange?()
    }

    private func load() {
        guard let url else {
            issue = "Unable to open the Canvas file."
            return
        }
        do {
            let bytes = try Data(contentsOf: url)
            let content = try JSONDecoder().decode(EditorCanvasDocument.self, from: bytes)
            guard (1...EditorCanvasDocument.currentVersion).contains(content.version) else {
                issue = "This Canvas file uses an unsupported version."
                return
            }
            guard Set(content.nodes.map(\.id)).count == content.nodes.count,
                  content.nodes.allSatisfy({ !$0.id.isEmpty && $0.x.isFinite && $0.y.isFinite }) else {
                issue = "Unable to open the Canvas file."
                return
            }
            isReadOnly = try url.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink == true
                || !FileManager.default.isWritableFile(atPath: url.path)
            savedBytes = bytes
            savedDocument = content
            document = content
            if isReadOnly { issue = "This Canvas file is read-only." }
        } catch {
            issue = "Unable to open the Canvas file."
        }
    }

    @discardableResult
    func save() -> Bool {
        defer { onChange?() }
        guard !isReadOnly, let url, let document, let savedBytes else {
            return false
        }
        do {
            guard try url.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink != true else {
                issue = "This Canvas file is read-only."
                return false
            }
            guard try Data(contentsOf: url) == savedBytes else {
                issue = "The Canvas file changed on disk."
                return false
            }
            if isDirty {
                let encoder = JSONEncoder()
                encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
                var bytes = try encoder.encode(document)
                bytes.append(0x0A)
                try bytes.write(to: url, options: .atomic)
                self.savedBytes = bytes
                savedDocument = document
            }
            issue = nil
            return true
        } catch {
            issue = "Unable to save the Canvas file."
            return false
        }
    }
}
