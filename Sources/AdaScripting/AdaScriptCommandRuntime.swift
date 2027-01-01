import AdaScriptCompilerCore
import Foundation
import Gravity

/// Runs a saved CLI command in a fresh, bounded Studio scripting runtime.
@MainActor
public enum AdaScriptCommandRuntime {
    public struct Outcome: Sendable {
        public let result: Data?
        public let entities: [AdaScriptToolEntity]
    }

    /// The editor owns the scene. The script only receives a snapshot and can stage entity creation.
    public static func run(
        _ command: AdaScriptCommandSchema,
        sources: [AdaScriptSource],
        inputs: [AdaScriptSchemaField.Value],
        scene: AdaScriptToolScene?,
        studioVersion: AdaScriptVersion? = nil
    ) throws -> Outcome {
        guard inputs.count == command.arguments.count, inputs.count < Int(UInt16.max),
              !command.usesScene || scene != nil else {
            throw AdaScriptError.invalidManifest("Command '\(command.group) \(command.name)' needs its declared inputs and scene context.")
        }
        let context = AdaScriptBuildContext.studio(version: studioVersion)
        let sources = try AdaScriptConditionalCompilation(sources: sources, context: context).sources
        let module = try GravityScriptModuleResolver.resolve(sources, entryPath: command.sourcePath, context: context)
        for source in sources {
            try AdaScriptCommunityLowerer.validate(source: AdaScriptTypeAnnotationLowerer.lower(source: source.source))
        }
        let sourcesByPath = try module.sourcesByPath.mapValues {
            ResolvedGravityScriptModule.Source(fileID: $0.fileID, source: try AdaScriptCommunityLowerer.instrument(source: $0.source))
        }
        let delegate = AnnotatedGravityRuntimeDelegate(module: module, sourcesByPath: sourcesByPath)
        let bridge = AdaScriptToolBridge.make(permissions: [.documentRead, .documentWrite], apiVersion: 1)
        return try AdaScriptRuntimeCoordinator.lock.withLock {
            let vm = GravityVirtualMachine(settings: .init(), delegate: delegate)
            bridge.virtualMachine = vm
            try AdaScriptIdentifiers.bind(to: vm)
            let budget = try AdaScriptCommunityBudget.install(in: vm, policy: .init(maximumCheckpoints: 20_000, maximumCallbackSeconds: 0.05))
            try vm.bindClass(with: AdaScriptToolBridge.self)
            let prelude = try AdaScriptCommunityLowerer.instrument(source: AdaScriptStandardLibrary.communitySource + contextSource)
            let binary = vm.loadGravityFile(from: "extern var __adaUGCBudget;\n" + prelude + "\n" + module.entrySource)
            guard delegate.errors.isEmpty else { throw AdaScriptError.compilation(delegate.errors) }
            guard module.importDiagnostics.isEmpty else { throw AdaScriptError.compilation(module.importDiagnostics) }
            budget.reset()
            vm.load(binary)
            guard delegate.errors.isEmpty else { throw AdaScriptError.compilation(delegate.errors) }

            budget.reset()
            let arguments = try makeArguments(inputs, scene: command.usesScene ? scene : nil, bridge: bridge, in: vm)
            budget.reset()
            let function = vm.getValue(forKey: command.function)
            guard function.isClosure, let value = function.callConstructor(with: arguments), delegate.errors.isEmpty else {
                throw AdaScriptError.compilation(delegate.errors + ["Unable to run '\(command.function)'."])
            }
            if let failure = bridge.failure { throw AdaScriptError.invalidManifest(failure) }
            return Outcome(result: try encodeResult(value), entities: bridge.entities)
        }
    }

    private static func makeArguments(
        _ inputs: [AdaScriptSchemaField.Value], scene: AdaScriptToolScene?, bridge: AdaScriptToolBridge, in vm: GravityVirtualMachine
    ) throws -> [GSValue] {
        // GSValue wrappers do not root Gravity objects. Anchor all arguments in the
        // fresh VM before enabling collection and invoking the user function.
        vm.setGCEnabled(false)
        defer { vm.setGCEnabled(true) }
        var arguments: [GSValue] = []
        if let scene {
            let factory = vm.getValue(forKey: "__ada_make_command_context")
            guard let context = factory.callConstructor(with: [bridge]), !context.isNull else {
                throw AdaScriptError.invalidManifest("Unable to create the command scene context.")
            }
            bridge.scene = scene
            arguments.append(context)
        }
        arguments += try inputs.map { value in
            switch value {
            case let .bool(value): return GSValue(boolean: value, in: vm)
            case let .int(value):
                guard let value = Int(exactly: value) else {
                    throw AdaScriptError.invalidManifest("Command integer input is outside the runtime range.")
                }
                return GSValue(integer: value, in: vm)
            case let .string(value): return GSValue(string: value, in: vm)
            case .double, .vector, .color, .enumeration, .entity, .asset:
                throw AdaScriptError.invalidManifest("A command input must be a String, Int or Bool.")
            }
        }
        for (index, value) in arguments.enumerated() {
            vm.setValue(value, forKey: "__ada_command_argument_\(index)")
        }
        return arguments
    }

    private static func encodeResult(_ value: GSValue) throws -> Data? {
        guard !value.isNull, !value.isUndefined else {
            return nil
        }
        guard let json = try AdaScriptUIValueBridge.detachedJSON(value, maximumNodes: 8_192, maximumStringBytes: 262_144) else {
            throw AdaScriptError.invalidManifest("A command must return a bounded JSON-compatible value.")
        }
        return json
    }

    private static let contextSource = """

        class __AdaStudioCommandContext {
            var __host;
            func init(host) { __host = host; }
            var scenePath { get { return __host.scenePath; } };
            var sceneRevision { get { return __host.sceneRevision; } };
            var entityCount { get { return __host.entityCount; } };
            func createEntity(name, x, y) { return __host.createEntity(name, x, y); }
        }
        func __ada_make_command_context(host) { return __AdaStudioCommandContext(host); }
        """
}
