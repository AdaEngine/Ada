@_spi(AdaEngine) import AdaEngine
import Foundation

struct EditorStudioPluginWorkbench: View {
    let host: EditorStudioToolHost
    let library: EditorStudioPluginLibrary
    @State private var session: EditorStudioCollectionSession?
    @State private var error: String?
    @Environment(\.theme) private var theme

    var body: some View {
        GeometryReader { geometry in
            VStack(alignment: .leading, spacing: 0) {
                if let session, let scene = session.scene {
                    scene.render()
                        .frame(width: geometry.size.width, height: geometry.size.height, alignment: .topLeading)
                } else if let error {
                    Text(L10n.tr(error)).padding(14)
                }
            }
            .frame(width: geometry.size.width, height: geometry.size.height, alignment: .topLeading)
            .background(theme.editorColors.background)
            .onAppear { open(width: geometry.size.width) }
            .onChange(of: geometry.size.width) { _, width in session?.resize(width) }
            .onChange(of: EditorLocalization.shared.language) { _, _ in session?.localize() }
            .onDisappear {
                session?.close()
                session = nil
            }
        }
    }

    private func open(width: Float) {
        guard session == nil else {
            return
        }
        do {
            let view = try EditorStudioCollectionSession(host: host, library: library)
            session = view
            view.resize(width)
            view.refresh(recover: true)
        } catch {
            self.error = error.localizedDescription
        }
    }
}

@MainActor
final class EditorStudioCollectionSession {
    enum Command: String, CaseIterable {
        case search, clearSearch, showForm, hideForm, addRecord, select, back, previousPage, nextPage
        case openURL, toggleFiles, chooseModel, chooseCover, chooseFolder, importModel, askRemove, cancelRemove, removeModel
    }

    private let host: EditorStudioToolHost?
    private let library: EditorStudioPluginLibrary
    private let layout: EditorStudioPluginWorkbenchController.Layout
    private let context = UIBindingContext()
    private let pageSize = 24
    private var records: [EditorStudioPluginLibrary.Listing] = []
    private var images: [UUID: Image] = [:]
    private var models: [UUID: URL] = [:]
    private var queue: [UUID] = []
    private var selected: UUID?
    private var start = 0
    private var width: Float = 0
    private var form = false
    private var details = false
    private var files = false
    private var removing = false
    private var focus: UUID?
    private var load: Task<Void, Never>?
    private var operation: Task<Void, Never>?
    private var cache: Task<Void, Never>?
    private(set) var scene: UISceneInstance?

    init(host: EditorStudioToolHost?, library: EditorStudioPluginLibrary) throws {
        self.host = host
        self.library = library
        layout = library.controller.layout
        context.set("query", to: .string(""))
        context.set("source", to: .string(""))
        context.set("title", to: .string(""))
        context.set("link", to: .string(""))
        context.set("status", to: .string(""))
        context.set("statusVisible", to: .bool(false))
        localize()
        update()
        for action in layout.scene.actions {
            guard let command = Command(rawValue: action.name) else { throw EditorStudioPluginManifest.Failure.manifest }
            context.on(action.name) { [weak self] in self?.dispatch(command, value: $0["value"]?.string ?? "") }
        }
        let catalog = try EditorStudioPluginCatalog.make(session: self)
        let actions = Set(layout.scene.actions.map(\.name))
        try layout.scene.root.visit { node in
            guard let descriptor = catalog.views[node.type], descriptor.signature.version == node.version, node.modifiers.isEmpty,
                  node.actions.values.allSatisfy(actions.contains) else { throw EditorStudioPluginManifest.Failure.manifest }
            let signature = descriptor.signature
            let parameters = Dictionary(uniqueKeysWithValues: signature.parameters.map { ($0.name, $0) })
            let events = Set(signature.actions.map(\.name))
            guard node.actions.keys.allSatisfy(events.contains),
                  node.arguments.allSatisfy({ name, argument in
                      guard let parameter = parameters[name] else {
                          return false
                      }
                      return argument.value.map(parameter.type.accepts) ?? true
                  }),
                  signature.content != .none || node.children.isEmpty,
                  signature.content != .single || node.children.count <= 1,
                  node.type != "If" || node.children.count <= 2,
                  node.type != "ForEach" || node.children.count == 1 else { throw EditorStudioPluginManifest.Failure.manifest }
        }
        scene = try UISceneInstance(document: layout.scene, context: context, catalog: catalog)
    }

    func close() {
        load?.cancel()
        operation?.cancel()
        cache?.cancel()
    }

    func resize(_ width: Float) {
        self.width = width
        update()
    }

