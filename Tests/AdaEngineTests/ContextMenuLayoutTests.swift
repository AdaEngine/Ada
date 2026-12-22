import AdaApp
import AdaECS
@testable import AdaEngine
import AdaInput
import AdaRender
@_spi(Internal) @testable import AdaUI
import Math
import Testing

struct ContextMenuLayoutTests {
    @Test("context menu reserves a full single-line title column")
    func contextMenuTitleWidth() {
        let menuWidth = ContextMenuMetrics.width(longestTitleCharacterCount: "Copy Relative Path".count)
        let regularTitleWidth = ContextMenuMetrics.titleWidth(menuWidth: menuWidth, hasSubmenu: false)
        let submenuTitleWidth = ContextMenuMetrics.titleWidth(menuWidth: menuWidth, hasSubmenu: true)

        #expect(menuWidth == 184)
        #expect(regularTitleWidth == 164)
        #expect(submenuTitleWidth == 148)
        #expect(ContextMenuMetrics.titleWidth(menuWidth: ContextMenuMetrics.minimumWidth, hasSubmenu: false) == 164)
    }

    @Test("Studio context menus reserve the shortcut column and taller command rows")
    func workbenchMetrics() {
        let compact = ContextMenuPresentation.Item(id: 1, title: "Open")
        let studio = ContextMenuPresentation.Item(id: 2, title: "Rename", shortcutLabel: "F2", workbenchStyle: true)
        #expect(ContextMenuMetrics.height(for: compact) == ContextMenuMetrics.rowHeight)
        #expect(ContextMenuMetrics.height(for: studio) == 32)
        #expect(ContextMenuMetrics.shortcutWidth(for: [compact]) == 0)
        #expect(ContextMenuMetrics.shortcutWidth(for: [studio]) == 22)
    }

