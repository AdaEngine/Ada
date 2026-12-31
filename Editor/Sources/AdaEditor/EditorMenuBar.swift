//
//  EditorMenuBar.swift
//  AdaEngine
//

import AdaEngine

#if os(Windows)
    @_spi(Internal) import AdaPlatform
#endif

#if canImport(AppKit)
    import AppKit
#endif

@MainActor
enum EditorMenuCommand: CaseIterable {
    case checkForUpdates
    case installCLI
    case showSettings
    case showMovieMaker
    case debugOverlayOff, debugOverlayRedraw, debugOverlayLayoutBounds, debugOverlayHitTestTarget, debugOverlayFocusedNode
    case newFile, newProject, openProject, importAssets, save, saveAll, closeEditor
    #if os(Windows) || os(Linux)
        case installStudioExtension, showStudioTools
    #endif
    case undo, redo, cut, copy, paste, selectAll, findInFile, findInProject
    case navigateBack, navigateForward, showProjectNavigator, showInspector, showBuildOutput, showProblems, enterFullScreen
    case refreshProjectFiles, revealProject, openProjectInTerminal, showAssetStore, showProjectSettings, showProjectDependencies, showPackageTasks
    case shareSession
    case build, run, runTests, stop, clean, updateDependencies, exportNativeMacOS, exportNativeWeb, exportNativeAndroid
    #if os(Windows) || os(Linux)
        case exportPortableDesktop
    #endif
    case showPreview, rebuildPreview, closeEditorTab, closeAllEditorTabs, increaseCodeFontSize, decreaseCodeFontSize, resetCodeFontSize
    case minimizeWindow, zoomWindow, bringAllToFront, showDocumentation, showSourceRepository
}

@MainActor
final class EditorMenuCommandRouter {
    static let shared = EditorMenuCommandRouter()

    private weak var owner: AnyObject?
    private var handler: ((EditorMenuCommand) -> Bool)?
    #if os(macOS)
        private struct Workspace {
            weak var model: EditorViewModel?
        }
        private var workspaces: [Workspace] = []
    #endif

    private init() {}

    func install(owner: AnyObject, handler: @escaping (EditorMenuCommand) -> Bool) {
        self.owner = owner
        self.handler = handler
        #if os(macOS)
            if let workspace = owner as? EditorViewModel {
                workspaces.removeAll { $0.model == nil || $0.model === workspace }
                workspaces.append(Workspace(model: workspace))
            }
        #endif
    }

    func uninstall(owner: AnyObject) {
        #if os(macOS)
            workspaces.removeAll { $0.model == nil || $0.model === owner }
        #endif
        guard self.owner === owner else {
            return
        }
        self.owner = nil
        self.handler = nil
    }

    @discardableResult
    func perform(_ command: EditorMenuCommand, windowHandler: ((EditorMenuCommand) -> Bool)? = nil) -> Bool {
        #if os(macOS) || os(Windows) || os(Linux)
            if command == .installCLI, EditorDistribution.current == .standalone {
                EditorCLIInstallationPresentation.install()
                return true
            }
        #endif
        if command == .checkForUpdates {
            EditorUpdateCenter.shared.checkForUpdates()
            return true
        }
        if command == .showDocumentation {
            return EditorDocumentationWindowController.open()
        }
        #if os(macOS)
            if let handled = EditorDocumentationWindowController.handleMenuCommand(command) {
                return handled
            }
        #endif
        if let editingCommand = command.textEditingCommand,
            UIWindowManager.shared?.activeWindow?.uiPerformTextEditingCommand(editingCommand) == true {
            return true
        }
        if performPlatformCommand(command) {
            return true
        }
        #if os(macOS)
            // AppKit shares one menu bar across windows. Use the project that owns the key window.
            if command == .showAssetStore || command == .closeEditorTab || command == .shareSession, let window = UIWindowManager.shared?.activeWindow {
                if let workspace = workspaces.compactMap(\.model).first(where: { $0.cliHostWindow === window }) {
                    return workspace.handleMenuCommand(command)
                }
                if command == .showAssetStore || command == .shareSession || owner is EditorViewModel {
                    return false
                }
            }
        #endif
        if let windowHandler {
            return windowHandler(command)
        }
        guard owner != nil else {
            handler = nil
            return false
        }
        return handler?(command) ?? false
    }

