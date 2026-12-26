//
//  UIGraphicsContext.swift
//  AdaEngine
//
//  Created by v.prusakov on 5/16/22.
//

import AdaApp
import AdaRender
import AdaText
import AdaUtils
import Collections
import Foundation
import Math

/// An immediate mode drawing destination, and its current state.
///
/// Use a context to execute 2D drawing primitives.
///
/// ```swift
/// // Draw plain rect.
/// func draw(in context: inout UIGraphicsContext) {
///     context.drawRect(Rect(x: 0, y: 0, width: 100, height: 30), color: .red)
/// }
/// ```
///
/// ```swift
/// // Draw rect with scale and opacity
/// func draw(in context: inout UIGraphicsContext) {
///     var context = context
///     context.opacity = 0.5
///     context.scaledBy(x: 2, y: 2)
///     context.drawRect(Rect(x: 0, y: 0, width: 100, height: 30), color: .red)
/// }
/// ```
///
/// The context has access to an ``AdaUtils/EnvironmentValues`` instance called
/// ``environment`` that’s initially copied from the environment of its enclosing
/// view or entity. You can also access values stored in the environment for your
/// own purposes.
public struct UIGraphicsContext: Sendable {
    public enum PathDrawingMode: Sendable, Equatable {
        case legacy
        case fill(color: Color)
        case stroke(color: Color, style: StrokeStyle)
    }

    /// Returns current transform.
    public private(set) var transform: Transform3D = .identity
    private var clipPath: Path?

    /// The opacity of drawing operations in the context.
    ///
    /// Set this value to affect the opacity of content that you subsequently draw into the context.
    /// Changing this value has no impact on the content you previously drew into the context.
    public var opacity: Float = 1

    /// Whether descendants may reuse recorded and tessellated layer contents.
    public var allowsLayerCaching: Bool = true

    /// The environment associated with the graphics context.
    public var environment: EnvironmentValues = EnvironmentValues()

    /// Optional dirty rectangle in window coordinates.
    public var dirtyRect: Rect?

    /// Window this draw context belongs to. A nil value renders into every window camera.
    public var windowId: WindowID?

    var isWindowOverlay = false

    private(set) var commandQueue = CommandQueue()

    /// Create graphics context.
    public init() {}

    /// Appends the given transform in the context’s local coordinate space.
    /// - Parameter matrix: A transform to append to the existing transform.
    public mutating func concatenate(_ transform: Transform3D) {
        self.transform = self.transform * transform
    }

    /// Moves subsequent drawing operations in the current local coordinate space.
    /// - Parameter x: The amount to move in the horizontal direction.
    /// - Parameter y: The amount to move in the vertical direction.
    public mutating func translateBy(x: Float, y: Float) {
        guard x != 0 || y != 0 else {
            return
        }
        transform.w = transform.x * x + transform.y * y + transform.w
    }

    /// Scales subsequent drawing operations by an amount in each dimension.
    /// - Parameter x: The amount to scale in the horizontal direction.
    /// - Parameter y: The amount to scale in the vertical direction.
    public mutating func scaleBy(x: Float, y: Float) {
        if x != 1 { transform.x = transform.x * x }
        if y != 1 { transform.y = transform.y * y }
    }

    /// Rotates subsequent drawing operations by an angle.
    /// - Parameter angle: The amount to rotate.
    public mutating func rotate(by angle: Angle) {
        self.transform = self.transform * Transform3D(quat: Quat(axis: Vector3(0, 0, 1), angle: angle.radians))
    }

    /// Clear any applied transform
    public mutating func clearTransform() {
        self.transform = .identity
    }

    mutating func setTransform(_ transform: Transform3D) {
        self.transform = transform
    }

    // MARK: - Drawing

    /// Paints the area contained within the provided rectangle, using the passed color.
    public func drawRect(_ rect: Rect, color: Color) {
        self.drawRect(rect, texture: nil, color: applyOpacityIfNeeded(color))
    }

    /// Paints the area contained within the provided rectangle, using the passed color and texture.
    public func drawRect(_ rect: Rect, texture: Texture2D? = nil, color: Color) {
        let transform = rect.quadTransform(in: self.transform)
        self.commandQueue.push(.drawQuad(transform: transform, texture: texture, color: applyOpacityIfNeeded(color)))
    }

    /// Paints the provided rectangle using a reflected UI shader material.
    public func drawShaderEffect(_ rect: Rect, material: Material) {
        let transform = rect.quadTransform(in: self.transform)
        self.commandQueue.push(.drawShaderEffect(transform: transform, material: material))
    }

