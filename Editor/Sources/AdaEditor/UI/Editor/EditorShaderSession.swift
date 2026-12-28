#if os(macOS) || os(Windows) || os(Linux)
@_spi(AdaEngine) import AdaEngine
import Foundation
import Observation

@MainActor
@Observable
final class EditorShaderSession {
    private struct Program: Decodable {
        let program: CanvasProgram
    }

    private struct Request: Sendable {
        let id: UUID
        let source: URL
        let root: URL
        let reference: String
        let text: String
        let camera: Bool
        let publish: Bool
        var previousReference: String {
            String(reference.dropLast(camera ? ".cameraeffect".count : ".canvasmaterial".count)) + (camera ? ".canvasmaterial" : ".cameraeffect")
        }
    }

    var document: EditorTextDocument?
    var live = true
    var camera = false
    var status = ""
    var failed = false
    var busy = false
    private(set) var publishing = false
    private var closeAfterSave = false
    var needsDecision = false
    var invalidFields: [String] = []
    var editing = false
    var newName = "Effect"
    var newLanguage = "WESL"
    var newCamera = false
    var dirty: Bool { document?.isDirty == true }
    var imported: Bool { source.map { FileManager.default.fileExists(atPath: artifact($0, camera).path) } ?? false }
    var targetLocked: Bool { busy || pendingReset != nil }
    @ObservationIgnored weak var editor: EditorViewModel?
    private var source: URL?
    private var root: URL?
    private var saved = Data()
    private var pendingOpen: (URL, URL)?
    private var pendingReset: (Request, Data, [EditorSceneDocument])?
    private var revision = UUID()
    private(set) var preview: [URL: Data] = [:]
    @ObservationIgnored private var worker: Task<Void, Never>?
    @ObservationIgnored private var agentUndo: [AgentEdit] = []
    @ObservationIgnored private var agentRedo: [AgentEdit] = []

    private struct AgentEdit {
        let source: URL
        let root: URL
        let files: [AgentFileChange]
    }

    private struct AgentFileChange {
        let url: URL
        let before: Data?
        let after: Data?
    }

    static func accepts(_ name: String) -> Bool {
        ["gdshader", "wesl"].contains(URL(fileURLWithPath: name).pathExtension.lowercased())
    }

