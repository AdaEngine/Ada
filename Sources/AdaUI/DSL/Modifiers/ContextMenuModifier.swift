//
//  ContextMenuModifier.swift
//  AdaEngine
//
//  Created by Codex on 29.04.2026.
//

import AdaInput
import AdaText
import AdaUtils
import Math

extension View {
    /// Presents a context menu after a secondary click, or a long press on iOS and Android.
    /// Set `opensOnPrimaryAction` to also open below the view on a click or tap.
    /// Either activation option allows a focused view to open the menu with Enter or Space.
    /// Workbench menus can also open with Shift+F10 while their content has focus.
    public func contextMenu<MenuItems: View>(
        opensOnPrimaryAction: Bool = false,
        keyboardSelection: Bool = false,
        workbenchStyle: Bool = false,
        onPresent: (() -> Void)? = nil,
        onDismiss: (() -> Void)? = nil,
        @ViewBuilder menuItems: @escaping () -> MenuItems
    ) -> some View {
        modifier(
            ContextMenuViewModifier(
                content: self,
                minimumPressDuration: 0.75,
                opensOnPrimaryAction: opensOnPrimaryAction,
                keyboardSelection: keyboardSelection,
                workbenchStyle: workbenchStyle,
                onPresent: onPresent,
                onDismiss: onDismiss,
                menuItems: menuItems
            )
        )
    }
}

@_spi(Internal)
public struct ContextMenuPresentation {
    public struct Item: Identifiable {
        public enum Role {
            case destructive
        }

        public let id: Int
        public let title: String
        public let role: Role?
        public let action: (() -> Void)?
        public let submenu: [Self]
        public let isSeparator: Bool
        public let isSelected: Bool
        public let isHeading: Bool
        public let textFont: Font?
        public let highlightedText: Range<Int>?
        public let isEnabled: Bool
        public let symbol: MenuItem.Symbol?
        public let shortcutLabel: String?
        public let workbenchStyle: Bool

        public init(
            id: Int,
            title: String,
            role: Role? = nil,
            action: (() -> Void)? = nil,
            submenu: [Self] = [],
            isSeparator: Bool = false,
            isSelected: Bool = false,
            isHeading: Bool = false,
            textFont: Font? = nil,
            highlightedText: Range<Int>? = nil,
            isEnabled: Bool = true,
            symbol: MenuItem.Symbol? = nil,
            shortcutLabel: String? = nil,
            workbenchStyle: Bool = false
        ) {
            self.id = id
            self.title = title
            self.role = role
            self.action = action
            self.submenu = submenu
            self.isSeparator = isSeparator
            self.isSelected = isSelected
            self.isHeading = isHeading
            self.textFont = textFont
            self.highlightedText = highlightedText
            self.isEnabled = isEnabled
            self.symbol = symbol
            self.shortcutLabel = shortcutLabel
            self.workbenchStyle = workbenchStyle
        }
    }

    public let sourceWindow: UIWindow?
    public let location: Point
    public let items: [Item]
    public let onDismiss: (() -> Void)?
    public let isSelectionMenu: Bool
    public let placementBounds: Rect?
    public let avoidanceBounds: Rect?

    public init(
        sourceWindow: UIWindow?,
        location: Point,
        items: [Item],
        onDismiss: (() -> Void)? = nil,
        isSelectionMenu: Bool = false,
        placementBounds: Rect? = nil,
        avoidanceBounds: Rect? = nil
    ) {
        self.sourceWindow = sourceWindow
        self.location = location
        self.items = items
        self.onDismiss = onDismiss
        self.isSelectionMenu = isSelectionMenu
        self.placementBounds = placementBounds
        self.avoidanceBounds = avoidanceBounds
    }
}

@_spi(Internal)
@MainActor
public enum ContextMenuPresentationCenter {
    public static var present: ((ContextMenuPresentation) -> Void)?
    public static var dismissAll: (() -> Bool)?
    public static var dismissForInteraction: ((UIWindow, Point) -> Void)?
    public static var dismissForDeactivation: ((UIWindow?) -> Void)?
    public static var dismissForViewportChange: ((UIWindow?) -> Void)?
    public static var handleSelectionKey: ((KeyEvent, UIWindow?) -> Bool)?

