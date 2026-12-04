@_spi(AdaEngine) import AdaEngine
@_spi(Internal) import AdaRender
import Foundation
import Observation

@MainActor
@Observable
final class EditorAssetStoreBrowseState {
    var category = ""
    var sort = "popular"
    var query = ""
    var items: [EditorAssetStoreClient.Asset] = []
    var total = 0
    var offset = 0
    var selected: UUID?
    var showDetails = false
    var artworkIndex = 0
    var needsRefresh = true
}

struct EditorAssetStoreGallery: View {
    typealias Asset = EditorAssetStoreClient.Asset
    let browseState: EditorAssetStoreBrowseState
    var toolsHost: EditorStudioToolHost?
    private let client = EditorAssetStoreClient()
    private let pageSize = 24
    @Environment(\.theme) private var theme
    @State private var restoreFocus: UUID?
    @State private var modelFile: URL?
    @State private var releasePreviewAccess: (() -> Void)?
    @State private var message: String?
    @State private var searchFailed = false
    @State private var searchTask: Task<Void, Never>?
    @State private var modelPickerTask: Task<Void, Never>?
    @State private var downloadTask: Task<Void, Never>?
    @State private var downloadAssetID: UUID?
    @State private var downloadProgress: Int?

    private var active: Asset? { browseState.items.first { $0.id == browseState.selected } }

    var body: some View {
        GeometryReader { geometry in
            let width = max(1, geometry.size.width - 28)
            let wide = width >= 680
            let compactDetails = !wide && browseState.showDetails && active != nil
            VStack(alignment: .leading, spacing: 12) {
                filters(width: width)
                if let message {
                    Text(L10n.tr(message)).font(.system(size: 12))
                }
                if downloadTask != nil {
                    HStack {
                        Text(L10n.text("Downloading ZIP…")).font(.system(size: 12))
                        if let downloadProgress { Text("\(downloadProgress)%").font(.system(size: 12)) }
                        Spacer()
                        action("Cancel") { downloadTask?.cancel() }
                    }
                }
                results(width: width, wide: wide, compactDetails: compactDetails)
            }
            .padding(14)
            .frame(width: geometry.size.width, height: geometry.size.height, alignment: .topLeading)
        }
        .background(theme.editorColors.background)
        .onAppear {
            if browseState.needsRefresh { refresh() }
        }
        .onDisappear {
            searchTask?.cancel()
            downloadTask?.cancel()
            modelPickerTask?.cancel()
            modelPickerTask = nil
            clearModel()
        }
        .accessibilityIdentifier("studio.asset-store.gallery")
    }

    private func results(width: Float, wide: Bool, compactDetails: Bool) -> some View {
        ScrollViewReader { scroll in
            ScrollView(.vertical, showsIndicators: true) {
                if compactDetails, let active {
                    VStack(alignment: .leading, spacing: 10) {
                        EditorAssetGalleryFocus(requested: true) {
                            action("Back to assets") {
                                restoreFocus = active.id
                                browseState.showDetails = false
                            }
                            .accessibilityIdentifier("studio.asset-store.back")
                        }
                        details(active, width: width)
                    }
                    .frame(width: width, alignment: .topLeading)
                } else {
                    HStack(alignment: .top, spacing: 16) {
                        let showsInspector = wide && active != nil
                        catalog(width: showsInspector ? width - 340 : width, showsInspector: showsInspector, scroll: scroll)
                        if wide, let active {
                            details(active, width: 324)
                        }
                    }
                }
            }
            .id(compactDetails)
        }
        .frame(maxHeight: .infinity)
    }

    private func filters(width: Float) -> some View {
        let categoryWidth: Float = 144
        let sortWidth: Float = 156
        return VStack(alignment: .leading, spacing: 9) {
            if width >= 500 {
                HStack(alignment: .bottom, spacing: 10) {
                    searchField.frame(width: width - categoryWidth - sortWidth - 20)
                    categoryFilter(width: categoryWidth)
                    sortFilter(width: sortWidth)
                }
            } else {
                searchField.frame(width: width)
                if width >= 310 {
                    HStack(alignment: .bottom, spacing: 10) {
                        categoryFilter(width: (width - 10) / 2)
                        sortFilter(width: (width - 10) / 2)
                    }
                } else {
                    categoryFilter(width: min(width, categoryWidth))
                    sortFilter(width: min(width, sortWidth))
                }
            }
        }
    }

    private var searchField: some View {
        VStack(alignment: .leading, spacing: 5) {
            caption("Asset name")
            TextField(L10n.tr("Search by name…"), text: filterBinding(\.query, debounce: true))
                .textFieldStyle(PlainTextFieldStyle())
                .font(.system(size: 12))
                .padding(.horizontal, 9)
                .frame(height: 32)
                .background(RoundedRectangleShape(cornerRadius: 4).fill(theme.editorColors.surfaceElevated))
                .overlay { border(radius: 4) }
                .accessibilityIdentifier("studio.asset-store.search")
        }
    }

