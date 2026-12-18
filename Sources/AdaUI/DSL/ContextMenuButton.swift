import AdaText
import Math

/// A heading or an actionable row in a button's menu.
public struct ContextMenuCommand {
    let presentation: ContextMenuPresentation.Item

    public init(
        title: String,
        isHeading: Bool = false,
        font: Font? = nil,
        highlightedText: Range<Int>? = nil,
        isSelected: Bool = false,
        symbol: MenuItem.Symbol? = nil,
        shortcutLabel: String? = nil,
        submenu: [Self] = [],
        isEnabled: Bool = true,
        action: (() -> Void)? = nil
    ) {
        presentation = .init(
            id: 0,
            title: title,
            action: action,
            submenu: Self.items(from: submenu),
            isSelected: isSelected,
            isHeading: isHeading,
            textFont: font,
            highlightedText: highlightedText,
            isEnabled: isEnabled,
            symbol: symbol,
            shortcutLabel: shortcutLabel
        )
    }

    static func items(from commands: [Self], workbenchStyle: Bool = false) -> [ContextMenuPresentation.Item] {
        styledItems(commands.map(\.presentation), workbenchStyle: workbenchStyle)
    }

    private static func styledItems(_ items: [ContextMenuPresentation.Item], workbenchStyle: Bool) -> [ContextMenuPresentation.Item] {
        items.enumerated().map { index, item in
            .init(
                id: index,
                title: item.title,
                action: item.action,
                submenu: styledItems(item.submenu, workbenchStyle: workbenchStyle),
                isSelected: item.isSelected,
                isHeading: item.isHeading,
                textFont: item.textFont,
                highlightedText: item.highlightedText,
                isEnabled: item.isEnabled,
                symbol: item.symbol,
                shortcutLabel: item.shortcutLabel,
                workbenchStyle: workbenchStyle
            )
        }
    }
}

/// Displays a menu of commands from an ordinary focusable Button.
public struct ContextMenuButton<Label: View>: View, ViewNodeBuilder {
    public typealias Body = Never
    public var body: Never { fatalError("Unreachable code") }

    private let items: [ContextMenuPresentation.Item]
    private let label: Label

    public init(items: [ContextMenuCommand], workbenchStyle: Bool = false, @ViewBuilder label: () -> Label) {
        self.items = ContextMenuCommand.items(from: items, workbenchStyle: workbenchStyle)
        self.label = label()
    }

    func buildViewNode(in context: BuildContext) -> ViewNode {
        let controller = CommandMenuController(items: items)
        let button = Button(action: controller.present) { label }
        let node = CommandMenuAnchor(content: self, child: context.makeNode(from: button), controller: controller)
        controller.node = node
        return node
    }
}

@MainActor
private final class CommandMenuController {
    weak var node: ViewNode?
    let items: [ContextMenuPresentation.Item]

    init(items: [ContextMenuPresentation.Item]) {
        self.items = items
    }

    func present() {
        guard let node, !items.isEmpty, let presenter = ContextMenuPresentationCenter.present else {
            return
        }
        let frame = node.visualAbsoluteFrame()
        let position = Point(frame.minX, frame.maxY + 4)
        let view = node.owner as? UIView
        presenter(.init(
            sourceWindow: node.owner?.window,
            location: view?.convert(position, to: node.owner?.window) ?? position,
            items: items,
            isSelectionMenu: true
        ))
    }
}

private final class CommandMenuAnchor: ViewModifierNode {
    private var controller: CommandMenuController

    init(content: some View, child: ViewNode, controller: CommandMenuController) {
        self.controller = controller
        super.init(contentNode: child, content: content)
    }

    override func update(from newNode: ViewNode) {
        guard let other = newNode as? CommandMenuAnchor else {
            return
        }
        super.update(from: other)
        controller = other.controller
        controller.node = self
    }
}