    @MainActor
    @Test("keyboard selection starts at the current choice and reaches options below the viewport")
    func keyboardSelection() {
        let options = (0..<12).map {
            ContextMenuPresentation.Item(id: $0, title: "Option \($0)", isSelected: $0 == 8)
        }
        let selection = ContextMenuSelection(items: options)
        #expect(selection.index == 8)
        for _ in 0..<5 { #expect(selection.handle(.arrowDown) == .moved) }
        #expect(selection.handle(.enter) == .confirmed(11))
        #expect(selection.handle(.arrowUp) == .moved)
        #expect(selection.handle(.space) == .confirmed(10))
        #expect(selection.handle(.escape) == .ignored)
    }

    #if !os(iOS) && !os(visionOS)
        @MainActor
        @Test("context menus compose over the source window and only intercept input over the menu")
        func contextMenuOverlay() throws {
            if unsafe RenderEngine.shared == nil {
                unsafe RenderEngine.configurations.preferredBackend = .headless
                try RenderEngine.setupRenderEngine()
            }
            let previousManager = UIWindowManager.shared ?? UIWindowManager()
            let previousPresentation = ContextMenuPresentationCenter.present
            let previousDismissAll = ContextMenuPresentationCenter.dismissAll
            let previousInteraction = ContextMenuPresentationCenter.dismissForInteraction
            let previousDeactivation = ContextMenuPresentationCenter.dismissForDeactivation
            let previousViewportChange = ContextMenuPresentationCenter.dismissForViewportChange
            let previousSelectionKey = ContextMenuPresentationCenter.handleSelectionKey
            let manager = ContextMenuTestWindowManager()
            UIWindowManager.setShared(manager)
            defer {
                _ = ContextMenuPresentationCenter.dismissAll?()
                ContextMenuPresentationCenter.present = previousPresentation
                ContextMenuPresentationCenter.dismissAll = previousDismissAll
                ContextMenuPresentationCenter.dismissForInteraction = previousInteraction
                ContextMenuPresentationCenter.dismissForDeactivation = previousDeactivation
                ContextMenuPresentationCenter.dismissForViewportChange = previousViewportChange
                ContextMenuPresentationCenter.handleSelectionKey = previousSelectionKey
                UIWindowManager.setShared(previousManager)
            }

            let window = UIWindow(frame: Rect(x: 0, y: 0, width: 420, height: 280))
            let app = AppWorlds(main: World())
            ContextMenuPlugin().setup(in: app)
            var selectionCount = 0
            var dismissalCount = 0
            let presentation = ContextMenuPresentation(
                sourceWindow: window,
                location: Point(110, 75),
                items: [
                    .init(id: 1, title: "Open Reference", action: { selectionCount += 1 }),
                    .init(id: 2, title: "More", submenu: [.init(id: 3, title: "Copy Reference", action: { selectionCount += 10 })])
                ],
                onDismiss: { dismissalCount += 1 }
            )

            ContextMenuPresentationCenter.present?(presentation)
            try #require(window.subviews.contains { $0 is UIWindowOverlayView })
            #expect(manager.windows.count == 1)

            func sendMouse(at point: Point, button: MouseButton, phase: MouseEvent.Phase) {
                window.sendEvent(MouseEvent(window: window.id, button: button, mousePosition: point, phase: phase, modifierKeys: [], time: 0))
            }

            sendMouse(at: Point(120, 90), button: .left, phase: .began)
            sendMouse(at: Point(120, 90), button: .left, phase: .ended)
            #expect(selectionCount == 1)
            #expect(dismissalCount == 1)
            #expect(window.subviews.isEmpty)

            ContextMenuPresentationCenter.present?(presentation)
            sendMouse(at: Point(120, 120), button: .none, phase: .changed)
            #expect(window.subviews.count == 2)
            sendMouse(at: Point(320, 125), button: .left, phase: .began)
            sendMouse(at: Point(320, 125), button: .left, phase: .ended)
            #expect(selectionCount == 11)
            #expect(dismissalCount == 2)

            ContextMenuPresentationCenter.present?(presentation)
            sendMouse(at: Point(108, 90), button: .left, phase: .began)
            #expect(selectionCount == 11)
            #expect(dismissalCount == 3)
            #expect(window.subviews.isEmpty)

            ContextMenuPresentationCenter.present?(.init(
                sourceWindow: window,
                location: Point(110, 75),
                items: (0..<12).map { .init(id: $0, title: "Reference \($0)") },
                isSelectionMenu: true,
                placementBounds: Rect(x: 40, y: 35, width: 350, height: 200)
            ))
            window.sendEvent(MouseEvent(
                window: window.id,
                button: .scrollWheel,
                scrollDelta: Point(0, -100),
                mousePosition: Point(120, 90),
                phase: .changed,
                modifierKeys: [],
                time: 0
            ))
            #expect(window.subviews.count == 1, "The menu remains visible while scrolling its own list")
            ContextMenuPresentationCenter.dismissForViewportChange?(window)
            #expect(window.subviews.isEmpty)

            ContextMenuPresentationCenter.present?(.init(
                sourceWindow: window,
                location: Point(110, 75),
                items: presentation.items,
                isSelectionMenu: true
            ))
            func press(_ key: KeyCode) -> Bool {
                let keyEvent = KeyEvent(window: window.id, keyCode: key, modifiers: [], status: .down, time: 0, isRepeated: false)
                return ContextMenuPresentationCenter.handleSelectionKey?(keyEvent, window) ?? false
            }
            #expect(press(.arrowDown))
            #expect(press(.arrowRight))
            #expect(window.subviews.count == 2)
            #expect(press(.arrowLeft))
            #expect(window.subviews.count == 1)
            #expect(press(.enter))
            #expect(press(.enter))
            #expect(selectionCount == 21)
            #expect(window.subviews.isEmpty)

            let submenu = [ContextMenuPresentation.Item(id: 5, title: "Child", action: { selectionCount += 10 })]
            for key in [KeyCode.arrowRight, .enter, .space] {
                ContextMenuPresentationCenter.present?(.init(
                    sourceWindow: window,
                    location: Point(110, 75),
                    items: [.init(id: 4, title: "Disabled", submenu: submenu, isEnabled: false)],
                    isSelectionMenu: true
                ))
                _ = press(key)
                #expect(window.subviews.count == 1)
                _ = ContextMenuPresentationCenter.dismissAll?()
            }
            ContextMenuPresentationCenter.present?(.init(
                sourceWindow: window,
                location: Point(110, 75),
                items: presentation.items,
                isSelectionMenu: true
            ))
            sendMouse(at: Point(120, 120), button: .none, phase: .changed)
            #expect(window.subviews.count == 2)
            #expect(press(.enter))
            #expect(selectionCount == 31)
            #expect(window.subviews.isEmpty)

            ContextMenuPresentationCenter.present?(presentation)
            window.frame.size = Size(width: 220, height: 190)
            window.layoutSubviews()
            #expect(window.subviews.isEmpty, "Resizing the source window dismisses menus positioned for its old bounds")
        }

        @MainActor
        @Test("nested pointer coordinates round-trip through a transformed overlay")
        func nestedOverlayCoordinates() {
            let root = UIView(frame: Rect(x: 0, y: 0, width: 420, height: 280))
            let overlay = UIView(frame: Rect(x: 110, y: 75, width: 184, height: 90))
            let content = UIView(frame: Rect(x: 4, y: 5, width: 170, height: 80))
            overlay.affineTransform = Transform2D(scale: Vector2(2, 2))
            root.addSubview(overlay)
            overlay.addSubview(content)
            let local = Point(7, 9)
            let windowPoint = content.convert(local, to: root)
            #expect(windowPoint != local)
            #expect(root.convert(windowPoint, to: content) == local)
        }
    #endif
}

@MainActor
private final class ContextMenuTestWindowManager: UIWindowManager {
    override func showWindow(_: UIWindow, isFocused _: Bool) {}
    override func closeWindow(_: UIWindow) {}
    override func resizeWindow(_: UIWindow, size _: Size) {}
}