    static func viewportDidChange(in owner: (any ViewOwner)?) {
        if let overlay = owner?.containerView?.parentView as? UIWindowOverlayView, overlay.capturesBackgroundInput {
            overlay.onViewportScroll?()
        } else {
            dismissForViewportChange?(owner?.window)
        }
    }
}

/// A submenu entry for ``View/contextMenu(menuItems:)``.
public struct ContextMenuSubmenu<MenuItems: View>: View {
    public typealias Body = Never
    public var body: Never { fatalError("Unreachable code") }

    let title: String
    let menuItems: () -> MenuItems

    public init(_ title: String, @ViewBuilder menuItems: @escaping () -> MenuItems) {
        self.title = title
        self.menuItems = menuItems
    }
}

/// A selectable menu action with a checkmark independent of the label's font.
public struct ContextMenuOption: View {
    public typealias Body = Never
    public var body: Never { fatalError("Unreachable code") }

    let title: String
    let isSelected: Bool
    let symbol: MenuItem.Symbol?
    let shortcutLabel: String?
    let action: () -> Void

    public init(
        _ title: String,
        isSelected: Bool = false,
        symbol: MenuItem.Symbol? = nil,
        shortcutLabel: String? = nil,
        action: @escaping () -> Void
    ) {
        self.title = title
        self.isSelected = isSelected
        self.symbol = symbol
        self.shortcutLabel = shortcutLabel
        self.action = action
    }
}

private struct ContextMenuViewModifier<WrappedContent: View, MenuItems: View>: ViewModifier, ViewNodeBuilder {
    typealias Body = Never

    let content: WrappedContent
    let minimumPressDuration: TimeInterval
    let opensOnPrimaryAction: Bool
    let keyboardSelection: Bool
    let workbenchStyle: Bool
    let onPresent: (() -> Void)?
    let onDismiss: (() -> Void)?
    let menuItems: () -> MenuItems

    func buildViewNode(in context: BuildContext) -> ViewNode {
        ContextMenuModifierNode(
            contentNode: context.makeNode(from: content),
            content: content,
            minimumPressDuration: minimumPressDuration,
            opensOnPrimaryAction: opensOnPrimaryAction,
            keyboardSelection: keyboardSelection,
            workbenchStyle: workbenchStyle,
            onPresent: onPresent,
            onDismiss: onDismiss,
            menuItems: menuItems
        )
    }
}

private final class ContextMenuModifierNode<MenuItems: View>: ViewModifierNode, WindowDragBlockingNode, KeyboardShortcutHandling {
    #if IOS || VISIONOS || ANDROID
        // Long presses are timed per frame on touch platforms only.
        override static var updatesEveryFrame: Bool { true }
    #endif

    private let minimumPressDuration: TimeInterval
    private var opensOnPrimaryAction: Bool
    private var keyboardSelection: Bool
    private var workbenchStyle: Bool
    private var primaryPressLocation: Point?
    private var onPresent: (() -> Void)?
    private var onDismiss: (() -> Void)?
    private var menuItems: () -> MenuItems
    private var pressStartLocation: Point?
    private var pressLocation: Point?
    private var lastPressMouseEvent: MouseEvent?
    private var lastPressTouches: Set<TouchEvent>?
    private weak var activeContentEventNode: ViewNode?
    private weak var shortcutHost: KeyboardShortcutRegistering?
    private var elapsedPressDuration: TimeInterval = 0
    private var didPresentForCurrentPress = false

    init<Content: View>(
        contentNode: ViewNode,
        content: Content,
        minimumPressDuration: TimeInterval,
        opensOnPrimaryAction: Bool,
        keyboardSelection: Bool,
        workbenchStyle: Bool,
        onPresent: (() -> Void)?,
        onDismiss: (() -> Void)?,
        menuItems: @escaping () -> MenuItems
    ) {
        self.opensOnPrimaryAction = opensOnPrimaryAction
        self.keyboardSelection = keyboardSelection
        self.workbenchStyle = workbenchStyle
        self.minimumPressDuration = minimumPressDuration
        self.onPresent = onPresent
        self.onDismiss = onDismiss
        self.menuItems = menuItems
        super.init(contentNode: contentNode, content: content)
    }

