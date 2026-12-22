@_spi(Scripting) import AdaECS
import AdaScriptCompilerCore
import Foundation

/// Scene registration and decoding without allocating a Gravity VM or running project code.
@MainActor
package struct AdaScriptSceneSchema {
    private let components: [RuntimeComponentDescriptor]
    private let resources: [RuntimeResourceLayout]

    package init(sources: [AdaScriptSource]) throws {
        let schemas = try AdaScriptSchemaParser.parse(sources: sources)
        components = AdaScriptComponentRuntime.runtimeDescriptors(schemas: schemas)
        resources = AdaScriptComponentRuntime.runtimeResourceLayouts(schemas: schemas)
    }

    package func registerSceneComponents(in world: World) {
        for descriptor in components { world.registerRuntimeComponent(descriptor) }
        world.registerRuntimeResources(resources)
    }

    package func decodeSceneComponent(named name: String, data: Data) throws -> (any Component)? {
        try Self.decode(named: name, data: data, components: components)
    }

    static func decode(named name: String, data: Data, components: [RuntimeComponentDescriptor]) throws -> (any Component)? {
        guard let descriptor = components.first(where: { $0.name == name || $0.stableID == name || $0.aliases.contains(name) }) else {
            return nil
        }
        guard let fields = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw AdaScriptError.invalidManifest("Scene component must be an object: \(name)")
        }
        return try AdaScriptSceneComponentDecoder.decode(fields, as: descriptor)
    }
}
