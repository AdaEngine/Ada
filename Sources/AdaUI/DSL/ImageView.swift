//
//  ImageView.swift
//  AdaEngine
//
//  Created by Vladislav Prusakov on 24.06.2024.
//

import AdaAssets
@_spi(Internal) import AdaRender
import AdaUtils
import Foundation
import Math

/// The render mode of the image view.
public enum ImageRenderMode: Codable, Sendable {
    /// The original render mode.
    case original
    /// The template render mode.
    case template
}

extension Image: View, ViewNodeBuilder {
    public typealias Body = Never
    public var body: Never { fatalError("Unreachable code") }

    func buildViewNode(in context: BuildContext) -> ViewNode {
        ImageViewNode(
            image: self,
            isResizable: self.options[Keys.resizable.rawValue] as? Bool ?? false,
            renderMode: self.options[Keys.renderMode.rawValue] as? ImageRenderMode ?? .original,
            tintColor: context.environment.foregroundColor,
            capInsets: self.options[Keys.capInsets.rawValue] as? ImageCapInsets,
            content: self
        )
    }
}

extension Image {
    private enum Keys: String {
        case capInsets
        case resizable
        case renderMode
    }

    /// Make the image resizable.
    ///
    /// - Returns: The image view.
    public func resizable() -> Image {
        var newValue = self
        newValue.options[Keys.resizable.rawValue] = true
        return newValue
    }

    /// Stretches the center and edges while preserving corners in source-pixel units.
    /// If the destination is smaller than the corners, opposing corners shrink proportionally.
    public func resizable(capInsets: ImageCapInsets) -> Image {
        var image = resizable()
        image.options[Keys.capInsets.rawValue] = capInsets
        return image
    }

    /// Set the render mode.
    ///
    /// - Parameter mode: The render mode.
    /// - Returns: The image view.
    public func renderMode(_ mode: ImageRenderMode) -> Image {
        var newValue = self
        newValue.options[Keys.renderMode.rawValue] = mode
        return newValue
    }
}

final class ImageViewNode: ViewNode {
    // Reconciliation constructs temporary nodes. Delay the upload until a
    // texture is actually needed and keep the live node's existing backing.
    private final class Backing {
        let image: Image
        let capInsets: ImageCapInsets?
        lazy var prepared = PreparedImage(image: image, capInsets: capInsets)

        init(image: Image, capInsets: ImageCapInsets?) {
            self.image = image
            self.capInsets = capInsets
        }

        func matches(_ other: Backing) -> Bool {
            // Imported textures may supply different mip levels for equal base pixels.
            capInsets == other.capInsets && image.importedTextureData == nil && other.image.importedTextureData == nil
                && image.assetMetaInfo?.assetId == other.image.assetMetaInfo?.assetId
                && image.width == other.image.width && image.height == other.image.height
                && image.format == other.image.format && image.samplerDescription == other.image.samplerDescription
                && image.data == other.image.data
        }
    }

    private struct PreparedImage {
        let texture: Texture2D
        let slices: [(column: Int, row: Int, texture: Texture2D)]
        let sliceGrid: ImageSliceGrid?

        init(image: Image, capInsets: ImageCapInsets?) {
            guard let capInsets, capInsets != .init(0) else {
                texture = Texture2D(image: image)
                sliceGrid = nil
                slices = []
                return
            }
            let atlas = TextureAtlas(from: image, size: SizeInt(width: image.width, height: image.height))
            let grid = ImageSliceGrid(width: image.width, height: image.height, insets: capInsets)
            texture = atlas
            sliceGrid = grid
            slices = (0..<3).flatMap { row in
                (0..<3).compactMap { column in
                    atlas.textureSlice(in: grid.sourceRect(column: column, row: row)).map { (column, row, $0 as Texture2D) }
                }
            }
        }
    }

    private var backing: Backing
    var texture: Texture2D { backing.prepared.texture }
    /// A Boolean value indicating whether the image view is resizable.
    private(set) var isResizable: Bool
    /// The render mode.
    private(set) var renderMode: ImageRenderMode
    /// The tint color.
    private(set) var tintColor: Color?

    init<Content: View>(
        image: Image,
        isResizable: Bool,
        renderMode: ImageRenderMode,
        tintColor: Color?,
        capInsets: ImageCapInsets? = nil,
        content: Content
    ) {
        backing = Backing(image: image, capInsets: capInsets)
        self.tintColor = tintColor
        self.renderMode = renderMode
        self.isResizable = isResizable
        super.init(content: content)
    }

    override func update(from newNode: ViewNode) {
        guard let otherNode = newNode as? ImageViewNode else {
            super.update(from: newNode)
            return
        }

        super.update(from: otherNode)
        if !backing.matches(otherNode.backing) {
            backing = otherNode.backing
        }
        isResizable = otherNode.isResizable
        renderMode = otherNode.renderMode
        tintColor = otherNode.tintColor
        markNeedsLayout()
        invalidateNearestLayer()
        owner?.containerView?.setNeedsDisplay(in: visualAbsoluteFrame())
    }

    override func sizeThatFits(_ proposal: ProposedViewSize) -> Size {
        if isResizable {
            return proposal.replacingUnspecifiedDimensions(by: Size(width: Float(texture.width), height: Float(texture.height)))
        }

        return proposal.replacingUnspecifiedDimensions()
    }

    override func draw(with context: UIGraphicsContext) {
        let tintColor = renderMode == .original ? .white : tintColor ?? .white
        if let grid = backing.prepared.sliceGrid {
            for slice in backing.prepared.slices {
                let rect = grid.destinationRect(column: slice.column, row: slice.row, frame: frame)
                if rect.size.width > 0, rect.size.height > 0 {
                    context.drawRect(rect, texture: slice.texture, color: tintColor)
                }
            }
        } else {
            context.drawRect(self.frame, texture: self.texture, color: tintColor)
        }
        super.draw(with: context)
    }
}
