//
//  ContextMenuPlugin.swift
//  AdaEngine
//
//  Created by Codex on 29.04.2026.
//

import AdaApp
import AdaECS
import AdaInput
@_spi(AdaEngine) @_spi(Internal) import AdaUI
import AdaUtils
import Math
import Observation

public struct ContextMenuPlugin: Plugin {
    public init() {}

    public func setup(in app: AppWorlds) {
        #if !os(iOS) && !os(visionOS)
            UIPlugin.installWindowOverlayPass(in: app)
        #endif
        ContextMenuPresentationCenter.present = { presentation in
            ContextMenuPresenter.present(presentation, in: app)
        }
        ContextMenuPresentationCenter.dismissAll = {
            ContextMenuPresenter.dismissAll()
        }
        ContextMenuPresentationCenter.dismissForInteraction = { window, point in
            ContextMenuPresenter.dismissForInteraction(in: window, at: point)
        }
        ContextMenuPresentationCenter.dismissForDeactivation = { window in
            ContextMenuPresenter.dismissForDeactivation(of: window)
        }
        ContextMenuPresentationCenter.dismissForViewportChange = { window in
            ContextMenuPresenter.dismissForViewportChange(in: window)
        }
        #if !os(iOS) && !os(visionOS)
            ContextMenuPresentationCenter.handleSelectionKey = { event, window in
                ContextMenuPresenter.handleSelectionKey(event, in: window)
            }
        #endif
    }
}

@MainActor
private enum ContextMenuPresenter {
    private static var activeSession: ContextMenuSession?

    static func present(_ presentation: ContextMenuPresentation, in app: AppWorlds) {
        guard !presentation.items.isEmpty else {
            return
        }

        #if os(iOS) || os(visionOS)
            IOSContextMenuPresentationCenter.present(presentation)
        #else
            guard let window = presentation.sourceWindow ?? app.getResource(PrimaryWindow.self)?.window,
                  let frame = menuFrame(for: presentation, in: window.bounds)
            else {
                presentation.onDismiss?()
                return
            }
            dismissAll()

            let session = ContextMenuSession(
                sourceWindow: window,
                onDismiss: presentation.onDismiss,
                usesKeyboardSelection: presentation.isSelectionMenu,
                dismissesOnViewportChange: presentation.placementBounds != nil
            )
            activeSession = session
            mountMenu(items: presentation.items, frame: frame, in: session, level: 0)
        #endif
    }

    @discardableResult
    static func dismissAll() -> Bool {
        #if os(iOS) || os(visionOS)
            return IOSContextMenuPresentationCenter.dismissAll()
        #else
            guard let session = activeSession else {
                return false
            }

            activeSession = nil
            session.closeAll()
            return true
        #endif
    }

    static func dismissForInteraction(in window: UIWindow, at point: Point) {
        #if os(iOS) || os(visionOS)
            IOSContextMenuPresentationCenter.dismissForInteraction(in: window)
        #else
            guard let activeSession else {
                return
            }
            if activeSession.sourceWindow !== window || !activeSession.contains(point) {
                dismissAll()
            }
        #endif
    }

    static func dismissForViewportChange(in window: UIWindow?) {
        #if !os(iOS) && !os(visionOS)
            guard let activeSession, activeSession.dismissesOnViewportChange,
                  window == nil || activeSession.sourceWindow === window else {
                return
            }
            dismissAll()
        #endif
    }

    static func dismissForDeactivation(of window: UIWindow?) {
        #if os(iOS) || os(visionOS)
            IOSContextMenuPresentationCenter.dismissForDeactivation(of: window)
        #else
            guard let activeSession, let window, activeSession.sourceWindow === window else {
                return
            }

            dismissAll()
        #endif
    }

    static func presentSubmenu(
        items: [ContextMenuPresentation.Item],
        parentLevel: Int,
        rowOffset: Float,
        in session: ContextMenuSession
    ) {
        guard activeSession === session, !items.isEmpty, let window = session.sourceWindow,
              let parent = session.frame(at: parentLevel)
        else {
            return
        }

        let level = parentLevel + 1
        session.closeSubmenus(from: level)
        let bounds = ContextMenuMetrics.surfaceBounds(in: window.bounds)
        let size = menuSize(for: items, in: bounds)
        let right = parent.maxX - ContextMenuMetrics.submenuOverlap
        let left = parent.minX + ContextMenuMetrics.submenuOverlap
        let roomOnRight = bounds.maxX - right
        let roomOnLeft = left - bounds.minX
        let opensRight = roomOnRight >= size.width || roomOnRight >= roomOnLeft
        let anchor = Point(opensRight ? right : left - size.width, parent.minY + rowOffset)
        mountMenu(items: items, frame: clampedFrame(at: anchor, size: size, within: bounds), in: session, level: level)
    }