    /// Paints the area of the ellipse that fits inside the provided rectangle, using the fill color in the current graphics state.
    public func drawEllipse(
        in rect: Rect,
        color: Color,
        thickness: Float = 1
    ) {
        let transform = rect.quadTransform(in: self.transform)
        self.commandQueue.push(
            .drawCircle(
                transform: transform,
                thickness: thickness,
                fade: 0.005,
                color: applyOpacityIfNeeded(color)
            )
        )
    }

    /// Paints the area contained within the provided rectangle, using the passed linear gradient.
    func drawLinearGradient(_ gradient: ResolvedLinearGradient, in rect: Rect) {
        let transform = rect.quadTransform(in: self.transform)
        self.commandQueue.push(
            .drawLinearGradient(
                transform: transform,
                startPoint: gradient.startPoint,
                endPoint: gradient.endPoint,
                stops: gradient.applyingOpacity(self.opacity).stops
            )
        )
    }

    /// Draws line into the graphics context.
    public func drawLine(start: Vector2, end: Vector2, lineWidth: Float, color: Color) {
        let start = (transform * Vector4(start.x, start.y, 0, 1))
        let end = (transform * Vector4(end.x, end.y, 0, 1))
        self.commandQueue.push(
            .drawLine(
                start: start.xyz,
                end: end.xyz,
                lineWidth: lineWidth,
                color: applyOpacityIfNeeded(color)
            )
        )
    }

    // MARK: - Text Drawing

    /// Draws text into the graphics context.
    public func drawText(in rect: Rect, from textLayout: TextLayoutManager) {
        let transform = rect.quadTransform(in: self.transform)
        self.commandQueue.push(
            .drawText(
                textLayout: textLayout,
                transform: transform,
                opacity: self.opacity
            )
        )
    }

    /// Draws attributed text into the graphics context.
    public func drawText(_ text: AttributedText, in rect: Rect) {
        let layout = TextLayoutManager()
        layout.setTextContainer(TextContainer(text: text))
        layout.fitToSize(rect.size)
        let transform = rect.quadTransform(in: self.transform)
        self.commandQueue.push(.drawText(textLayout: layout, transform: transform, opacity: self.opacity))
    }

    /// Draws path into the graphics context.
    public func draw(_ path: Path) {
        self.commandQueue.push(.drawPath(path, transform: self.transform, .legacy))
    }

    /// Fills a path with the provided color.
    public func fill(_ path: Path, with color: Color) {
        self.commandQueue.push(
            .drawPath(
                path,
                transform: self.transform,
                .fill(color: applyOpacityIfNeeded(color))
            )
        )
    }

    /// Strokes a path with the provided color and style.
    public func stroke(_ path: Path, with color: Color, style: StrokeStyle) {
        self.commandQueue.push(
            .drawPath(
                path,
                transform: self.transform,
                .stroke(
                    color: applyOpacityIfNeeded(color),
                    style: style
                )
            )
        )
    }

    /// Draws text line into the graphics context.
    @inlinable
    public func draw(_ line: TextLine) {
        for run in line {
            self.draw(run)
        }
    }

    /// Draws text run into the graphics context.
    public func draw(_ run: TextRun) {
        commandQueue.pushGlyphs(run, transform: transform, opacity: opacity)
    }

    /// Draws text glyph into the graphics context.
    public func draw(_ glyph: Glyph) {
        // Use identity transform - glyph.position already contains correct pixel coordinates
        // The current context transform will be applied during tessellation
        self.commandQueue.push(.drawGlyph(glyph, transform: self.transform, opacity: self.opacity))
    }

    /// Commits draws.
    public func commitDraw() {
        self.commandQueue.push(.commit)
    }

    /// Pushes a clipping rectangle in the current coordinate space.
    public mutating func pushClipRect(_ rect: Rect) {
        let scale = max(environment.scaleFactor, 1)
        let scaledRect = Rect(
            x: rect.minX * scale,
            y: rect.minY * scale,
            width: rect.width * scale,
            height: rect.height * scale
        )
        let minX = max(0, scaledRect.minX)
        let minY = max(0, scaledRect.minY)
        let maxX = max(0, scaledRect.maxX)
        let maxY = max(0, scaledRect.maxY)
        let clipped = Rect(
            x: minX,
            y: minY,
            width: max(0, maxX - minX),
            height: max(0, maxY - minY)
        )
        commandQueue.push(.pushClipRect(clipped))
    }

