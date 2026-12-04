@_spi(AdaEngine) import AdaEngine
import AdaScriptCompilerCore
import Foundation

struct EditorStudioToolLauncher: Equatable, Identifiable {
    enum Destination: Equatable {
        case script(panel: String, instance: ObjectIdentifier)
        case library(String, instance: ObjectIdentifier)
        #if os(Windows) || os(Linux)
        case extensionPanel(id: String, release: String)
        #endif
    }

    let id: String
    let project: UUID
    let title: String
    let placement: AdaScriptToolPlacement
    let icon: String
    let isAvailable: Bool
    let destination: Destination

    var stripItem: EditorToolStripItem { .init(identifier: id, title: title, icon: icon) }

    func matchesDestination(of other: Self) -> Bool {
        id == other.id && project == other.project && placement == other.placement && destination == other.destination
    }

    static func symbol(_ name: String?) -> String {
        if let name, name.hasPrefix("U+"), let codepoint = UInt32(name.dropFirst(2), radix: 16),
           AdaEditorMaterialSymbolFont.codepoints.contains(codepoint), let scalar = UnicodeScalar(codepoint) {
            return String(scalar)
        }
        return switch name {
        case "animation": "\u{E71C}"
        case "build": "\u{E869}"
        case "search": "\u{E8B6}"
        case "settings": "\u{E8B8}"
        case "view_in_ar": "\u{EFC9}"
        default: "\u{E87B}"
        }
    }
}

extension EditorStudioToolHost {
    var placedToolIDs: Set<String> {
        #if os(macOS) || os(Windows) || os(Linux)
        Set(definitions.filter { $0.schema.placement != nil }.map { $0.schema.id })
        #else
        []
        #endif
    }

    var legacyPanels: [EditorStudioToolPanel] { panels.filter { !placedToolIDs.contains($0.toolID) } }
    var legacyLibraryIDs: [String] { pluginLibraries.keys.filter { !placedToolIDs.contains($0) }.sorted() }
}

extension EditorViewModel {
    var studioToolLaunchers: [EditorStudioToolLauncher] {
        #if os(macOS) || os(Windows) || os(Linux)
        let project = studioTools.projectGeneration
        guard let projectURL, studioTools.isOpen(for: projectURL) else {
            return []
        }
        let activeToolID = activeStudioToolTab?.id
        let focusedPane = workbench.focusedPane
        let showsWorkbenchTool = focusedPane == .primary && (activeToolID != nil || studioTools.showsPluginWorkbench || workbench.isAssetStoreSelected)
        func isAvailable(_ context: AdaScriptToolContext?, id: String) -> Bool {
            guard context != nil else {
                return true
            }
            let targetPane = id == activeToolID ? workbench.pane(for: workbench.activeDocumentID) : focusedPane
            guard (!showsWorkbenchTool || id == activeToolID), !workbench.filesBrowserPanes.contains(targetPane),
                  case .asset(let asset)? = workbench.selectedDocument(in: targetPane) else {
                return false
            }
            return asset.kind == .model3D
        }
        var launchers = studioTools.definitions.compactMap { definition -> EditorStudioToolLauncher? in
            let schema = definition.schema
            guard let placement = schema.placement, studioTools.enabledIDs.contains(schema.id), studioTools.isCurrentLauncher(definition) else {
                return nil
            }
            let destination: EditorStudioToolLauncher.Destination
            if let library = studioTools.pluginLibraries[schema.id], schema.panelID == nil {
                destination = .library(schema.id, instance: ObjectIdentifier(library))
            } else if let panel = studioTools.panels.first(where: { panel in
                panel.toolID == schema.id && !panel.isRetired && (schema.panelID.map { panel.id == schema.id + ":" + $0 } ?? true)
            }) {
                destination = .script(panel: panel.id, instance: ObjectIdentifier(panel))
            } else {
                return nil
            }
            let id = "studio.script." + schema.id
            return .init(
                id: id,
                project: project,
                title: schema.name,
                placement: placement,
                icon: EditorStudioToolLauncher.symbol(schema.icon),
                isAvailable: isAvailable(schema.context, id: id),
                destination: destination
            )
        }
        #if os(Windows) || os(Linux)
        launchers += extensions.inventory.compactMap { item in
            guard let placement = item.schema.placement, extensions.isEnabled(item, project: projectURL) else {
                return nil
            }
            let id = "studio.extension." + item.id
            return .init(
                id: id,
                project: project,
                title: item.schema.name,
                placement: placement,
                icon: EditorStudioToolLauncher.symbol(item.schema.icon),
                isAvailable: isAvailable(item.schema.context, id: id),
                destination: .extensionPanel(id: item.id, release: item.release)
            )
        }
        #endif
        return launchers.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
        #else
        return []
        #endif
    }