    static func closeSubmenus(from level: Int, in session: ContextMenuSession) {
        session.closeSubmenus(from: level)
    }

    static func performAction(_ action: (() -> Void)?, in session: ContextMenuSession) {
        guard activeSession === session else {
            return
        }
        dismissAll()
        action?()
    }

    static func handleSelectionKey(_ event: KeyEvent, in window: UIWindow?) -> Bool {
        guard event.status == .down, let session = activeSession,
              let window, session.sourceWindow === window,
              let selection = session.selection(at: session.keyboardLevel) else {
            return false
        }
        if event.keyCode == .tab {
            dismissAll()
            return false
        }
        guard event.modifiers.subtracting(.capsLock).isEmpty else {
            return false
        }
        let level = session.keyboardLevel
        let items = session.items(at: level)
        if event.keyCode == .arrowLeft, level > 0 {
            session.closeSubmenus(from: level)
            return true
        }
        let opensSubmenu = event.keyCode == .arrowRight
        if opensSubmenu || event.keyCode == .enter || event.keyCode == .space,
           selection.hasSelection, items.indices.contains(selection.index), !items[selection.index].submenu.isEmpty {
            if !event.isRepeated {
                let rowOffset = session.rowOffset(at: selection.index, in: level)
                presentSubmenu(items: items[selection.index].submenu, parentLevel: level, rowOffset: rowOffset, in: session)
            }
            return true
        }
        switch selection.handle(event.keyCode) {
        case .moved: return true
        case let .confirmed(index):
            if !event.isRepeated, items.indices.contains(index) { performAction(items[index].action, in: session) }
            return true
        case .ignored: return false
        }
    }

    private static func mountMenu(
        items: [ContextMenuPresentation.Item],
        frame: Rect,
        in session: ContextMenuSession,
        level: Int
    ) {
        guard let window = session.sourceWindow else {
            return
        }
        let container = UIContainerView(
            rootView: ContextMenuContent(items: items, size: frame.size, session: session, level: level)
        )
        container.frame = Rect(origin: .zero, size: frame.size)
        let overlay = UIWindowOverlayView(
            content: container,
            interactive: true,
            capturesBackgroundInput: true,
            closesOnWindowResize: true
        ) { [weak session] in
            guard let session, activeSession === session else {
                return
            }
            dismissAll()
        }
        overlay.onViewportScroll = { [weak session] in
            session?.closeSubmenus(from: level + 1)
        }
        overlay.autoresizingRules = []
        overlay.frame = frame
        overlay.zIndex = Int.max
        session.setMenu(overlay, items: items, at: level)
        window.addSubview(overlay)
        overlay.layoutSubviews()
    }

    private static func menuSize(
        for items: [ContextMenuPresentation.Item],
        in bounds: Rect,
        limitsHeight: Bool = false
    ) -> Size {
        let longestTitleCount = items.lazy.filter { !$0.isSeparator }.map(\.title.count).max() ?? 0
        let workbench = items.contains(where: \.workbenchStyle)
        let shortcutWidth = ContextMenuMetrics.shortcutWidth(for: items)
        let nominalWidth = ContextMenuMetrics.width(longestTitleCharacterCount: longestTitleCount)
        let width = min(bounds.width, nominalWidth + shortcutWidth + (workbench ? 24 : 0))
        let selectionHeight = workbench ? 32 * Float(ContextMenuMetrics.selectionVisibleRows) + ContextMenuMetrics.verticalPadding * 2
            : ContextMenuMetrics.selectionMaximumHeight
        let maximumHeight = limitsHeight ? min(bounds.height, selectionHeight) : bounds.height
        return Size(width: width, height: min(maximumHeight, ContextMenuMetrics.contentHeight(for: items)))
    }