    /// Pushes a local clipping rectangle after applying the current transform.
    ///
    /// - Returns: `false` when the transformed rectangle is not axis-aligned and
    ///   therefore cannot be represented by a GPU scissor rectangle.
    mutating func pushTransformedClipRect(_ rect: Rect) -> Bool {
        if transform.x.y == 0 && transform.y.x == 0 {
            // Unrotated clips are common on every panel, scroll view and
            // text field. Project just the two extrema, including mirrors.
            let left = transform.x.x * rect.minX + transform.w.x
            let right = transform.x.x * rect.maxX + transform.w.x
            let top = transform.y.y * rect.minY - transform.w.y
            let bottom = transform.y.y * rect.maxY - transform.w.y
            guard left.isFinite, right.isFinite, top.isFinite, bottom.isFinite else {
                return false
            }
            pushClipRect(Rect(x: min(left, right), y: min(top, bottom), width: abs(right - left), height: abs(bottom - top)))
            return true
        }
        let corners = [
            Vector4(rect.minX, -rect.minY, 0, 1),
            Vector4(rect.maxX, -rect.minY, 0, 1),
            Vector4(rect.maxX, -rect.maxY, 0, 1),
            Vector4(rect.minX, -rect.maxY, 0, 1),
        ]
        .map { transform * $0 }
        let horizontalEdge = corners[1] - corners[0]
        let verticalEdge = corners[3] - corners[0]
        let epsilon: Float = 0.0001
        let preservesAxes = abs(horizontalEdge.y) <= epsilon && abs(verticalEdge.x) <= epsilon
        let swapsAxes = abs(horizontalEdge.x) <= epsilon && abs(verticalEdge.y) <= epsilon
        guard preservesAxes || swapsAxes else {
            return false
        }

        let minX = corners.map(\.x).min() ?? 0
        let maxX = corners.map(\.x).max() ?? 0
        let minY = corners.map(\.y).min() ?? 0
        let maxY = corners.map(\.y).max() ?? 0
        pushClipRect(
            Rect(
                x: minX,
                y: -maxY,
                width: maxX - minX,
                height: maxY - minY
            )
        )
        return true
    }

    /// Pops the current clipping rectangle.
    public func popClipRect() {
        commandQueue.push(.popClipRect)
    }

    /// Pushes a clipping path in the current coordinate space.
    public func pushClipPath(_ path: Path) {
        commandQueue.push(.pushClipPath(path, transform: self.transform))
    }

    /// Pops the current clipping path.
    public func popClipPath() {
        commandQueue.push(.popClipPath)
    }

    /// Executes drawing with a clipping rectangle.
    public mutating func clip(to rect: Rect, draw: (inout Self) -> Void) {
        pushClipRect(rect)
        draw(&self)
        popClipRect()
    }

    /// Executes drawing with a clipping path.
    public mutating func clip(to path: Path, draw: (inout Self) -> Void) {
        pushClipPath(path)
        draw(&self)
        popClipPath()
    }

    @inlinable
    func applyOpacityIfNeeded(_ color: Color) -> Color {
        if color == .clear {
            return color
        }

        return color.opacity(color.alpha * self.opacity)
    }
}

extension Rect {
    var toTransform3D: Transform3D {
        quadTransform(in: .identity)
    }

    /// Post-multiply by the rectangle's local translation and scale. The
    /// parent's basis can include rotation, shear and perspective.
    func quadTransform(in parent: Transform3D) -> Transform3D {
        Transform3D(
            parent.x * width,
            parent.y * height,
            parent.z,
            parent.x * midX + parent.y * -midY + parent.w
        )
    }
}

extension UIGraphicsContext {
    /// Returns recorded draw commands.
    /// Use it for tesselation.
    public func getDrawCommands() -> [DrawCommand] {
        self.commandQueue.snapshot().flattened()
    }

    /// Immutable layer and text snapshots can be replayed without copying
    /// individual glyphs into the surrounding command stream.
    struct Recording: Sendable {
        private struct Insertion: Sendable {
            enum Content: Sendable {
                case layer(id: UInt64, version: UInt64, cacheable: Bool, contents: Recording)
                case text(TextRun, Transform3D, Float)
            }
            let offset: Int
            let content: Content
        }

        var commands: [DrawCommand] = []
        private var insertions: [Insertion] = []
        private var nestedCount = 0

        var hasLayers: Bool {
            insertions.contains { insertion in
                if case .layer = insertion.content {
                    return true
                }
                return false
            } || commands.contains { command in
                if case .beginLayer = command {
                    return true
                }
                return false
            }
        }

        mutating func appendLayer(id: UInt64, version: UInt64, cacheable: Bool, contents: Self) {
            insertions.append(Insertion(offset: commands.count, content: .layer(id: id, version: version, cacheable: cacheable, contents: contents)))
            nestedCount += contents.commands.count + contents.nestedCount + 2
        }

        mutating func appendRun(_ run: TextRun, transform: Transform3D, opacity: Float) {
            insertions.append(Insertion(offset: commands.count, content: .text(run, transform, opacity)))
            nestedCount += run.endIndex - run.startIndex
        }