    private func performPlatformCommand(_ command: EditorMenuCommand) -> Bool {
        #if canImport(AppKit)
            switch command {
            case .closeEditor:
                UIWindowManager.shared?.activeWindow?.close()
            case .enterFullScreen:
                NSApp.keyWindow?.toggleFullScreen(nil)
            case .minimizeWindow:
                NSApp.keyWindow?.miniaturize(nil)
            case .zoomWindow:
                NSApp.keyWindow?.zoom(nil)
            case .bringAllToFront:
                NSApp.arrangeInFront(nil)
            case .showSourceRepository:
                guard let url = URL(string: "https://github.com/AdaEngine/AdaEngine") else {
                    return false
                }
                NSWorkspace.shared.open(url)
            default:
                return false
            }
            return true
        #else
            switch command {
            #if os(Windows)
                case .minimizeWindow:
                    return WindowsNativeDialogs.minimizeActiveWindow()
            #endif
            case .closeEditor:
                UIWindowManager.shared?.activeWindow?.close()
            case .enterFullScreen:
                if let window = UIWindowManager.shared?.activeWindow {
                    window.setWindowMode(window.isFullscreen ? .windowed : .fullscreen)
                }
            case .zoomWindow:
                UIWindowManager.shared?.activeWindow?.setWindowMode(.fullScreenWindowed)
            case .bringAllToFront:
                UIWindowManager.shared?.activeWindow?.showWindow(makeFocused: true)
            case .showSourceRepository:
                guard let url = URL(string: "https://github.com/AdaEngine/Ada") else {
                    return false
                }
                return Application.shared.openURL(url)
            default:
                return false
            }
            return true
        #endif
    }
}

extension EditorMenuCommand {
    var textEditingCommand: UITextEditingCommand? {
        switch self {
        case .undo: .undo
        case .redo: .redo
        case .cut: .cut
        case .copy: .copy
        case .paste: .paste
        case .selectAll: .selectAll
        default: nil
        }
    }
}

@MainActor
enum EditorMenuBar {
    static func makeMenus(
        workspace: EditorViewModel? = nil,
        includesAssetStore: Bool = true,
        workbenchCommand: ((EditorMenuCommand) -> Bool)? = nil
    ) -> [UIMenu] {
        var menus = [
            systemMenu(), fileMenu(workbenchCommand: workbenchCommand), editMenu(), viewMenu(),
            projectMenu(includesAssetStore: includesAssetStore, workbenchCommand: workbenchCommand),
            buildMenu(), codeMenu(), windowMenu(),
        ]
        #if os(macOS) || os(Windows) || os(Linux)
        if let workspace, workspace.projectURL != nil {
            menus.append(pluginsMenu(workspace))
        }
        #endif
        menus.append(helpMenu())
        return menus
    }

    private static func pluginsMenu(_ workspace: EditorViewModel) -> UIMenu {
        let launchers = workspace.studioToolLaunchers.filter { $0.placement == .menuBar }
        let menu = UIMenu(id: "Plugins", title: L10n.tr("Plugins"))
        menu.showsDisabledItems = true
        menu.usesWorkbenchStyle = true
        menu.revision = workspace.studioTools.projectGeneration.uuidString + String(describing: launchers)
        if launchers.isEmpty {
            let empty = MenuItem(title: L10n.tr("No enabled plugins"))
            empty.isEnabled = false
            menu.add(empty)
        }
        for launcher in launchers {
            let item = MenuItem(title: launcher.title, action: UIEventAction { [weak workspace] in
                workspace?.openStudioTool(launcher)
            })
            item.symbol = .init(glyph: launcher.icon, font: AdaEditorMaterialSymbolFont.font(size: 16), fontURL: AdaEditorMaterialSymbolFont.fontURL)
            item.isEnabled = launcher.isAvailable
            menu.add(item)
        }
        return menu
    }

    private static func systemMenu() -> UIMenu {
        #if os(Windows) || os(Linux)
            let menu = UIMenu(title: L10n.text("Studio"), image: applicationMenuLogo, placement: .application)
        #else
            let menu = UIMenu(title: L10n.text("System"), placement: .application)
        #endif
        menu.add(item("Settings...", command: .showSettings, key: .comma))
        if EditorDistribution.current == .standalone {
            menu.add(item("Check for Updates…", command: .checkForUpdates))
            #if os(macOS) || os(Windows) || os(Linux)
                menu.add(item("Install adastudio Command in PATH…", command: .installCLI))
            #endif
        }
        menu.add(item("Movie Maker", command: .showMovieMaker))
        menu.add(MenuItem.separator)
        menu.add(item("Disable Debug Overlay", command: .debugOverlayOff))
        menu.add(item("Debug Overlay: Redraw", command: .debugOverlayRedraw))
        menu.add(item("Debug Overlay: Layout Bounds", command: .debugOverlayLayoutBounds))
        menu.add(item("Debug Overlay: Hit Test Target", command: .debugOverlayHitTestTarget))
        menu.add(item("Debug Overlay: Focused Node", command: .debugOverlayFocusedNode))
        return menu
    }

    #if os(Windows) || os(Linux)
        private static let applicationMenuLogo = ProjectOpeningAssets.loadAdaEngineLogo()
    #endif