    private static func menuFrame(for presentation: ContextMenuPresentation, in windowBounds: Rect) -> Rect? {
        let safeBounds = ContextMenuMetrics.surfaceBounds(in: windowBounds)
        let bounds = presentation.placementBounds.map { $0.intersection(safeBounds) } ?? safeBounds
        guard bounds.width > 0, bounds.height > 0 else {
            return nil
        }

        let size = menuSize(for: presentation.items, in: bounds, limitsHeight: presentation.isSelectionMenu)
        var location = presentation.location
        if let selection = presentation.avoidanceBounds {
            let below = selection.maxY + 4
            let above = selection.minY - size.height - 4
            if below + size.height <= bounds.maxY {
                location.y = below
            } else if above >= bounds.minY {
                location.y = above
            } else {
                return nil
            }
        }
        return clampedFrame(at: location, size: size, within: bounds)
    }

    private static func clampedFrame(at point: Point, size: Size, within bounds: Rect) -> Rect {
        Rect(
            origin: Point(
                max(bounds.minX, min(point.x, bounds.maxX - size.width)),
                max(bounds.minY, min(point.y, bounds.maxY - size.height))
            ),
            size: size
        )
    }
}

@MainActor @Observable
private final class ContextMenuSession {
    weak var sourceWindow: UIWindow?
    var keyboardLevel = 0
    private let usesKeyboardSelection: Bool
    private var selections: [Int: ContextMenuSelection] = [:]
    @ObservationIgnored private var scrollProxies: [Int: ScrollViewProxy] = [:]
    let dismissesOnViewportChange: Bool
    private var onDismiss: (() -> Void)?
    private var menusByLevel: [Int: UIWindowOverlayView] = [:]
    private var itemsByLevel: [Int: [ContextMenuPresentation.Item]] = [:]

    init(sourceWindow: UIWindow?, onDismiss: (() -> Void)?, usesKeyboardSelection: Bool, dismissesOnViewportChange: Bool) {
        self.sourceWindow = sourceWindow
        self.onDismiss = onDismiss
        self.usesKeyboardSelection = usesKeyboardSelection
        self.dismissesOnViewportChange = dismissesOnViewportChange
    }

    func setMenu(_ menu: UIWindowOverlayView, items: [ContextMenuPresentation.Item], at level: Int) {
        menusByLevel[level] = menu
        itemsByLevel[level] = items
        if usesKeyboardSelection {
            selections[level] = ContextMenuSelection(items: items)
            keyboardLevel = level
        }
    }

    func setScrollProxy(_ proxy: ScrollViewProxy, at level: Int) { scrollProxies[level] = proxy }

    func rowOffset(at index: Int, in level: Int) -> Float {
        let proxy = scrollProxies[level]
        let inset = proxy == nil ? ContextMenuMetrics.verticalPadding : min(ContextMenuMetrics.cornerRadius, (frame(at: level)?.height ?? 0) / 4)
        let offset = items(at: level).prefix(index).reduce(inset) { $0 + ContextMenuMetrics.height(for: $1) }
        return offset - (proxy?.scrollOffset().y ?? 0)
    }

    func selection(at level: Int) -> ContextMenuSelection? { selections[level] }

    func highlightedIndex(at level: Int) -> Int? {
        keyboardLevel == level ? selection(at: level)?.index : nil
    }

    func items(at level: Int) -> [ContextMenuPresentation.Item] {
        itemsByLevel[level] ?? []
    }

    func frame(at level: Int) -> Rect? {
        menusByLevel[level]?.frame
    }

    func contains(_ point: Point) -> Bool {
        menusByLevel.values.contains { $0.frame.contains(point: point) }
    }

    func closeSubmenus(from level: Int) {
        let levels = menusByLevel.keys.filter { $0 >= level }
        guard !levels.isEmpty else {
            return
        }
        for closeLevel in levels {
            menusByLevel.removeValue(forKey: closeLevel)?.removeFromParentView()
            itemsByLevel.removeValue(forKey: closeLevel)
            selections.removeValue(forKey: closeLevel)
            scrollProxies.removeValue(forKey: closeLevel)
        }
        keyboardLevel = min(keyboardLevel, max(0, level - 1))
        sourceWindow?.setNeedsLayout()
    }

    func closeAll() {
        closeSubmenus(from: 0)
        onDismiss?()
        onDismiss = nil
    }
}

