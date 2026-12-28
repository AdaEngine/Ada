@_spi(AdaEngine) import AdaEngine
import Foundation
import Observation

@MainActor
@Observable
final class EditorPlayInspectionModel {
    struct Item: Hashable, Identifiable {
        let id: Entity.ID
        let name: String
    }

    struct ComponentValue: Equatable, Codable, Sendable {
        let name: String
        let value: String
        let transform: TransformValues?
    }

    struct TransformValues: Equatable, Codable, Sendable {
        let position: [String]
        let rotation: [String]
        let scale: [String]

        init(_ value: Transform) {
            // JSON also carries snapshots from worlds with nonfinite simulation values.
            position = [String(value.position.x), String(value.position.y), String(value.position.z)]
            rotation = [String(value.rotation.x), String(value.rotation.y), String(value.rotation.z), String(value.rotation.w)]
            scale = [String(value.scale.x), String(value.scale.y), String(value.scale.z)]
        }

        var summary: String {
            "Position: \(position.joined(separator: ", "))"
                + " · Rotation: \(rotation.joined(separator: ", "))"
                + " · Scale: \(scale.joined(separator: ", "))"
        }
    }

    struct Snapshot: Equatable, Codable, Sendable {
        let id: Entity.ID
        let name: String
        let components: [ComponentValue]
    }

    private(set) var items: [Item] = []
    private(set) var selectedID: Entity.ID?
    private(set) var selection: Snapshot?

    @ObservationIgnored private weak var world: World?
    @ObservationIgnored private var lastRefresh = 0.0
    @ObservationIgnored private var previousInventory: [Item] = []

    func select(_ id: Entity.ID?) {
        selectedID = id
        refresh(force: true)
    }

    func attach(_ world: World) {
        self.world = world
        refresh(force: true)
    }

    func reset() {
        world = nil
        items = []
        selectedID = nil
        selection = nil
        lastRefresh = 0
        previousInventory = []
    }

    func refresh(force: Bool = false) {
        guard let world else {
            return
        }
        let now = ProcessInfo.processInfo.systemUptime
        guard force || now - lastRefresh >= 0.2 else {
            return
        }
        lastRefresh = now

        var currentItems: [Item] = []
        for entity in world.getEntities() where entity.name != "SceneView_Camera" {
            currentItems.append(Item(id: entity.id, name: entity.name))
        }
        if currentItems != previousInventory {
            previousInventory = currentItems
            let sorted = sortedInventory(currentItems)
            if items != sorted { items = sorted }
        }

        guard let selectedID, let item = items.first(where: { $0.id == selectedID }) else {
            if selectedID != nil { self.selectedID = nil }
            if selection != nil { selection = nil }
            return
        }
        var components: [ComponentValue] = []
        for entry in world.getComponents(for: selectedID) {
            let name = entry.typeName.split(separator: ".").last.map(String.init) ?? entry.typeName
            let transform = (entry.component as? Transform).map(TransformValues.init)
            components.append(ComponentValue(
                name: name,
                value: transform?.summary ?? Self.summary(of: entry.component, typeName: entry.typeName),
                transform: transform
            ))
        }
        components.sort { $0.name < $1.name }
        let snapshot = Snapshot(id: item.id, name: item.name, components: components)
        if selection != snapshot { selection = snapshot }
    }

    // Adding or removing one actor during play should not repeat thousands of
    // localized comparisons on the main thread. Keep survivors in display order.
    private func sortedInventory(_ current: [Item]) -> [Item] {
        func precedes(_ lhs: Item, _ rhs: Item) -> Bool {
            let comparison = lhs.name.localizedStandardCompare(rhs.name)
            return comparison == .orderedSame ? lhs.id < rhs.id : comparison == .orderedAscending
        }

        guard !items.isEmpty else {
            return current.sorted(by: precedes)
        }
        var added = Set(current)
        var result = items.filter { added.remove($0) != nil }
        // Use the normal bulk sort for scene replacement to avoid quadratic array moves.
        guard added.count <= 16 else {
            return current.sorted(by: precedes)
        }
        for item in added {
            var low = 0
            var high = result.count
            while low < high {
                let middle = low + (high - low) / 2
                if precedes(result[middle], item) {
                    low = middle + 1
                } else {
                    high = middle
                }
            }
            result.insert(item, at: low)
        }
        return result
    }

    static func summary(of component: any Component, typeName: String) -> String {
        if let transform = component as? Transform {
            return TransformValues(transform).summary
        }
        if let tileMap = component as? TileMapComponent {
            return "Layers: \(tileMap.tileMap.layers.count) · Tile size: \(tileMap.tileDisplaySize.width) × \(tileMap.tileDisplaySize.height)"
        }
        if let descriptor = ComponentReflectionRegistry.descriptor(named: typeName) {
            let payload = descriptor.readPayload(from: component)
            let fields = descriptor.fields.prefix(6).map { field in
                "\(field.label): \(Self.reflectedValue(payload[field.key] ?? .null))"
            }
            if !fields.isEmpty {
                return fields.joined(separator: " · ")
            }
        }
        let value = String(describing: component)
        return value.count > 160 ? String(value.prefix(159)) + "…" : value
    }

    static func reflectedValue(_ value: ReflectedFieldValue) -> String {
        switch value {
        case .null: "—"
        case let .bool(value): value ? "true" : "false"
        case let .int(value): String(value)
        case let .double(value): String(value)
        case let .string(value): value
        case let .array(values): values.prefix(4).map(reflectedValue).joined(separator: ", ")
        case let .object(values): values.sorted { $0.key < $1.key }.prefix(4).map { "\($0.key): \(reflectedValue($0.value))" }.joined(separator: ", ")
        }
    }
}