    static func isCamera(_ text: String, file: String) -> Bool {
        let code = text.replacingOccurrences(of: #"(?s)/\*.*?\*/|//[^\n]*"#, with: "", options: .regularExpression)
        let pattern = file.lowercased().hasSuffix(".wesl") ? #"\bfn\s+effect\s*\("# : #"\bhint_screen_texture\b"#
        return code.range(of: pattern, options: .regularExpression) != nil
    }

    static func template(file: String, camera: Bool) -> String {
        if file.lowercased().hasSuffix(".wesl") {
            return camera ? """
            // @param amount float 1
            fn effect(uv: vec2f) -> vec4f {
                let c = scene(uv);
                let gray = dot(c.rgb, vec3f(0.299, 0.587, 0.114));
                return vec4f(mix(c.rgb, vec3f(gray), clamp(amount(), 0.0, 1.0)), c.a);
            }
            """ : """
            // @param amount float 1
            fn sprite(uv: vec2f, tint: vec4f) -> vec4f {
                let c = sample_sprite(uv) * tint;
                let ice = vec3f(0.20, 0.85, 1.0);
                return vec4f(mix(c.rgb, ice, 0.65 * amount()), c.a);
            }
            """
        }
        return camera ? """
        shader_type canvas_item;
        uniform sampler2D screen : hint_screen_texture, filter_nearest, repeat_disable;
        void fragment() {
            COLOR = textureLod(screen, SCREEN_UV, 0.0);
        }
        """ : """
        shader_type canvas_item;
        uniform vec4 glow : source_color = vec4(1.0, 0.6, 0.2, 1.0);
        void fragment() {
            COLOR.rgb = mix(COLOR.rgb, glow.rgb, 0.65 * glow.a);
        }
        """
    }

    func create(in root: URL) {
        let name = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, name.count <= 80, name.allSatisfy({ $0.isLetter || $0.isNumber || "_- ".contains($0) }) else {
            return report("Choose a simple shader name without a path.")
        }
        let url = root.appendingPathComponent(name).appendingPathExtension(newLanguage == "WESL" ? "wesl" : "gdshader")
        do {
            try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
            try Data(Self.template(file: url.lastPathComponent, camera: newCamera).utf8).write(to: url, options: .withoutOverwriting)
            editor?.refreshProjectFiles(logsRefresh: false)
            open(url, root: root)
        } catch { report(error.localizedDescription) }
    }

    private func artifact(_ url: URL, _ camera: Bool) -> URL {
        url.appendingPathExtension(camera ? "cameraeffect" : "canvasmaterial")
    }

    private func relative(_ url: URL, root: URL) throws -> String {
        let folder = root.resolvingSymlinksInPath().standardizedFileURL.pathComponents
        let parts = url.resolvingSymlinksInPath().standardizedFileURL.pathComponents
        guard parts.starts(with: folder), parts.count > folder.count, Self.accepts(url.lastPathComponent) else {
            throw EditorShaderImporter.Failure.invalidSource
        }
        return parts.dropFirst(folder.count).joined(separator: "/")
    }

    func open(_ url: URL, root: URL) {
        if source == url {
            return
        }
        if publishing {
            pendingOpen = (url, root)
            closeAfterSave = true
            return
        }
        if dirty {
            pendingOpen = (url, root)
            needsDecision = true
            return
        }
        do {
            let path = try relative(url, root: root)
            let bytes = try EditorShaderImporter.boundedRead(url, limit: 65536)
            guard bytes.count <= 65536, let text = String(data: bytes, encoding: .utf8) else {
                throw EditorShaderImporter.Failure.invalidSource
            }
            reset()
            source = url
            self.root = root
            saved = bytes
            let name = url.lastPathComponent
            camera = FileManager.default.fileExists(atPath: artifact(url, true).path)
                || (!FileManager.default.fileExists(atPath: artifact(url, false).path) && Self.isCamera(text, file: name))
            document = EditorTextDocument(
                id: url.path,
                title: name,
                relativePath: path,
                absolutePath: url.path,
                language: .detect(fileName: name),
                content: text,
                lastSavedContent: text
            )
            switch EditorShaderImporter.status(source: url, root: root, camera: camera) {
            case .unimported: status = L10n.tr("Confirm the target and import.")
            case .ready: status = L10n.tr("Ready")
            case .stale: status = L10n.tr("Source changed. Reimport to update.")
            case .failed: report("Invalid shader import. Reimport to repair.")
            }
        } catch { report(error.localizedDescription) }
    }

    func close() {
        pendingOpen = nil
        if publishing {
            closeAfterSave = true
            return
        }
        if dirty { needsDecision = true } else { reset() }
    }

    func discard() {
        guard !publishing else {
            return
        }
        let next = pendingOpen
        reset()
        if let next { open(next.0, root: next.1) }
    }

    func cancelDecision() {
        closeAfterSave = false
        if pendingReset != nil {
            editor?.projectSidebar.importingShader = nil
            status = L10n.tr("Source changed. Reimport to update.")
            editor?.refreshProjectFiles(logsRefresh: false)
        }
        pendingOpen = nil
        needsDecision = false
        invalidFields = []
        pendingReset = nil
    }

    private func reset() {
        invalidate()
        cancelDecision()
        clearPreview()
        document = nil
        source = nil
        root = nil
        editing = false
        failed = false
        status = ""
    }

    private func clearPreview() {
        if !preview.isEmpty {
            preview = [:]
            editor?.inspectorSidebar.shaderPreview = [:]
            editor?.inspectorSidebar.shaderPreviewRevision &+= 1
        }
    }

    private func invalidate() {
        editor?.projectSidebar.importingShader = nil
        worker?.cancel()
        revision = UUID()
        busy = false
        failed = false
        pendingReset = nil
        invalidFields = []
    }

    func edit(_ text: String) {
        guard !publishing, text != document?.content else {
            return
        }
        invalidate()
        editing = true
        document?.content = text
        let changed = document?.lastSavedContent != text
        document?.isDirty = changed
        status = L10n.tr("Changes pending")
        if live { compile(delay: true) }
    }

    func setLive(_ value: Bool) {
        live = value
        guard !publishing else {
            return
        }
        if value { compile() } else if busy {
            invalidate()
            status = L10n.tr("Changes pending")
        }
    }

    func setTarget(_ value: Bool) {
        guard !targetLocked, camera != value else {
            return
        }
        if let document, !referringScenes("@res://" + document.relativePath + (camera ? ".cameraeffect" : ".canvasmaterial")).isEmpty {
            return report("Detach this shader from all scenes before changing its target.")
        }
        invalidate()
        clearPreview()
        camera = value
        status = L10n.tr("Confirm the target and import.")
    }

    func save() {
        guard !publishing, let source, let root, let document else {
            return
        }
        do {
            guard try relative(source, root: root) == document.relativePath,
                  let bytes = try? EditorShaderImporter.boundedRead(source, limit: 65536), bytes == saved else {
                return report("Source changed outside Studio. Reopen or copy your edits before saving.")
            }
            let now = Data(document.content.utf8)
            guard now.count <= 65536 else { throw EditorShaderImporter.Failure.invalidSource }
            if now != saved { try now.write(to: source, options: .atomic) }
            saved = now
            self.document?.lastSavedContent = document.content
            self.document?.isDirty = false
            compile(publish: true)
        } catch { report(error.localizedDescription) }
    }

    func prepareToLeaveProject() -> Bool {
        guard dirty || publishing || pendingReset != nil else {
            return true
        }
        editor?.showStudioTools(.shaderEditor)
        if dirty { close() }
        return false
    }

    func waitForCompilation() async {
        await worker?.value
    }

    func compile(publish: Bool = false, delay: Bool = false) {
        guard !publishing, let source, let root, let document else {
            return
        }
        let previous = worker
        invalidate()
        let suffix = camera ? ".cameraeffect" : ".canvasmaterial"
        let request = Request(
            id: revision,
            source: source,
            root: root,
            reference: "@res://" + document.relativePath + suffix,
            text: document.content,
            camera: camera,
            publish: publish
        )
        if publish {
            publishing = true
            self.document?.isReadOnly = true
            editor?.projectSidebar.importingShader = source.path
        }
        busy = true
        status = L10n.tr(delay ? "Changes pending" : "Compiling…")
        worker = Task { [weak self] in
            await previous?.value
            do {
                if delay { try await Task.sleep(for: .milliseconds(350)) }
                try Task.checkCancellation()
                self?.status = L10n.tr("Compiling…")
                let data = try await EditorShaderImporter.compile(source: source, root: root, text: request.text, camera: request.camera)
                try Task.checkCancellation()
                if publish, let self {
                    try await self.checkUsers(request, data: data)
                }
                self?.finish(request, data: data)
            } catch {
                guard self?.revision == request.id else {
                    return
                }
                self?.endCompilation()
                self?.closeAfterSave = false
                self?.report(error.localizedDescription)
            }
        }
    }

    private func endCompilation() {
        busy = false
        publishing = false
        document?.isReadOnly = false
    }

    func report(_ message: String) {
        closeAfterSave = false
        if let importing = editor?.projectSidebar.importingShader {
            editor?.refreshProjectFiles(logsRefresh: false)
            editor?.projectSidebar.failedShader = importing
            editor?.projectSidebar.importingShader = nil
        }
        status = L10n.tr(message)
        failed = true
    }

    func revealError() {
        let fields = status.split(separator: ":")
        guard let index = fields.indices.first(where: { Int(fields[$0]) != nil && $0 + 1 < fields.count && Int(fields[$0 + 1]) != nil }),
              let line = Int(fields[index]), let column = Int(fields[index + 1]) else {
                  return
              }
        let point = EditorSourceLocation(line: max(0, line - 1), character: max(0, column - 1))
        let range = EditorSourceRange(start: point, end: point)
        if let source, let root, index > 0 {
            let prefix = fields[..<index].joined(separator: ":").replacingOccurrences(of: "\\", with: "/")
            let base = source.deletingLastPathComponent().resolvingSymlinksInPath()
            let matches = editor?.projectSidebar.items.compactMap { item -> URL? in
                guard !item.isSymbolicLink, item.title.hasSuffix(".wesl"),
                      let path = EditorViewModel.absoluteFilePath(from: item.id) else { return nil }
                let candidate = URL(fileURLWithPath: path).resolvingSymlinksInPath()
                guard candidate.pathComponents.starts(with: base.pathComponents),
                      (try? relative(candidate, root: root)) != nil else { return nil }
                let name = candidate.pathComponents.dropFirst(base.pathComponents.count).joined(separator: "/")
                return prefix.hasSuffix(name) ? candidate : nil
            } ?? []
            if let file = matches.max(by: { $0.path.count < $1.path.count }), file.path != source.resolvingSymlinksInPath().path {
                editor?.openSourceTarget(EditorSourceSymbolTarget(uri: file.absoluteString, filePath: file.path, range: range, selectionRange: range))
                return
            }
        }
        document?.focusedRange = range
        document?.sourceFocusRevision &+= 1
    }
}

extension EditorShaderSession {
    func applyAgentSource(_ text: String, to url: URL, root: URL, previous: String?, camera: Bool) async throws {
        guard !dirty, !busy, pendingReset == nil else {
            throw EditorShaderImporter.Failure.compiler("Save the current shader draft before applying an agent edit.")
        }
        let baseline = revision
        let reference = "@res://" + (try relative(url, root: root)) + (camera ? ".cameraeffect" : ".canvasmaterial")
        let request = Request(id: baseline, source: url, root: root, reference: reference, text: text, camera: camera, publish: true)
        let data = try await EditorShaderImporter.compile(source: url, root: root, text: text, camera: camera)
        try await checkUsers(request, data: data)
        let program = try JSONDecoder().decode(Program.self, from: data).program
        guard !referringScenes(reference).contains(where: { scene in
            scene.sceneModel.map { !EditorShaderFields.incompatible(in: $0, reference: reference, program: program).isEmpty } ?? false
        }) else {
            throw EditorShaderImporter.Failure.compiler("Review incompatible shader parameters in the affected scenes before reimporting.")
        }
        let bytes = Data(text.utf8)
        let original = previous.map { Data($0.utf8) }
        guard revision == baseline, !dirty, !busy else { throw EditorShaderImporter.Failure.stale }
        let output = artifact(url, camera)
        let otherOutput = artifact(url, !camera)
        let previousOutput = try readHistoryFile(output)
        let previousOtherOutput = try readHistoryFile(otherOutput)
        if let original {
            guard try EditorShaderImporter.boundedRead(url, limit: 65_536) == original else { throw EditorShaderImporter.Failure.stale }
            try bytes.write(to: url, options: .atomic)
        } else {
            try bytes.write(to: url, options: .withoutOverwriting)
        }
        do {
            try EditorShaderImporter.publish(data: data, source: url, root: root, camera: camera)
        } catch {
            if (try? EditorShaderImporter.boundedRead(url, limit: 65_536)) == bytes {
                if let original { try original.write(to: url, options: .atomic) }
                else { try FileManager.default.removeItem(at: url) }
            }
            throw error
        }
        rememberAgentEdit(AgentEdit(source: url, root: root, files: [
            .init(url: url, before: original, after: bytes),
            .init(url: output, before: previousOutput, after: data),
            .init(url: otherOutput, before: previousOtherOutput, after: nil)
        ]))
        if source?.standardizedFileURL == url.standardizedFileURL { open(url, root: root) }
        editor?.refreshProjectFiles(logsRefresh: false)
        editor?.refreshPreviewForActiveDocument()
    }

