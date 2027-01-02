import Math

extension UIContainerView {
    /// Collect native caption hit regions in one pass. Clipped content below
    /// the caption cannot contribute, even when a descendant has an offset.
    /// A mounted subtree whose descendants all start at or below its origin
    /// stays out of the caption during horizontal resize. Negative offsets
    /// and changes to child membership invalidate that fact up the tree.
    func windowCaptionInputRegions(height: Float, window: UIWindow) -> (regions: [Rect], maximizeButton: Rect?) {
        var regions: [Rect] = []
        var maximizeButton: Rect?

        func visit(_ node: ViewNode, parentOrigin: Point) -> Bool {
            let frame = Rect(origin: parentOrigin + node.frame.origin, size: node.frame.size)
            if frame.minY >= height && node.captionDescendantsBelowOrigin {
                return true
            }
            let intersectsCaption = frame.minY < height && frame.maxY > 0
            let scroll = node as? ScrollViewNode
            if !intersectsCaption && node.isClipping {
                return scroll != nil
            }

            // Avoid control/protocol casts for the entire scene, inspector and
            // project tree when only the 32-point caption needs hit testing.
            if intersectsCaption {
                if node.blocksWindowDrag { regions.append(frame) }
                if maximizeButton == nil, node.accessibilityIdentifier == "AdaUI.Caption.Maximize" {
                    maximizeButton = frame
                }
            }
            var childOrigin = frame.origin
            if let scroll { childOrigin -= scroll.contentOffset }
            // Navigation and presentation can expose logical children without
            // changing the physical child list. Always inspect those branches.
            var contained = !(node is NavigationStackNode || node is NavigationBarNode || node is FullScreenCoverNode)
            for child in node.uiChildren() {
                // Inspection can expose a logical child mounted elsewhere.
                // Keep that uncommon case consistent with visualAbsoluteFrame.
                let mountedHere = child.parent === node
                let origin = mountedHere ? childOrigin
                    : convert(child.visualAbsoluteFrame().origin, to: window) - child.frame.origin
                let descendantsContained = visit(child, parentOrigin: origin)
                contained = contained && mountedHere && child.frame.minY >= 0 && descendantsContained
            }
            // Scrolling can translate children above this origin, but the
            // scroll view itself always clips, even after its offset changes.
            node.captionDescendantsBelowOrigin = scroll != nil || contained
            return node.captionDescendantsBelowOrigin
        }

        _ = visit(viewTree.rootNode, parentOrigin: convert(.zero, to: window))
        return (regions, maximizeButton)
    }
}