    func localize() {
        let russian = EditorLocalization.shared.language == .russian
        context.set("strings", to: .object(layout.strings.mapValues { .string(russian ? $0.ru : $0.en) }))
        let options: [UIValue] = [.object(["label": .string(label("all")), "value": .string("")])] + layout.stores.map {
            .object(["label": .string($0.title), "value": .string($0.id)])
        }
        context.set("options", to: .array(options))
        context.set("sources", to: .array(layout.stores.map {
            .object(["id": .string($0.id), "title": .string($0.title)])
        }))
        update()
    }

    private func label(_ id: String) -> String { context.value("strings." + id)?.string ?? "" }
    private var active: EditorStudioPluginLibrary.Listing? { records.first { $0.id == selected } }

    private func row(_ record: EditorStudioPluginLibrary.Listing) -> UIValue {
        .object([
            "id": .string(record.id.uuidString), "name": .string(record.title),
            "source": .string(layout.stores.first { $0.id == record.store.rawValue }?.title ?? record.store.rawValue),
            "file": .string(models[record.id] == nil ? label("noFile") : "GLB"),
            "selected": .bool(record.id == selected), "focused": .bool(record.id == focus)
        ])
    }

    private func update() {
        let wide = width >= layout.wideAt
        let compact = !wide && details && active != nil
        let inspector = wide && active != nil
        let inner = max(1, width - 28)
        let grid = max(1, inner - (inspector ? layout.detailsWidth + 16 : 0))
        let selectedModel = selected.flatMap { models[$0] } != nil
        let state: [String: Bool] = [
            "wide": wide, "compactDetails": compact, "showGrid": !compact, "showDetails": compact || inspector,
            "toolbarVisible": !compact || !EditorStudioToolsPlatform.usesTouchLayout, "showForm": form,
            "empty": records.isEmpty, "canGoBack": start > 0, "canGoForward": start + pageSize < records.count,
            "isFiltering": !(context.value("query")?.string ?? "").isEmpty || !(context.value("source")?.string ?? "").isEmpty,
            "paging": start > 0 || start + pageSize < records.count, "filesVisible": files, "removing": removing,
            "hasModel": selectedModel, "hasCover": selected.flatMap { images[$0] } != nil, "touch": EditorStudioToolsPlatform.usesTouchLayout,
            "folderAvailable": layout.stores.first { $0.id == active?.store.rawValue }?.folderImport == true,
            "idle": operation == nil
        ]
        context.set("state", to: .object(state.mapValues(UIValue.bool)))
        context.set("gridWidth", to: .number(Double(grid)))
        context.set("columns", to: .number(Double(max(1, Int((grid + 8) / 154)))))
        context.set("detailsWidth", to: .number(Double(inspector ? layout.detailsWidth : inner)))
        context.set("previewHeight", to: .number(EditorStudioToolsPlatform.usesTouchLayout ? 340 : 246))
        context.set("rows", to: .array(records.dropFirst(start).prefix(pageSize).map(row)))
        context.set("active", to: active.map(row) ?? .object(["id": .string(""), "name": .string(""), "source": .string(""), "file": .string("")]))
    }

    func refresh(recover: Bool = false) {
        load?.cancel()
        let query = context.value("query")?.string ?? ""
        let filter = context.value("source")?.string.flatMap(EditorStudioPluginLibrary.Store.init(rawValue:))
        load = Task {
            do {
                if recover { try await library.reconcile() }
                let matches = try await library.search(query, store: filter)
                let index = selected.flatMap { id in matches.firstIndex { $0.id == id } }
                let first = index.map { $0 / pageSize * pageSize } ?? min(start, max(0, matches.count - 1) / pageSize * pageSize)
                var previews: [UUID: Image] = [:]
                var files: [UUID: URL] = [:]
                var waiting: [UUID] = []
                for record in matches.dropFirst(first).prefix(pageSize) {
                    try Task.checkCancellation()
                    files[record.id] = await library.modelURL(for: record)
                    if let thumbnail = await library.thumbnailURL(for: record), let image = await library.image(at: thumbnail) {
                        previews[record.id] = image
                    } else if let cover = await library.coverURL(for: record), let image = await library.image(at: cover) {
                        previews[record.id] = image
                    } else if files[record.id] != nil {
                        waiting.append(record.id)
                    }
                }
                try Task.checkCancellation()
                if index == nil { selected = nil }
                records = matches
                images = previews
                models = files
                queue = waiting
                start = first
                update()
            } catch is CancellationError {
                return
            } catch {
                setStatus(error.localizedDescription)
            }
        }
    }

    func model(_ id: String) -> URL? { UUID(uuidString: id).flatMap { models[$0] } }