    private func categoryFilter(width: Float) -> some View {
        let options = [ChoicePicker.Option(label: L10n.text("All categories"), value: "")] +
            EditorAssetStoreClient.categoryIDs.map { .init(label: categoryTitle($0), value: $0) }
        return filter("Category", identifier: "category", width: width, selection: filterBinding(\.category), options: options)
    }

    private func sortFilter(width: Float) -> some View {
        filter("Sort by", identifier: "sort", width: width, selection: filterBinding(\.sort), options: [
            .init(label: L10n.text("Most popular"), value: "popular"),
            .init(label: L10n.text("Top rated"), value: "rating"),
            .init(label: L10n.text("Newest"), value: "newest")
        ])
    }

    private func filter(_ key: String, identifier: String, width: Float, selection: Binding<String>, options: [ChoicePicker.Option]) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            caption(key)
            DropDown(selection: selection, options: options, identifier: "studio.asset-store." + identifier) {
                HStack(spacing: 5) {
                    Text(options.first { $0.value == selection.wrappedValue }?.label ?? "").font(.system(size: 12)).lineLimit(1)
                    Spacer(minLength: 0)
                    Text("\u{E5CF}").font(AdaEditorMaterialSymbolFont.font(size: 15))
                }
                .frame(width: max(1, width - 16))
            }
            .buttonStyle(EditorStudioPluginButtonStyle(theme: theme, primary: false))
        }
    }

    private func catalog(width: Float, showsInspector: Bool, scroll: ScrollViewProxy) -> some View {
        let gap: Float = 10
        let minimumCardWidth: Float = showsInspector ? 205 : 155
        let columns = max(1, Int((width + gap) / (minimumCardWidth + gap)))
        let cardWidth = (width - Float(columns - 1) * gap) / Float(columns)
        return VStack(alignment: .leading, spacing: 10) {
            if searchTask != nil && browseState.items.isEmpty {
                caption("Loading assets…")
            } else if searchFailed {
                action("Retry") { refresh() }
            } else if browseState.items.isEmpty {
                caption("No matching assets")
            } else {
                Grid(columns: columns, horizontalSpacing: gap, verticalSpacing: gap) {
                    ForEach(browseState.items) { item in
                        EditorAssetGalleryFocus(requested: restoreFocus == item.id, beforeFocus: {
                            scroll.scrollTo(item.id, anchor: .center)
                            restoreFocus = nil
                        }) {
                            card(item, height: min(184, max(105, cardWidth * 0.65)))
                        }
                        .id(item.id)
                    }
                }
            }
            if browseState.offset > 0 || browseState.total > browseState.offset + pageSize {
                HStack {
                    action("Previous page") { changePage(-pageSize) }.disabled(browseState.offset == 0 || searchTask != nil)
                    action("Next page") { changePage(pageSize) }.disabled(browseState.offset + pageSize >= browseState.total || searchTask != nil)
                }
            }
        }
        .frame(width: width, alignment: .topLeading)
    }

    private func card(_ item: Asset, height: Float) -> some View {
        Button {
            if browseState.selected != item.id {
                browseState.artworkIndex = 0
                clearModel()
            }
            browseState.selected = item.id
            restoreFocus = nil
            browseState.showDetails = true
        } label: {
            VStack(alignment: .leading, spacing: 5) {
                EditorAssetStoreArtwork(id: item.cover, height: height).id(item.cover)
                Text(item.title).font(.system(size: 13, weight: .semibold)).lineLimit(2)
                HStack(spacing: 4) {
                    Text(item.authorName).lineLimit(1)
                    Spacer(minLength: 0)
                    Text(item.license).lineLimit(1)
                }
                .font(.system(size: 10))
                .foregroundColor(theme.editorColors.muted)
            }
            .padding(6)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .buttonStyle(EditorStudioCollectionCardStyle(theme: theme, selected: browseState.selected == item.id))
        .accessibilityIdentifier("studio.asset-store.item." + item.id.uuidString)
    }

    private func details(_ item: Asset, width: Float) -> some View {
        let imagery = item.artwork
        let height = min(300, max(190, (width - 24) * 0.76))
        let artworkID = imagery.indices.contains(browseState.artworkIndex) ? imagery[browseState.artworkIndex] : item.cover
        return VStack(alignment: .leading, spacing: 10) {
            Text(item.title).font(.system(size: 16, weight: .semibold))
            Text(item.authorName).font(.system(size: 11)).foregroundColor(theme.editorColors.muted)
            if let modelFile {
                EditorStudioModelPreview(file: modelFile, interactive: true).frame(height: height).id(modelFile)
                action("Show cover") { clearModel() }
            } else {
                EditorAssetStoreArtwork(id: artworkID, height: height).id(artworkID)
                if imagery.count > 1 {
                    HStack {
                        action("Previous image") { browseState.artworkIndex -= 1 }.disabled(browseState.artworkIndex == 0)
                        action("Next image") { browseState.artworkIndex += 1 }.disabled(browseState.artworkIndex + 1 >= imagery.count)
                    }
                }
            }
            HStack {
                Text(categoryTitle(item.category))
                Spacer()
                Text(item.license)
            }
            .font(.system(size: 11))
            .foregroundColor(theme.editorColors.muted)
            action("Download ZIP", primary: true, fullWidth: true) { download(item) }
                .disabled(downloadTask != nil)
                .accessibilityIdentifier("studio.asset-store.download")
            action("Open in store", fullWidth: true) { open(item) }
            action("Preview local GLB", fullWidth: true) { pickModel(for: item.id) }
                .disabled(modelPickerTask != nil)
                .accessibilityIdentifier("studio.asset-store.preview-file")
            if item.category == "tools", let toolsHost {
                action("Install local plugin ZIP", fullWidth: true) {
                    let generation = toolsHost.projectGeneration
                    Task {
                        guard let url = await EditorStudioPluginPicker.pick(title: "Install Plugin ZIP", extensions: ["zip"]) else {
                            return
                        }
                        let release = EditorStudioPluginPicker.openAccess(url)
                        defer { release() }
                        toolsHost.installPlugin(url, generation: generation)
                    }
                }
            }
        }
        .padding(12)
        .frame(width: width, alignment: .topLeading)
        .background(RoundedRectangleShape(cornerRadius: 6).fill(theme.editorColors.surfaceElevated))
        .overlay { border(radius: 6) }
    }

    private func action(_ key: String, primary: Bool = false, fullWidth: Bool = false, perform: @escaping () -> Void) -> some View {
        Button(action: perform) {
            Text(L10n.tr(key)).font(.system(size: 12, weight: .semibold)).lineLimit(1)
                .frame(maxWidth: fullWidth ? .infinity : nil)
        }
        .buttonStyle(EditorStudioPluginButtonStyle(theme: theme, primary: primary))
    }

    private func caption(_ key: String) -> some View {
        Text(L10n.tr(key)).font(.system(size: 11, weight: .semibold)).foregroundColor(theme.editorColors.muted)
    }

    private func border(radius: Float) -> some View {
        RoundedRectangleShape(cornerRadius: radius).stroke(theme.editorColors.border, lineWidth: 1).allowsHitTesting(false)
    }

    private func categoryTitle(_ key: String) -> String {
        switch key {
        case "2d", "3d": key.uppercased()
        case "textures": L10n.tr("Textures")
        case "materials": L10n.tr("Materials")
        case "audio": L10n.tr("Audio")
        case "animations": L10n.tr("Animations")
        case "scripts": L10n.tr("Scripts")
        case "templates": L10n.tr("Templates")
        case "ui": "UI"
        case "tools": L10n.tr("Tools")
        default: key
        }
    }

    private func changePage(_ delta: Int) {
        browseState.offset += delta
        refresh()
    }

    private func filterBinding(_ keyPath: ReferenceWritableKeyPath<EditorAssetStoreBrowseState, String>, debounce: Bool = false) -> Binding<String> {
        Binding(get: { browseState[keyPath: keyPath] }, set: { value in
            guard browseState[keyPath: keyPath] != value else {
                return
            }
            browseState[keyPath: keyPath] = value
            browseState.offset = 0
            refresh(debounce: debounce)
        })
    }

    private func refresh(debounce: Bool = false) {
        searchTask?.cancel()
        browseState.needsRefresh = true
        message = nil
        searchFailed = false
        let search = browseState.query.trimmingCharacters(in: .whitespacesAndNewlines)
        let group = browseState.category.isEmpty ? nil : browseState.category
        let kind = browseState.sort
        let start = browseState.offset
        searchTask = Task {
            defer { if !Task.isCancelled { searchTask = nil } }
            do {
                if debounce { try await Task.sleep(for: .milliseconds(250)) }
                let page = try await client.page(query: search, category: group, sort: kind, limit: pageSize, offset: start)
                try Task.checkCancellation()
                browseState.items = page.items
                browseState.total = page.total
                browseState.needsRefresh = false
                if active == nil {
                    browseState.selected = nil
                    restoreFocus = nil
                    browseState.showDetails = false
                    clearModel()
                }
            } catch is CancellationError {
                return
            } catch {
                guard !Task.isCancelled else {
                    return
                }
                searchFailed = true
                message = "Could not load Ada Store assets."
            }
        }
    }

    private func open(_ item: Asset) {
        let url = client.listingURL(item.id)
        if let url, Application.shared?.openURL(url) == true {
            return
        }
        message = "Could not open the store."
    }

    private func pickModel(for id: UUID) {
        guard modelPickerTask == nil else {
            return
        }
        modelPickerTask = Task {
            defer { if !Task.isCancelled { modelPickerTask = nil } }
            if let selectedURL = await EditorStudioPluginPicker.pick(title: "Preview local GLB", extensions: ["glb"]),
               !Task.isCancelled, browseState.selected == id {
                clearModel()
                releasePreviewAccess = EditorStudioPluginPicker.openAccess(selectedURL)
                modelFile = selectedURL
            }
        }
    }

    private func clearModel() {
        modelFile = nil
        releasePreviewAccess?()
        releasePreviewAccess = nil
    }

    private func download(_ item: Asset) {
        guard downloadTask == nil else {
            return
        }
        let id = item.id
        downloadAssetID = id
        downloadProgress = nil
        message = nil
        downloadTask = Task {
            defer {
                downloadTask = nil
                downloadAssetID = nil
                downloadProgress = nil
            }
            guard let folder = await EditorStudioPluginPicker.pickFolder(title: "Choose ZIP destination") else {
                return
            }
            let release = EditorStudioPluginPicker.openAccess(folder)
            defer { release() }
            let name = id.uuidString.lowercased()
            let destination = folder.appendingPathComponent("ada-asset-" + name + ".zip")
            do {
                let update: @MainActor @Sendable (Int) -> Void = { percent in
                    if downloadAssetID == id, percent > (downloadProgress ?? -1) { downloadProgress = percent }
                }
                try await client.download(id: name, to: destination) { received, expected in
                    guard let expected, expected > 0 else {
                        return
                    }
                    let percent = min(100, Int(received * 100 / expected))
                    Task { await update(percent) }
                }
                message = "Ada Store ZIP saved."
            } catch is CancellationError {
                return
            } catch {
                message = "Could not save the Ada Store ZIP."
            }
        }
    }
}