    override func updateViewOwner(_ owner: ViewOwner) {
        shortcutHost?.unregisterKeyboardShortcut(target: self)
        super.updateViewOwner(owner)
        shortcutHost = owner as? KeyboardShortcutRegistering
        shortcutHost?.registerKeyboardShortcut(target: self)
    }

    override func didMove(to parent: ViewNode?) {
        super.didMove(to: parent)
        if parent == nil {
            shortcutHost?.unregisterKeyboardShortcut(target: self)
            shortcutHost = nil
        }
    }

    func handleShortcutIfNeeded(event: KeyEvent) -> Bool {
        guard workbenchStyle, acceptsPresentationInput, environment.isEnabled,
              event.status == .down, !event.isRepeated, event.keyCode == .f10,
              event.modifiers.subtracting(.capsLock) == .shift
        else { return false }

        var focused = (owner as? FocusedInputContainer)?.focusManager.focusedNode
        while let node = focused {
            if node === self {
                presentBelowField()
                return true
            }
            focused = node.parent
        }
        return false
    }

    override func hitTest(_ point: Point, with event: any InputEvent) -> ViewNode? {
        guard self.point(inside: point, with: event) else {
            return nil
        }

        if let mouseEvent = event as? MouseEvent {
            if mouseEvent.button == .right || (opensOnPrimaryAction && mouseEvent.button == .left) {
                return self
            }

            #if IOS || VISIONOS || ANDROID
                if mouseEvent.button == .left, mouseEvent.phase == .began {
                    activeContentEventNode = super.hitTest(point, with: event)
                    return self
                }
            #endif

            return super.hitTest(point, with: event)
        }

        if opensOnPrimaryAction, event is TouchEvent {
            return self
        }

        #if IOS || VISIONOS || ANDROID
            if let touchEvent = event as? TouchEvent, touchEvent.phase == .began {
                activeContentEventNode = super.hitTest(point, with: event)
                return self
            }
        #endif
        return super.hitTest(point, with: event)
    }

    override var canBecomeFocused: Bool { (opensOnPrimaryAction || keyboardSelection) && environment.isEnabled }

    override func onKeyEvent(_ event: KeyEvent) {
        guard
            opensOnPrimaryAction || keyboardSelection, environment.isEnabled, event.status == .down, !event.isRepeated,
            event.keyCode == .enter || event.keyCode == .space
        else {
            return
        }
        presentBelowField()
    }

    override func onMouseEvent(_ event: MouseEvent) {
        if opensOnPrimaryAction, event.button == .left {
            trackPrimaryPress(at: event.mousePosition, phase: event.phase)
            return
        }
        switch event.phase {
        case .began:
            if event.button == .right {
                present(at: event.mousePosition)
                resetPressTracking()
                return
            }

            #if IOS || VISIONOS || ANDROID
                if event.button == .left {
                    lastPressMouseEvent = event
                    lastPressTouches = nil
                    startPressTracking(at: event.mousePosition)
                }
            #endif
        case .changed:
            if pressStartLocation != nil {
                pressLocation = event.mousePosition
            }
        case .ended,
            .cancelled:
            break
        }

        activeContentEventNode?.onMouseEvent(event)

        if event.phase == .ended || event.phase == .cancelled {
            resetPressTracking()
        }
    }

    override func onTouchesEvent(_ touches: Set<TouchEvent>) {
        if opensOnPrimaryAction, let touch = touches.first {
            let phase: MouseEvent.Phase
            switch touch.phase {
            case .began: phase = .began
            case .moved: phase = .changed
            case .ended: phase = .ended
            case .cancelled: phase = .cancelled
            }
            trackPrimaryPress(at: touch.location, phase: phase)
            return
        }
        #if IOS || VISIONOS || ANDROID
            guard let touch = touches.first else {
                contentNode.onTouchesEvent(touches)
                return
            }

            switch touch.phase {
            case .began:
                lastPressMouseEvent = nil
                lastPressTouches = touches
                startPressTracking(at: touch.location)
            case .moved:
                lastPressTouches = touches
                pressLocation = touch.location
            case .ended,
                .cancelled:
                break
            }

            activeContentEventNode?.onTouchesEvent(touches)

            if touch.phase == .ended || touch.phase == .cancelled {
                resetPressTracking()
            }
        #else
            contentNode.onTouchesEvent(touches)
        #endif
    }