    func rememberAgentGraph(_ url: URL, root: URL, before: Data?, after: Data) {
        rememberAgentEdit(AgentEdit(source: url, root: root, files: [.init(url: url, before: before, after: after)]))
    }

    private func rememberAgentEdit(_ edit: AgentEdit) {
        agentUndo.append(edit)
        if agentUndo.count > 16 { agentUndo.removeFirst() }
        agentRedo.removeAll()
    }

    func moveAgentHistory(redo: Bool) -> Bool {
        guard let edit = redo ? agentRedo.last : agentUndo.last else { return false }
        do {
            guard !dirty, !busy else { throw EditorShaderImporter.Failure.stale }
            _ = try relative(edit.source, root: edit.root)
            let graph = editor?.workbench.openDocuments.compactMap { document -> EditorShaderGraphModel? in
                guard case let .asset(asset) = document, asset.kind == .shaderGraph, let path = asset.absolutePath,
                      URL(fileURLWithPath: path).standardizedFileURL == edit.source else { return nil }
                return editor?.workbench.shaderGraphModel(for: asset)
            }.first
            guard graph?.isDirty != true else { throw EditorShaderImporter.Failure.stale }
            for file in edit.files {
                guard try readHistoryFile(file.url) == (redo ? file.before : file.after) else { throw EditorShaderImporter.Failure.stale }
            }
            var applied: [AgentFileChange] = []
            do {
                for file in edit.files {
                    try writeHistoryFile(redo ? file.after : file.before, at: file.url)
                    applied.append(file)
                }
            } catch {
                for file in applied.reversed() { try writeHistoryFile(redo ? file.before : file.after, at: file.url) }
                throw error
            }
            if redo { agentRedo.removeLast(); agentUndo.append(edit) }
            else { agentUndo.removeLast(); agentRedo.append(edit) }
            if source == edit.source {
                if FileManager.default.fileExists(atPath: edit.source.path) { open(edit.source, root: edit.root) }
                else { close() }
            }
            graph?.reload()
            editor?.refreshProjectFiles(logsRefresh: false)
            editor?.refreshPreviewForActiveDocument()
        } catch { report(error.localizedDescription) }
        return true
    }

