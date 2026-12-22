import AdaECS
import AdaSpatial
import AdaUI

/// A host-independent declaration. AdaEngineEmbeddable registers it with visionOS.
@MainActor
public protocol ImmersiveScene {
    var space: ImmersiveSpace { get }
}

@MainActor
public struct ImmersiveSpace: ImmersiveScene {
    public enum Style { case mixed, full }
    public let id: String
    package var style: Style = .full
    package let makeView: @MainActor () -> SpatialView
    public var space: Self { self }

    public init(id: String, content: @escaping @MainActor () -> SpatialView) {
        self.id = id
        makeView = content
    }

    public func immersionStyle(_ style: Style) -> Self {
        var result = self
        result.style = style
        return result
    }
}

public struct SpatialViewContent {
    public let world: World
}

/// Setup runs once in a new world. Update and attachments are observed at frame boundaries.
@MainActor
public struct SpatialView {
    let make: @MainActor (SpatialViewContent) async throws -> Void
    let update: @MainActor (SpatialViewContent) -> Void
    let attachments: @MainActor () -> [Attachment]
    var targets: @MainActor () -> [Entity] = { [] }
    var drag: @MainActor (SpatialDragEvent) -> Void = { _ in }
    var frame: @MainActor (SpatialViewContent, Float) -> Void = { _, _ in }
    var disappear: @MainActor () -> Void = {}

    public init(
        _ make: @escaping @MainActor (SpatialViewContent) async throws -> Void,
        update: @escaping @MainActor (SpatialViewContent) -> Void = { _ in },
        @AttachmentBuilder attachments: @escaping @MainActor () -> [Attachment] = { [] }
    ) {
        self.make = make
        self.update = update
        self.attachments = attachments
    }

    /// The handler takes over motion for these entities. Resolve the list after setup.
    public func onSpatialDrag(
        target: @autoclosure @escaping @MainActor () -> [Entity],
        perform: @escaping @MainActor (SpatialDragEvent) -> Void
    ) -> Self {
        var result = self
        result.targets = target
        result.drag = perform
        return result
    }

    public func onFrame(_ action: @escaping @MainActor (SpatialViewContent, Float) -> Void) -> Self {
        var result = self
        result.frame = action
        return result
    }

    public func onDisappear(_ action: @escaping @MainActor () -> Void) -> Self {
        var result = self
        result.disappear = action
        return result
    }
}