struct EditorAssetGalleryFocus<Content: View>: View {
    @Environment(\.viewProxy) private var proxy
    let requested: Bool
    let beforeFocus: (() -> Void)?
    let content: Content

    init(requested: Bool, beforeFocus: (() -> Void)? = nil, @ViewBuilder content: () -> Content) {
        self.requested = requested
        self.beforeFocus = beforeFocus
        self.content = content()
    }

    var body: some View {
        content.task { @MainActor in
            guard requested else {
                return
            }
            await Task.yield()
            guard !Task.isCancelled else {
                return
            }
            beforeFocus?()
            proxy.focusFirstControl()
        }
    }
}

private actor EditorAssetStoreArtworkCache {
    static let shared = EditorAssetStoreArtworkCache()
    private var images: [UUID: Image] = [:]
    private var order: [UUID] = []

    func image(_ id: UUID) async throws -> Image {
        if let image = images[id] {
            return image
        }
        let data = try await EditorAssetStoreClient().artwork(id: id)
        try Task.checkCancellation()
        guard try Image.decodedImportByteCount(from: data) <= 2_560 * 2_560 * 4 else {
            throw EditorAssetStoreClient.StoreError("Ada Store returned invalid asset data.")
        }
        let image = try thumbnail(Image.decode(from: data))
        if images[id] == nil {
            if order.count >= 16 { images[order.removeFirst()] = nil }
            order.append(id)
        }
        images[id] = image
        return image
    }

    private func thumbnail(_ image: Image) throws -> Image {
        var extent = max(image.width, image.height)
        guard extent > 1_024 else {
            return image
        }
        var levels = 1
        while extent > 1_024 {
            extent /= 2
            levels += 1
        }
        return try ImageMipmaps.make(from: image, colorSpace: .sRGB, maximumLevelCount: levels).last ?? image
    }
}

private struct EditorAssetStoreArtwork: View {
    @Environment(\.theme) private var theme
    @State private var image: Image?
    let id: UUID?
    let height: Float

    var body: some View {
        ZStack {
            RoundedRectangleShape(cornerRadius: 4).fill(theme.editorColors.surfaceElevated)
            if let image {
                image.resizable().scaledToFit()
            } else {
                Text("\u{E3F4}").font(AdaEditorMaterialSymbolFont.font(size: 24)).foregroundColor(theme.editorColors.muted)
            }
        }
        .frame(maxWidth: .infinity, minHeight: height, maxHeight: height)
        .mask(RoundedRectangleShape(cornerRadius: 4))
        .task {
            guard let id else {
                return
            }
            if let loaded = try? await EditorAssetStoreArtworkCache.shared.image(id), !Task.isCancelled {
                await MainActor.run { image = loaded }
            }
        }
    }
}