    private func readHistoryFile(_ url: URL) throws -> Data? {
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        return try EditorShaderImporter.boundedRead(url, limit: 8 * 1_024 * 1_024)
    }

    private func writeHistoryFile(_ data: Data?, at url: URL) throws {
        if let data { try data.write(to: url, options: .atomic) }
        else if FileManager.default.fileExists(atPath: url.path) { try FileManager.default.removeItem(at: url) }
    }

    private struct Users: Sendable {
        var incompatible: [String: (String, EditorSceneModel)] = [:]
        var previousTarget: [String] = []
    }

    @concurrent
    private static func checkScenes(_ files: [String], request: Request, data: Data) async throws -> Users {
        let program = try JSONDecoder().decode(Program.self, from: data).program
        var result = Users()
        for path in files {
            try Task.checkCancellation()
            let file = URL(fileURLWithPath: path)
            let bytes = try EditorShaderImporter.boundedRead(file, limit: 128 * 1_024 * 1_024)
            guard bytes.range(of: Data("shader".utf8)) != nil else { continue }
            guard let text = String(data: bytes, encoding: .utf8) else {
                throw EditorShaderImporter.Failure.invalidSource
            }
            let model = try EditorSceneModel.decode(from: text)
            if !EditorShaderFields.incompatible(in: model, reference: request.reference, program: program).isEmpty {
                result.incompatible[file.standardizedFileURL.path] = (text, model)
            }
            if model.entities.contains(where: { entity in
                entity.components.values.contains { EditorShaderFields.reference($0) == request.previousReference }
            }) {
                result.previousTarget.append(path)
            }
        }
        return result
    }