    override func update(_ deltaTime: TimeInterval) {
        #if IOS || VISIONOS || ANDROID
            if pressStartLocation != nil, !didPresentForCurrentPress {
                elapsedPressDuration += deltaTime
                if elapsedPressDuration >= minimumPressDuration {
                    didPresentForCurrentPress = true
                    cancelContentPress()
                    present(at: pressLocation ?? pressStartLocation ?? .zero)
                }
            }
        #endif

        super.update(deltaTime)
    }

    override func onMouseLeave() {
        activeContentEventNode?.onMouseLeave()
        resetPressTracking()
    }

    override func update(from newNode: ViewNode) {
        super.update(from: newNode)
        guard let other = newNode as? ContextMenuModifierNode<MenuItems> else {
            return
        }
        self.opensOnPrimaryAction = other.opensOnPrimaryAction
        self.keyboardSelection = other.keyboardSelection
        self.workbenchStyle = other.workbenchStyle
        self.onPresent = other.onPresent
        self.onDismiss = other.onDismiss
        self.menuItems = other.menuItems
    }

    private func trackPrimaryPress(at location: Point, phase: MouseEvent.Phase) {
        guard environment.isEnabled else {
            return
        }
        switch phase {
        case .began:
            primaryPressLocation = location
        case .changed:
            if let start = primaryPressLocation, (location - start).squaredLength > 64 {
                primaryPressLocation = nil
            }
        case .ended:
            let start = primaryPressLocation
            primaryPressLocation = nil
            if let start, (location - start).squaredLength <= 64 {
                presentBelowField()
            }
        case .cancelled:
            primaryPressLocation = nil
        }
    }

    private func presentBelowField() {
        let rect = visualAbsoluteFrame()
        let anchor = Point(rect.minX, rect.maxY)
        let ownerView = owner as? UIView
        present(at: ownerView?.convert(anchor, to: ownerView?.window) ?? anchor)
    }

    private func startPressTracking(at location: Point) {
        pressStartLocation = location
        pressLocation = location
        elapsedPressDuration = 0
        didPresentForCurrentPress = false
    }

    private func resetPressTracking() {
        primaryPressLocation = nil
        pressStartLocation = nil
        pressLocation = nil
        lastPressMouseEvent = nil
        lastPressTouches = nil
        elapsedPressDuration = 0
        didPresentForCurrentPress = false
        activeContentEventNode = nil
    }

    private func cancelContentPress() {
        if let event = lastPressMouseEvent {
            activeContentEventNode?
                .onMouseEvent(
                    MouseEvent(
                        window: event.window,
                        button: .left,
                        mousePosition: pressLocation ?? event.mousePosition,
                        phase: .cancelled,
                        modifierKeys: event.modifierKeys,
                        time: event.time
                    )
                )
        }

        if let touches = lastPressTouches {
            let cancelledTouches = Set(
                touches.map { touch in
                    TouchEvent(
                        window: touch.window,
                        location: pressLocation ?? touch.location,
                        phase: .cancelled,
                        time: touch.time,
                        contactID: touch.contactID
                    )
                }
            )
            activeContentEventNode?.onTouchesEvent(cancelledTouches)
        }
    }

    private func present(at location: Point) {
        let items = menuItems().contextMenuItems
        guard !items.isEmpty, !opensOnPrimaryAction || environment.isEnabled else {
            return
        }

        onPresent?()
        ContextMenuPresentationCenter.present?(
            ContextMenuPresentation(
                sourceWindow: owner?.window,
                location: location,
                items: items.presentationItems(workbenchStyle: workbenchStyle),
                onDismiss: onDismiss,
                isSelectionMenu: keyboardSelection || workbenchStyle
            )
        )
    }
}

struct ContextMenuItemDescription {
    let title: String
    let role: ContextMenuPresentation.Item.Role?
    let action: (() -> Void)?
    let submenu: [Self]
    let isSeparator: Bool
    let isSelected: Bool
    let isEnabled: Bool
    let symbol: MenuItem.Symbol?
    let shortcutLabel: String?