    private static func fileMenu(workbenchCommand: ((EditorMenuCommand) -> Bool)?) -> UIMenu {
        let file = menu(
            "File",
            items: [
                item("New File", command: .newFile, key: .n),
                item("New Project", command: .newProject, key: .n, modifiers: [.main, .shift]),
                item("Open Project...", command: .openProject, key: .o),
                MenuItem.separator,
                item("Import Assets...", command: .importAssets, key: .i, modifiers: [.main, .shift]),
                MenuItem.separator,
                item("Save", command: .save, key: .s),
                item("Save All", command: .saveAll, key: .s, modifiers: [.main, .alt]),
                MenuItem.separator,
                item("Close Editor Tab", command: .closeEditorTab, key: .w, handler: workbenchCommand),
                item("Close Window", command: .closeEditor, key: .w, modifiers: [.main, .shift]),
            ]
        )
        #if os(Windows) || os(Linux)
            file.add(item("Studio Tools", command: .showStudioTools))
            file.add(item("Install Extension from File…", command: .installStudioExtension))
        #endif
        return file
    }

    private static func editMenu() -> UIMenu {
        menu(
            "Edit",
            items: [
                item("Undo", command: .undo, key: .z),
                item("Redo", command: .redo, key: .z, modifiers: [.main, .alt]),
                MenuItem.separator,
                item("Cut", command: .cut, key: .x),
                item("Copy", command: .copy, key: .c),
                item("Paste", command: .paste, key: .v),
                item("Select All", command: .selectAll, key: .a),
                MenuItem.separator,
                item("Find in File", command: .findInFile, key: .f),
                item("Find in Project", command: .findInProject, key: .f, modifiers: [.main, .shift]),
            ]
        )
    }

    private static func viewMenu() -> UIMenu {
        menu(
            "View",
            items: [
                item("Navigate Back", command: .navigateBack, key: .leftBracket),
                item("Navigate Forward", command: .navigateForward, key: .rightBracket),
                MenuItem.separator,
                item("Project Navigator", command: .showProjectNavigator, key: .num1),
                item("Inspector", command: .showInspector, key: .num2),
                item("Build Output", command: .showBuildOutput, key: .num3),
                item("Problems", command: .showProblems, key: .num4),
                MenuItem.separator,
                item("Enter Full Screen", command: .enterFullScreen, key: .f, modifiers: [.main, .control]),
            ]
        )
    }

    private static func projectMenu(includesAssetStore: Bool, workbenchCommand: ((EditorMenuCommand) -> Bool)?) -> UIMenu {
        var items = [
            item("Refresh Files", command: .refreshProjectFiles),
            item("Reveal Project in File Manager", command: .revealProject),
            item("Open Project in Terminal", command: .openProjectInTerminal),
            MenuItem.separator,
        ]
        #if os(macOS) || os(Windows)
            items.append(item(
                "Share Session…",
                command: .shareSession,
                key: EditorWorkspaceShortcut.shareSession.key,
                modifiers: EditorWorkspaceShortcut.shareSession.modifiers,
                handler: workbenchCommand
            ))
        #endif
        #if os(macOS)
            items.append(item("Ada Asset Store", command: .showAssetStore, handler: workbenchCommand))
        #elseif os(Windows)
            if includesAssetStore {
                items.append(item("Ada Asset Store", command: .showAssetStore, handler: workbenchCommand))
            }
        #endif
        items += [
            item("Project Settings", command: .showProjectSettings),
            item("Project Dependencies", command: .showProjectDependencies),
            item("Swift Package Tasks", command: .showPackageTasks),
            item("Update Dependencies", command: .updateDependencies),
        ]
        return menu("Project", items: items)
    }

    private static func buildMenu() -> UIMenu {
        var items = [
            item("Build Project", command: .build, key: .b),
            item("Run", command: .run, key: .r),
            item("Run Tests", command: .runTests, key: .u),
            item("Export AdaScript to macOS…", command: .exportNativeMacOS),
            item("Export AdaScript to Web…", command: .exportNativeWeb),
            item("Export to Android…", command: .exportNativeAndroid),
        ]
        #if os(Windows)
            items.append(item("Export AdaScript to Windows…", command: .exportPortableDesktop))
        #elseif os(Linux)
            items.append(item("Export AdaScript to Linux…", command: .exportPortableDesktop))
        #endif
        items += [
            item("Stop", command: .stop, key: .period),
            MenuItem.separator,
            item("Clean Build Artifacts", command: .clean, key: .k, modifiers: [.main, .shift]),
            item("Show Build Output", command: .showBuildOutput),
        ]
        return menu("Build", items: items)
    }