    private func validateUsers(_ users: Users, request: Request) throws {
        if !users.previousTarget.isEmpty || !referringScenes(request.previousReference).isEmpty {
            throw EditorShaderImporter.Failure.compiler(L10n.tr("Detach this shader from all scenes before changing its target."))
        }
        let open = referringScenes(request.reference)
        var closed: [String] = []
        for (path, (text, model)) in users.incompatible {
            guard let scene = open.first(where: { scene in
                scene.absolutePath.map { URL(fileURLWithPath: $0).standardizedFileURL.path } == path
            }) else {
                closed.append(path)
                continue
            }
            guard !scene.isDirty, scene.lastSavedContent == text, scene.content == text,
                  scene.sceneModel == model else {
                throw EditorShaderImporter.Failure.compiler(L10n.tr("Scene changed. Reimport to review shader overrides.") + " · " + scene.title)
            }
        }
        if !closed.isEmpty {
            throw EditorShaderImporter.Failure.compiler(L10n.tr("Open these scenes to review shader overrides") + " · " + closed.joined(separator: ", "))
        }
    }

    private func referringScenes(_ path: String) -> [EditorSceneDocument] {
        editor?.workbench.openDocuments.compactMap { document in
            guard case let .scene(scene) = document, let model = scene.sceneModel,
                model.entities.contains(where: { entity in
                    entity.components.values.contains { EditorShaderFields.reference($0) == path }
                }) else {
                    return nil
                }
            return scene
        } ?? []
    }

    private func checkUsers(_ request: Request, data: Data) async throws {
        let files = editor?.projectSidebar.items.compactMap { item -> String? in
            guard item.kind == .scene, !item.isSymbolicLink else {
                return nil
            }
            return EditorViewModel.absoluteFilePath(from: item.id)
        } ?? []
        let open = referringScenes(request.reference).compactMap(\.absolutePath)
        let issues = try await Self.checkScenes(Array(Set(files + open)), request: request, data: data)
        try Task.checkCancellation()
        try validateUsers(issues, request: request)
    }