        func replay(_ visit: (DrawCommand) -> Bool) {
            replay(visit) { run, transform, opacity in
                for glyph in run { _ = visit(.drawGlyph(glyph, transform: transform, opacity: opacity)) }
            }
        }

        /// Returning false at a layer boundary skips the cached contents.
        /// Always balance the boundary so the parent's draw state resumes.
        func replay(_ visit: (DrawCommand) -> Bool, runs: (TextRun, Transform3D, Float) -> Void) {
            var start = 0
            for insertion in insertions {
                for command in commands[start..<insertion.offset] { _ = visit(command) }
                switch insertion.content {
                case let .layer(id, version, cacheable, contents):
                    if visit(.beginLayer(id: id, version: version, cacheable: cacheable)) {
                        contents.replay(visit, runs: runs)
                    }
                    _ = visit(.endLayer(id: id))
                case let .text(run, transform, opacity):
                    runs(run, transform, opacity)
                }
                start = insertion.offset
            }
            for command in commands[start...] { _ = visit(command) }
        }

        func flattened() -> [DrawCommand] {
            guard !insertions.isEmpty else {
                return commands
            }
            var result: [DrawCommand] = []
            result.reserveCapacity(commands.count + nestedCount)
            replay { command in
                result.append(command)
                return true
            }
            return result
        }
    }

    /// Thread-safe draw command buffer used by Sendable graphics contexts.
    final class CommandQueue: @unchecked Sendable {
        private let lock = NSLock()
        private var recording = Recording()

        func push(_ command: DrawCommand) {
            lock.lock()
            defer { lock.unlock() }
            recording.commands.append(command)
        }

        func pushGlyphs(_ run: TextRun, transform: Transform3D, opacity: Float) {
            guard !run.isEmpty else {
                return
            }
            lock.lock()
            defer { lock.unlock() }
            recording.appendRun(run, transform: transform, opacity: opacity)
        }

        func push(contentsOf newCommands: [DrawCommand]) {
            lock.lock()
            defer { lock.unlock() }
            recording.commands.append(contentsOf: newCommands)
        }

        func pushLayer(id: UInt64, version: UInt64, cacheable: Bool, commands layerCommands: Recording) {
            lock.lock()
            defer { lock.unlock() }
            recording.appendLayer(id: id, version: version, cacheable: cacheable, contents: layerCommands)
        }

        func snapshot() -> Recording {
            lock.lock()
            defer { lock.unlock() }
            return recording
        }
    }

    /// The commands that Graphic Context recorded.
    public enum DrawCommand: Sendable {
        case beginLayer(id: UInt64, version: UInt64, cacheable: Bool)
        case endLayer(id: UInt64)
        case pushClipRect(Rect)
        case popClipRect
        case pushClipPath(Path, transform: Transform3D)
        case popClipPath
        case setLineWidth(Float)
        case drawLine(start: Vector3, end: Vector3, lineWidth: Float, color: Color)

        case drawQuad(transform: Transform3D, texture: Texture2D? = nil, color: Color)
        case drawShaderEffect(transform: Transform3D, material: Material)
        case drawCircle(
            transform: Transform3D,
            thickness: Float,
            fade: Float,
            color: Color
        )
        case drawLinearGradient(transform: Transform3D, startPoint: Vector2, endPoint: Vector2, stops: [Gradient.Stop])
        case drawPath(Path, transform: Transform3D, PathDrawingMode)

        case drawText(textLayout: TextLayoutManager, transform: Transform3D, opacity: Float)
        case drawGlyph(_ glyph: Glyph, transform: Transform3D, opacity: Float)
        case drawGlassRect(transform: Transform3D, halfSize: Vector2, configuration: Glass, scaleFactor: Float)
        case commit
    }
}

extension UIGraphicsContext.DrawCommand {
    static func drawQuad(position: Vector3, size: Vector2, texture: Texture2D?, color: Color) -> Self {
        let transform = Transform3D(translation: position) * Transform3D(scale: Vector3(size, 1))
        return .drawQuad(transform: transform, texture: texture, color: color)
    }

    static func drawCircle(
        position: Vector3,
        rotation: Vector3,
        radius: Float,
        thickness: Float,
        fade: Float,
        color: Color
    ) -> Self {
        let transform =
            Transform3D(translation: position)
            * Transform3D(quat: Quat(axis: [1, 0, 0], angle: rotation.x))
            * Transform3D(quat: Quat(axis: [0, 1, 0], angle: rotation.y))
            * Transform3D(quat: Quat(axis: [0, 0, 1], angle: rotation.z))
            * Transform3D(scale: Vector3(radius))

        return .drawCircle(transform: transform, thickness: thickness, fade: fade, color: color)
    }
}