@MainActor @Observable
final class ContextMenuSelection {
    enum KeyResult: Equatable {
        case moved
        case confirmed(Int)
        case ignored
    }

    private let selectableIndices: [Int]
    private(set) var index: Int
    var hasSelection: Bool { !selectableIndices.isEmpty }

    func point(at row: Int) {
        if row != index, selectableIndices.contains(row) {
            index = row
        }
    }

    init(items: [ContextMenuPresentation.Item]) {
        let selectable = items.indices.filter { items[$0].isEnabled && !items[$0].isSeparator && !items[$0].isHeading }
        selectableIndices = selectable
        index = selectable.first(where: { items[$0].isSelected }) ?? selectable.first ?? 0
    }

    func handle(_ key: KeyCode) -> KeyResult {
        switch key {
        case .arrowDown: index = selectableIndices.first(where: { $0 > index }) ?? index
        case .arrowUp: index = selectableIndices.last(where: { $0 < index }) ?? index
        case .enter, .space: return selectableIndices.isEmpty ? .moved : .confirmed(index)
        default: return .ignored
        }
        return .moved
    }
}

enum ContextMenuMetrics {
    static let cornerRadius: Float = 7
    static let shadowRadius: Float = 7
    static let shadowOffset: Float = 4
    #if os(Android)
        static let rowHeight: Float = 48
    #elseif os(iOS)
        static let rowHeight: Float = 44
    #else
        static let rowHeight: Float = 28
    #endif
    static let separatorHeight: Float = 9
    static let verticalPadding: Float = 5
    static let submenuOverlap: Float = 4
    static let minimumWidth: Float = 184
    static let maximumWidth: Float = 320
    static let horizontalPadding: Float = 10
    static let itemSpacing: Float = 8
    static let submenuIndicatorWidth: Float = 8
    static let selectionVisibleRows = 8
    static let selectionMaximumHeight = rowHeight * Float(selectionVisibleRows) + verticalPadding * 2

    static func surfaceBounds(in bounds: Rect) -> Rect {
        let shadowOutset = shadowRadius * 3 + shadowOffset + 2
        let insetX = min(shadowOutset, bounds.width / 4)
        let insetY = min(shadowOutset, bounds.height / 4)
        return Rect(x: bounds.minX + insetX, y: bounds.minY + insetY, width: bounds.width - insetX * 2, height: bounds.height - insetY * 2)
    }

    static func contentHeight(for items: [ContextMenuPresentation.Item]) -> Float {
        items.reduce(verticalPadding * 2) { $0 + height(for: $1) }
    }

    static func width(longestTitleCharacterCount: Int) -> Float {
        max(minimumWidth, min(maximumWidth, Float(longestTitleCharacterCount * 7 + 44)))
    }

    static func titleWidth(menuWidth: Float, hasSubmenu: Bool, hasSelection: Bool = false, hasSymbol: Bool = false) -> Float {
        let submenuWidth = hasSubmenu ? itemSpacing + submenuIndicatorWidth : 0
        let selectionWidth: Float = hasSelection ? 12 + itemSpacing : 0
        let symbolWidth: Float = hasSymbol ? 16 + itemSpacing : 0
        return max(0, menuWidth - horizontalPadding * 2 - submenuWidth - selectionWidth - symbolWidth)
    }

    static func shortcutWidth(for items: [ContextMenuPresentation.Item]) -> Float {
        let longestLabel = items.compactMap(\.shortcutLabel).map(\.count).max() ?? 0
        return longestLabel == 0 ? 0 : min(142, Float(longestLabel) * 7 + 8)
    }

    static func height(for item: ContextMenuPresentation.Item) -> Float {
        item.isSeparator ? separatorHeight : (item.workbenchStyle ? 32 : rowHeight)
    }
}

private struct ContextMenuContent: View {
    let items: [ContextMenuPresentation.Item]
    let size: Size
    let session: ContextMenuSession
    let level: Int