    func openStudioTool(_ launcher: EditorStudioToolLauncher) {
        guard let current = availableStudioTool(matching: launcher) else {
            return
        }
        #if os(Windows) || os(Linux)
        if case let .extensionPanel(id, release) = current.destination,
           let item = extensions.inventory.first(where: { $0.id == id && $0.release == release }) {
            let documentID = workbench.activeDocumentID
            Task {
                guard await extensions.isInstalled(item) else {
                    await extensions.reload()
                    return
                }
                guard item.schema.context == nil || workbench.activeDocumentID == documentID,
                      let latest = availableStudioTool(matching: current) else { return }
                presentStudioTool(latest)
            }
            return
        }
        #endif
        presentStudioTool(current)
    }

    private func availableStudioTool(matching launcher: EditorStudioToolLauncher) -> EditorStudioToolLauncher? {
        studioToolLaunchers.first { $0.isAvailable && $0.matchesDestination(of: launcher) }
    }

    private func presentStudioTool(_ launcher: EditorStudioToolLauncher) {
        switch launcher.placement {
        case .panelLeft:
            activateLeftTopTool(launcher.stripItem)
        case .panelRight:
            activateRightTool(launcher.stripItem)
        case .menuBar:
            toolStrip.selectRightTool(launcher.stripItem)
            showRightPanel = true
        case .workspace:
            if !studioToolTabs.contains(where: { $0.matchesDestination(of: launcher) }) { studioToolTabs.append(launcher) }
            activeStudioToolTab = launcher
            studioTools.showsPluginWorkbench = false
            workbench.deselectAssetStore()
            workbench.focusedPane = .primary
        }
    }

    func studioTool(for slot: String) -> EditorStudioToolLauncher? {
        guard slot.hasPrefix("studio.script.") || slot.hasPrefix("studio.extension.") else {
            return nil
        }
        return studioToolLaunchers.first { $0.id == slot && $0.isAvailable }
    }

    func retireUnavailableStudioToolLaunchers(_ previous: [EditorStudioToolLauncher], _ current: [EditorStudioToolLauncher]) {
        let available = current.filter(\.isAvailable)
        func replacement(for launcher: EditorStudioToolLauncher) -> EditorStudioToolLauncher? {
            available.first { $0.matchesDestination(of: launcher) }
        }
        studioToolTabs = studioToolTabs.compactMap(replacement(for:))
        activeStudioToolTab = activeStudioToolTab.flatMap(replacement(for:))
        for launcher in previous where replacement(for: launcher) == nil {
            if toolStrip.activeLeftTopTool == launcher.id {
                toolStrip.activeLeftTopTool = "fileTree"
                showLeftPanel = false
            }
            if toolStrip.activeRightTool == launcher.id {
                toolStrip.activeRightTool = "studioTools"
                showRightPanel = false
            }
        }
    }
}

struct EditorStudioToolDestinationView: View {
    let model: EditorViewModel
    let launcher: EditorStudioToolLauncher

    var body: some View {
        switch launcher.destination {
        case .script(let id, _):
            if let panel = model.studioTools.panels.first(where: { $0.id == id && !$0.isRetired }) {
                EditorStudioScriptPanelView(panel: panel)
                    .padding(10)
            }
        case .library(let id, _):
            if let library = model.studioTools.pluginLibraries[id] {
                EditorStudioPluginWorkbench(host: model.studioTools, library: library)
                    .id(ObjectIdentifier(library))
            }
        #if os(Windows) || os(Linux)
        case let .extensionPanel(id, release):
            if let project = model.projectURL, let item = model.extensions.inventory.first(where: { $0.id == id && $0.release == release }) {
                EditorStudioExtensionToolContent(item: item, model: model.extensions, workbench: model.workbench, project: project)
                    .padding(12)
            }
        #endif
        }
    }
}

struct EditorStudioWorkspaceLauncher: View {
    let launcher: EditorStudioToolLauncher
    let size: Float
    let shouldFocus: Bool
    let action: () -> Void
    let onFocus: () -> Void
    @Environment(\.viewProxy) private var proxy

    var body: some View {
        EditorSceneToolbarButton(
            title: launcher.title,
            symbol: launcher.icon,
            identifier: "studio.tool.workspace.launch." + launcher.id,
            isEnabled: launcher.isAvailable,
            size: size,
            action: action
        )
        .onChange(of: shouldFocus) { _, requested in
            guard requested else {
                return
            }
            proxy.focusFirstControl()
            onFocus()
        }
    }
}