    init(
        title: String,
        role: ContextMenuPresentation.Item.Role? = nil,
        action: (() -> Void)? = nil,
        submenu: [Self] = [],
        isSeparator: Bool = false,
        isSelected: Bool = false,
        isEnabled: Bool = true,
        symbol: MenuItem.Symbol? = nil,
        shortcutLabel: String? = nil
    ) {
        self.title = title
        self.role = role
        self.action = action
        self.submenu = submenu
        self.isSeparator = isSeparator
        self.isSelected = isSelected
        self.isEnabled = isEnabled
        self.symbol = symbol
        self.shortcutLabel = shortcutLabel
    }
}

@MainActor
protocol ContextMenuItemsConvertible {
    var contextMenuItems: [ContextMenuItemDescription] { get }
}

extension View {
    var contextMenuItems: [ContextMenuItemDescription] {
        (self as? ContextMenuItemsConvertible)?.contextMenuItems ?? []
    }
}

@MainActor
extension Button: ContextMenuItemsConvertible {
    var contextMenuItems: [ContextMenuItemDescription] {
        guard let title = alertTitle else {
            return []
        }

        return [
            ContextMenuItemDescription(
                title: title,
                role: role == .destructive ? .destructive : nil,
                action: action
            )
        ]
    }
}

@MainActor
extension ContextMenuOption: ContextMenuItemsConvertible {
    var contextMenuItems: [ContextMenuItemDescription] {
        [ContextMenuItemDescription(title: title, action: action, isSelected: isSelected, symbol: symbol, shortcutLabel: shortcutLabel)]
    }
}

@MainActor
extension ContextMenuSubmenu: ContextMenuItemsConvertible {
    var contextMenuItems: [ContextMenuItemDescription] {
        [
            ContextMenuItemDescription(
                title: title,
                submenu: menuItems().contextMenuItems
            )
        ]
    }
}

@MainActor
extension EmptyView: ContextMenuItemsConvertible {
    var contextMenuItems: [ContextMenuItemDescription] {
        []
    }
}

@MainActor
extension Divider: ContextMenuItemsConvertible {
    var contextMenuItems: [ContextMenuItemDescription] {
        [ContextMenuItemDescription(title: "", isSeparator: true)]
    }
}

@MainActor
extension Optional: ContextMenuItemsConvertible where Wrapped: View {
    var contextMenuItems: [ContextMenuItemDescription] {
        switch self {
        case let .some(wrapped):
            return wrapped.contextMenuItems
        case .none:
            return []
        }
    }
}

@MainActor
extension ViewTuple: ContextMenuItemsConvertible {
    var contextMenuItems: [ContextMenuItemDescription] {
        Mirror(reflecting: value).children
            .flatMap { child in
                (child.value as? ContextMenuItemsConvertible)?.contextMenuItems ?? []
            }
    }
}

@MainActor
extension _ConditionalContent: ContextMenuItemsConvertible where TrueContent: View, FalseContent: View {
    var contextMenuItems: [ContextMenuItemDescription] {
        switch storage {
        case let .trueContent(content):
            return content.contextMenuItems
        case let .falseContent(content):
            return content.contextMenuItems
        }
    }
}

@MainActor
extension ForEach: ContextMenuItemsConvertible {
    var contextMenuItems: [ContextMenuItemDescription] {
        data.flatMap { content($0).contextMenuItems }
    }
}

@MainActor
extension AnyView: ContextMenuItemsConvertible {
    var contextMenuItems: [ContextMenuItemDescription] {
        content.contextMenuItems
    }
}

extension [ContextMenuItemDescription] {
    func presentationItems(workbenchStyle: Bool = false) -> [ContextMenuPresentation.Item] {
        self.enumerated()
            .map { index, item in
                ContextMenuPresentation.Item(
                    id: index,
                    title: item.title,
                    role: item.role,
                    action: item.action,
                    submenu: item.submenu.presentationItems(workbenchStyle: workbenchStyle),
                    isSeparator: item.isSeparator,
                    isSelected: item.isSelected,
                    isEnabled: item.isEnabled,
                    symbol: item.symbol,
                shortcutLabel: item.shortcutLabel,
                workbenchStyle: workbenchStyle
                )
            }
    }
}