    var body: some View {
        Group {
            if ContextMenuMetrics.contentHeight(for: items) > size.height {
                ScrollViewReader { proxy in
                    ScrollView(.vertical, showsIndicators: true) { menuRows(scrollProxy: proxy) }
                        .frame(height: size.height - scrollViewportInset * 2)
                        .onAppear {
                            session.setScrollProxy(proxy, at: level)
                            if let index = session.highlightedIndex(at: level) {
                                proxy.scrollTo(index, anchor: .center)
                            }
                        }
                        .onChange(of: session.highlightedIndex(at: level)) { _, index in
                            if let index { proxy.scrollTo(index, anchor: .center) }
                        }
                }
                .padding(.vertical, scrollViewportInset)
            } else {
                menuRows()
                    .padding(.vertical, ContextMenuMetrics.verticalPadding)
            }
        }
        .frame(width: menuWidth, height: size.height)
        .background(RoundedRectangleShape(cornerRadius: ContextMenuMetrics.cornerRadius).fill(backgroundColor))
        .overlay {
            RoundedRectangleShape(cornerRadius: ContextMenuMetrics.cornerRadius - 0.5)
                .stroke(borderColor, lineWidth: 1)
                .padding(.all, 0.5)
                .allowsHitTesting(false)
        }
        .shadow(
            color: .black.opacity(0.7),
            radius: ContextMenuMetrics.shadowRadius,
            y: ContextMenuMetrics.shadowOffset,
            shape: .roundedRectangle(cornerRadius: ContextMenuMetrics.cornerRadius)
        )
    }

    private func menuRows(scrollProxy: ScrollViewProxy? = nil) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(0..<items.count) { index in
                menuRow(for: items[index], at: index, scrollProxy: scrollProxy)
                    .id(index)
            }
        }
    }

    @ViewBuilder
    private func menuRow(for item: ContextMenuPresentation.Item, at index: Int, scrollProxy: ScrollViewProxy?) -> some View {
        let rowHeight = ContextMenuMetrics.height(for: item)
        let shortcutWidth = min(ContextMenuMetrics.shortcutWidth(for: items), menuWidth * 0.4)
        if item.isSeparator {
            RectangleShape()
                .fill(borderColor)
                .frame(width: max(0, menuWidth - 16), height: 1)
                .padding(.horizontal, 8)
                .frame(width: menuWidth, height: ContextMenuMetrics.separatorHeight)
        } else if item.isHeading {
            Text(item.title)
                .font(.system(size: 11))
                .foregroundColor(primaryTextColor.opacity(0.7))
                .lineLimit(1)
                .padding(.horizontal, ContextMenuMetrics.horizontalPadding)
                .frame(width: menuWidth, height: rowHeight, alignment: .leading)
        } else {
            let hasSelection = items.contains(where: \.isSelected)
            let hasSymbol = items.contains { $0.symbol != nil }
            Button(action: {
                guard item.isEnabled else {
                    return
                }
                if item.submenu.isEmpty {
                    ContextMenuPresenter.performAction(item.action, in: session)
                } else {
                    presentSubmenu(for: item, at: index, scrollProxy: scrollProxy)
                }
            }, label: {
                HStack(spacing: ContextMenuMetrics.itemSpacing) {
                    if hasSelection {
                        ContextMenuCheckmark()
                            .stroke(primaryTextColor, lineWidth: 1.8)
                            .frame(width: 12, height: 12)
                            .opacity(item.isSelected ? 1 : 0)
                            .accessibilityIdentifier("AdaUI.ContextMenu.Checkmark.\(item.id)")
                    }
                    if hasSymbol {
                        if let symbol = item.symbol {
                            Text(symbol.glyph).font(symbol.font).foregroundColor(primaryTextColor).frame(width: 16)
                        } else {
                            Spacer(minLength: 0).frame(width: 16)
                        }
                    }
                    menuTitle(for: item)
                        .font(item.textFont ?? .system(size: item.workbenchStyle ? 14 : 12))
                        .foregroundColor(item.role == .destructive ? destructiveTextColor : primaryTextColor)
                        .frame(
                            width: ContextMenuMetrics.titleWidth(
                                menuWidth: menuWidth - (shortcutWidth > 0 ? shortcutWidth + ContextMenuMetrics.itemSpacing : 0),
                                hasSubmenu: !item.submenu.isEmpty,
                                hasSelection: hasSelection,
                                hasSymbol: hasSymbol
                            ),
                            height: rowHeight,
                            alignment: .leading
                        )
                    if shortcutWidth > 0 {
                        Text(item.shortcutLabel ?? "")
                            .font(.system(size: item.workbenchStyle ? 13 : 12))
                            .foregroundColor(primaryTextColor.opacity(0.82))
                            .lineLimit(1)
                            .frame(width: shortcutWidth, alignment: .trailing)
                    }
                    if !item.submenu.isEmpty {
                        Text(">")
                            .font(.system(size: 12))
                            .foregroundColor(primaryTextColor.opacity(0.74))
                            .frame(width: ContextMenuMetrics.submenuIndicatorWidth, height: rowHeight)
                    }
                }
                .padding(.horizontal, ContextMenuMetrics.horizontalPadding)
                .frame(width: menuWidth, height: rowHeight)
            })
            .buttonStyle(ContextMenuButtonStyle(role: item.role, keyboardHighlighted: item.isEnabled && session.highlightedIndex(at: level) == index))
            .disabled(!item.isEnabled)
            .opacity(item.isEnabled ? 1 : 0.46)
            .onHover { isHovered in
                guard isHovered, item.isEnabled else {
                    return
                }

                if item.submenu.isEmpty {
                    session.selection(at: level)?.point(at: index)
                    ContextMenuPresenter.closeSubmenus(from: level + 1, in: session)
                } else {
                    presentSubmenu(for: item, at: index, scrollProxy: scrollProxy)
                }
            }
        }
    }

    @ViewBuilder
    private func menuTitle(for item: ContextMenuPresentation.Item) -> some View {
        if let range = item.highlightedText, range.lowerBound >= 0, range.upperBound <= item.title.count {
            let start = item.title.index(item.title.startIndex, offsetBy: range.lowerBound)
            let end = item.title.index(start, offsetBy: range.count)
            HStack(spacing: 0) {
                Text(String(item.title[..<start])).lineLimit(1)
                Text(String(item.title[start..<end])).lineLimit(1)
                    .background(primaryTextColor.opacity(0.15))
                Text(String(item.title[end...])).lineLimit(1)
            }
        } else {
            Text(item.title).lineLimit(1)
        }
    }

    private func presentSubmenu(for item: ContextMenuPresentation.Item, at index: Int, scrollProxy: ScrollViewProxy?) {
        session.selection(at: level)?.point(at: index)
        let rowInset = scrollProxy == nil ? ContextMenuMetrics.verticalPadding : scrollViewportInset
        let rowOffset = items.prefix(index).reduce(rowInset) { $0 + ContextMenuMetrics.height(for: $1) }
        ContextMenuPresenter.presentSubmenu(
            items: item.submenu,
            parentLevel: level,
            rowOffset: rowOffset - (scrollProxy?.scrollOffset().y ?? 0),
            in: session
        )
    }

    private var menuWidth: Float { size.width }
    private var scrollViewportInset: Float { min(ContextMenuMetrics.cornerRadius, size.height / 4) }
}