    private static func codeMenu() -> UIMenu {
        menu(
            "Code",
            items: [
                item("Show Preview", command: .showPreview),
                item("Rebuild Preview", command: .rebuildPreview, key: EditorWorkspaceShortcut.rebuildPreview.key, modifiers: EditorWorkspaceShortcut.rebuildPreview.modifiers),
                MenuItem.separator,
                item("Close All Editor Tabs", command: .closeAllEditorTabs, key: .w, modifiers: [.main, .alt]),
                MenuItem.separator,
                item("Increase Font Size", command: .increaseCodeFontSize, key: .plus),
                item("Decrease Font Size", command: .decreaseCodeFontSize, key: .minus),
                item("Reset Font Size", command: .resetCodeFontSize, key: .num0),
            ]
        )
    }

    private static func windowMenu() -> UIMenu {
        menu(
            "Window",
            items: [
                item("Minimize", command: .minimizeWindow, key: .m),
                item("Zoom", command: .zoomWindow),
                MenuItem.separator,
                item("Bring All to Front", command: .bringAllToFront),
            ]
        )
    }

    private static func helpMenu() -> UIMenu {
        menu(
            "Help",
            items: [
                item("Ada Documentation", command: .showDocumentation),
                item("Ada on GitHub", command: .showSourceRepository),
            ]
        )
    }

    private static func menu(_ title: String, items: [MenuItem]) -> UIMenu {
        let menu = UIMenu(id: title, title: L10n.tr(title))
        menu.usesWorkbenchStyle = true
        for item in items { menu.add(item) }
        return menu
    }

    private static func item(
        _ title: String,
        command: EditorMenuCommand,
        key: KeyCode? = nil,
        modifiers: KeyModifier? = .main,
        handler: ((EditorMenuCommand) -> Bool)? = nil
    ) -> MenuItem {
        var key = key
        var modifiers = modifiers
        #if os(Windows) || os(Linux)
            if key == .plus { key = .equals }
            if modifiers?.contains(.main) == true {
                modifiers?.remove(.main)
                modifiers?.insert(.control)
            }
        #endif
        let item = MenuItem(
            title: L10n.tr(title),
            action: UIEventAction { EditorMenuCommandRouter.shared.perform(command, windowHandler: handler) },
            keyEquivalent: key,
            keyEquivalentModifierMask: modifiers
        )
        if let glyph = command.menuGlyph {
            item.symbol = AdaEditorMaterialSymbolFont.menuSymbol(glyph)
        }
        return item
    }
}

private extension EditorMenuCommand {
    var menuGlyph: String? {
        switch self {
        case .newFile: "\u{E24D}"
        case .newProject, .openProject, .revealProject: "\u{E2C8}"
        case .save, .saveAll: "\u{E161}"
        case .closeEditorTab, .closeAllEditorTabs: "\u{E5CD}"
        case .showProjectNavigator: "\u{E2C7}"
        case .showInspector: "\u{E429}"
        case .showBuildOutput: "\u{EB8E}"
        case .showProblems: "\u{E001}"
        case .showProjectSettings, .showSettings: "\u{E8B8}"
        case .shareSession: "\u{E157}"
        case .build: "\u{E869}"
        case .run: "\u{E037}"
        case .stop: "\u{E047}"
        default: nil
        }
    }
}

@MainActor
struct EditorWorkspaceShortcut {
    let key: KeyCode
    var modifiers: KeyModifier = [.command, .alt]

    static let projectPicker = Self(key: .o)
    static let mode = Self(key: .e, modifiers: [.command, .shift])
    static let shareSession = Self(key: .j)
    static let signIn = Self(key: .i)
    static let runDestination = Self(key: .g)
    static let runTarget = Self(key: .r)
    static let debugTarget = Self(key: .d)
    static let stopTarget = Self(key: .period)
    static let rebuildPreview = Self(key: .p)
    static let renameEntity = Self(key: .f2, modifiers: [])
    static let toolStrip: [String: Self] = [
        "fileTree": Self(key: .num1),
        "sourceControl": Self(key: .num2),
        "logs": Self(key: .num3),
        "build": Self(key: .num4),
        "debug": Self(key: .num5),
        "animator": Self(key: .num6),
        "agentChat": Self(key: .num7),
        "inspector": Self(key: .num8),
        "plugins": Self(key: .num9),
        "tweaks": Self(key: .t),
        "projectDependencies": Self(key: .b),
        "swiftPackageTasks": Self(key: .k),
        "projectSettings": Self(key: .comma),
    ]

    var label: String { MenuItem.shortcutLabel(for: key, modifiers: modifiers) }

    func action(_ perform: @escaping () -> Void) -> KeyboardShortcutAction {
        KeyboardShortcutAction(key, modifiers: modifiers, exactModifiers: true, allowsRepeat: false, action: perform)
    }
}