    func thumbnail(_ reference: String) -> AnyView {
        if let id = UUID(uuidString: reference) {
            if let image = images[id] {
                return AnyView(image.resizable().scaledToFit())
            }
            if queue.first == id, let model = models[id], let revision = records.first(where: { $0.id == id })?.model {
                return AnyView(EditorStudioModelPreview(
                    file: model,
                    interactive: false,
                    capture: { [weak self] in self?.save($0, id: id, revision: revision) },
                    onFailure: { [weak self] in self?.advance(id) }
                ).id(revision).allowsHitTesting(false))
            }
        }
        return AnyView(Text("\u{E3F4}").font(AdaEditorMaterialSymbolFont.font(size: 24)))
    }

    private func save(_ image: Image, id: UUID, revision: UUID) {
        guard queue.first == id else {
            return
        }
        images[id] = image
        cache?.cancel()
        cache = Task {
            try? await library.cacheThumbnail(image, listing: id, revision: revision)
            if !Task.isCancelled { advance(id) }
        }
        context.invalidate()
    }

    private func advance(_ id: UUID) {
        if queue.first == id {
            queue.removeFirst()
            context.invalidate()
        }
    }

    private func dispatch(_ command: Command, value: String) {
        guard host?.activePluginLibrary === library, (try? library.access.require()) != nil else {
            return
        }
        switch command {
        case .search, .clearSearch:
            if command == .clearSearch {
                context.set("query", to: .string(""))
                context.set("source", to: .string(""))
            }
            start = 0
            refresh()
        case .showForm: form.toggle()
        case .hideForm: form = false
        case .addRecord:
            perform {
                let record = try await self.library.add(title: self.context.value("title")?.string ?? "", link: self.context.value("link")?.string ?? "")
                self.context.set("title", to: .string(""))
                self.context.set("link", to: .string(""))
                self.form = false
                self.selected = record.id
                self.details = true
            }
        case .select:
            selected = UUID(uuidString: value)
            focus = nil
            details = true
            files = false
            removing = false
        case .back:
            focus = selected
            details = false
            files = false
            removing = false
        case .previousPage, .nextPage:
            start = max(0, start + (command == .previousPage ? -pageSize : pageSize))
            selected = nil
            details = false
            refresh()
        case .openURL:
            let url = value.isEmpty ? active?.url : layout.stores.first(where: { $0.id == value })?.homepage
            if let url {
                if Application.shared?.openURL(url) != true { setStatus(label("openError")) }
            }
        case .toggleFiles:
            files.toggle()
            removing = false
        case .chooseModel, .chooseCover, .chooseFolder: choose(command)
        case .importModel:
            guard let selected, let host, let destination = host.pluginAssetDestination else {
                return
            }
            perform {
                _ = try await self.library.modelImport(listing: selected, assets: destination)
                try Task.checkCancellation()
                guard host.activePluginLibrary === self.library else { throw CancellationError() }
                try host.finishPluginAssetImport()
                self.setStatus(self.label("imported"))
            }
        case .askRemove: removing = true
        case .cancelRemove: removing = false
        case .removeModel:
            guard removing, let selected else {
                return
            }
            perform {
                try await self.library.removeModel(listing: selected)
                self.removing = false
            }
        }
        update()
    }

    private func choose(_ command: Command) {
        guard let selected else {
            return
        }
        let cover = command == .chooseCover
        perform {
            var folder: URL?
            if command == .chooseFolder {
                guard let selectedFolder = await EditorStudioPluginPicker.pickFolder(title: self.label("folder")) else {
                    return
                }
                folder = selectedFolder
            }
            let finish = folder.map(EditorStudioPluginPicker.openAccess)
            defer { finish?() }
            guard let file = await EditorStudioPluginPicker.pick(
                title: self.label(cover ? "cover" : "chooseModel"), extensions: cover ? ["png", "jpg", "jpeg"] : ["glb"], directory: folder
            ) else {
                return
            }
            try await EditorStudioPluginPicker.withReadableFile(file, limit: EditorStudioPluginLibrary.attachmentLimit(cover: cover)) { staged in
                try await self.library.attach(staged, listing: selected, cover: cover)
            }
        }
    }

    private func perform(_ action: @escaping @MainActor () async throws -> Void) {
        guard operation == nil else {
            return
        }
        operation = Task {
            defer {
                if !Task.isCancelled {
                    operation = nil
                    update()
                }
            }
            setStatus("")
            do {
                try await action()
                try Task.checkCancellation()
                refresh()
            } catch is CancellationError {
                return
            } catch EditorStudioPluginLibrary.Failure.listing {
                setStatus(label("invalidLink"))
            } catch {
                setStatus(error.localizedDescription)
            }
        }
    }

    private func setStatus(_ value: String) {
        context.set("status", to: .string(L10n.tr(value)))
        context.set("statusVisible", to: .bool(!value.isEmpty))
    }
}