    func confirmReset() {
        guard !publishing, let (request, data, expected) = pendingReset else {
            return
        }
        pendingReset = nil
        invalidFields = []
        publishing = true
        busy = true
        document?.isReadOnly = true
        worker = Task { [weak self] in
            guard let self else {
                return
            }
            do {
                try await checkUsers(request, data: data)
                guard referringScenes(request.reference) == expected, !expected.contains(where: \.isReadOnly) else {
                    throw EditorShaderImporter.Failure.compiler(L10n.tr("Scene changed. Reimport to review shader overrides."))
                }
                finish(request, data: data, confirmed: true)
            } catch {
                endCompilation()
                report(error.localizedDescription)
            }
        }
    }

    private func finish(_ request: Request, data: Data, confirmed: Bool = false) {
        guard revision == request.id else {
            return
        }
        endCompilation()
        do {
            let program = try JSONDecoder().decode(Program.self, from: data).program
            let scenes = referringScenes(request.reference)
            let fields = scenes.compactMap(\.sceneModel).flatMap {
                EditorShaderFields.incompatible(in: $0, reference: request.reference, program: program)
            }
            if !fields.isEmpty && !confirmed {
                guard request.publish else {
                    return report("Incompatible overrides. Save to review affected fields.")
                }
                guard !scenes.contains(where: \.isReadOnly) else {
                    return report("Cannot reset fields in a read-only scene.")
                }
                guard !scenes.contains(where: { $0.isDirty || $0.isLoading || $0.absolutePath == nil }) else {
                    return report("Save affected scenes before reimporting this shader.")
                }
                invalidFields = fields
                pendingReset = (request, data, scenes)
                return
            }
            if request.publish {
                let changes = try EditorShaderSceneChange.prepare(confirmed ? scenes : [], reference: request.reference, program: program)
                try EditorShaderImporter.requireCurrent(data, source: request.source, camera: request.camera)
                try EditorShaderSceneChange.commit(changes) {
                    try EditorShaderImporter.publish(data: data, source: request.source, root: request.root, camera: request.camera)
                }
                for change in changes {
                    editor?.workbench.updateSceneDocument(id: change.updated.id) { $0 = change.updated }
                }
                editor?.projectSidebar.importingShader = nil
                if editor?.projectSidebar.failedShader == request.source.path { editor?.projectSidebar.failedShader = nil }
                clearPreview()
                editor?.refreshProjectFiles(logsRefresh: false)
                editor?.refreshSourceControl()
            } else {
                guard let url = EditorShaderPreview.url(request.reference, root: request.root) else {
                    throw EditorShaderImporter.Failure.invalidSource
                }
                preview = [url: data]
                editor?.inspectorSidebar.shaderPreview = preview
            }
            invalidFields = []
            pendingReset = nil
            editor?.inspectorSidebar.shaderPreviewRevision &+= 1
            status = L10n.tr(request.publish ? "Imported" : "Preview up to date")
            if scenes.isEmpty {
                status += " · " + L10n.tr(request.camera ? "Assign to a 2D camera" : "Assign to a sprite")
            }
            if (needsDecision || closeAfterSave) && request.publish { discard() }
        } catch { report(error.localizedDescription) }
    }
}

extension EditorViewModel {
    func warnAboutShaderPreview() {
        if shaderSession.dirty || shaderSession.failed || shaderSession.busy ||
            projectSidebar.items.contains(where: { $0.shaderStatus == "Stale" || $0.shaderStatus == "Failed" }) {
            appendOutput(L10n.tr("Play and export use the last saved shader import. Save and reimport to include changes."))
        }
    }

    func configureShaderEditor() {
        shaderSession.editor = self
        inspectorSidebar.openShaderSource = { [weak self] reference in
            guard let self, let root = self.projectAssetsURL,
                  let source = EditorShaderPreview.url(reference, root: root) else {
                      return
                  }
            self.showShader(source, root: root)
        }
    }

    func showShader(_ url: URL, root: URL) {
        showStudioTools(.shaderEditor)
        shaderSession.open(url, root: root)
    }
}
#endif