struct ContextMenuCheckmark: Shape {
    typealias AnimatableData = EmptyAnimatableData

    func path(in rect: Rect) -> Path {
        Path { path in
            path.move(to: Point(rect.minX + rect.width * 0.1, rect.minY + rect.height * 0.5))
            path.addLine(to: Point(rect.minX + rect.width * 0.4, rect.minY + rect.height * 0.8))
            path.addLine(to: Point(rect.minX + rect.width * 0.9, rect.minY + rect.height * 0.2))
        }
    }
}

private struct ContextMenuButtonStyle: ButtonStyle {
    let role: ContextMenuPresentation.Item.Role?
    let keyboardHighlighted: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(
                RoundedRectangleShape(cornerRadius: 5)
                    .fill(
                        configuration.isHighlighted || keyboardHighlighted ? highlightColor : Color.clear
                    )
            )
    }
}

private let backgroundColor = Color(red: 24 / 255, green: 25 / 255, blue: 29 / 255, alpha: 1)
private let borderColor = Color(red: 66 / 255, green: 70 / 255, blue: 78 / 255, alpha: 1)
private let highlightColor = Color(red: 39 / 255, green: 41 / 255, blue: 46 / 255, alpha: 1)
private let primaryTextColor = Color(red: 223 / 255, green: 225 / 255, blue: 229 / 255, alpha: 1)
private let destructiveTextColor = Color(red: 1.0, green: 0.36, blue: 0.36, alpha: 1)
