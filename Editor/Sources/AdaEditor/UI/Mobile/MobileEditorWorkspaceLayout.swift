@_spi(AdaEngine) import AdaEngine

/// Panes in local coordinates after the host has reserved the navigation bar and tab rail.
struct MobileEditorWorkspaceLayout {
    let viewport: Rect
    let controls: Rect
    let isExpanded: Bool
    let stacked: Bool

    init(
        size: Size,
        horizontalSizeClass: UserInterfaceSizeClass?,
        division: ViewReservedRegion?,
        hinge: DeviceHinge?,
        editing: Bool,
        properties: Bool,
        keyboard: Float = 0
    ) {
        let split = AdaptiveSplitFrames(
            size: size,
            horizontalSizeClass: division?.isActive == true ? .regular : horizontalSizeClass,
            division: division,
            hinge: hinge
        )
        let verticallyDivided = split.isExpanded && split.primary.maxY <= split.secondary.minY
        let usable = verticallyDivided
            ? min(split.primary.height, split.secondary.height) >= 160
            : min(split.primary.width, split.secondary.width) >= 248
        let landscape = size.width >= 624 && size.width > size.height + keyboard
        stacked = verticallyDivided && usable
        isExpanded = (split.isExpanded && usable) || landscape
        if stacked {
            viewport = split.secondary
            controls = split.primary
        } else if split.isExpanded && usable {
            viewport = split.primary
            controls = split.secondary
        } else if landscape {
            let width = min(352, max(276, size.width * 0.38))
            viewport = Rect(x: 0, y: 0, width: size.width - width - 12, height: size.height)
            controls = Rect(x: size.width - width, y: 0, width: width, height: size.height)
        } else if editing {
            let target: Float = properties ? 348 : 260
            let panelHeight = min(target, max(0, size.height - max(0, min(164, size.height * 0.38))))
            viewport = Rect(x: 0, y: 0, width: size.width, height: size.height - panelHeight)
            controls = Rect(x: 0, y: viewport.height, width: size.width, height: panelHeight)
        } else {
            viewport = .zero
            controls = Rect(origin: .zero, size: size)
        }
    }
}
