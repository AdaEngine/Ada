import AdaScriptCompilerCore
import AdaUIDescription
import Foundation
import Gravity

/// A detached snapshot of the editor document supplied for one tool action.
public struct AdaScriptToolScene: Sendable {
    public let path: String
    public let revision: String
    public let entityCount: Int

    public init(path: String, revision: String, entityCount: Int) {
        self.path = path
        self.revision = revision
        self.entityCount = entityCount
    }
}

/// A panel contribution. The host resolves `ui` relative to the declaring source.
public struct AdaScriptToolPanel: Equatable, Sendable {
    public let id: String
    public let title: String
    public let location: String
    public let ui: String
}

/// An entity creation requested by a tool; the editor applies the complete batch atomically.
public struct AdaScriptToolEntity: Equatable, Sendable {
    public let name: String
    public let x: Double
    public let y: Double
}

/// An instance-owned editor runtime. All execution is main-actor isolated and
/// serialized with other Gravity runtimes. No host editor objects enter the VM.
@MainActor
public final class AdaScriptToolRuntime {
    public let schema: AdaScriptToolSchema
    public private(set) var panels: [AdaScriptToolPanel] = []
    public private(set) var values: [String: AdaScriptSchemaField.Value] = [:]
    public private(set) var isFailed = false
    private let virtualMachine: GravityVirtualMachine
    // Gravity holds its delegate unowned, so the runtime owns it for the VM lifetime.
    // swiftlint:disable:next weak_delegate
    private let delegate: AnnotatedGravityRuntimeDelegate
    private let bridge: AdaScriptToolBridge
    private let instance: GSValue
    private let context: GSValue
    private let budget: AdaScriptCommunityBudget
    private let module: ResolvedGravityScriptModule
    private var isActive = false
    private let readOnlyTool: Bool

    public init(sources: [AdaScriptSource], schema: AdaScriptToolSchema, grantedPermissions: [AdaScriptToolPermission], readOnlyTool: Bool = false) throws {
        guard try AdaScriptSchemaParser.parseTools(sources: sources).first(where: { $0.id == schema.id }) == schema else {
            throw AdaScriptError.invalidManifest("Tool metadata does not match its sources.")
        }
        let supportedPlatform = schema.platforms.contains(.macOS) || schema.platforms.contains(.windows) || schema.platforms.contains(.linux) ||
            (schema.apiVersion >= 3 && schema.platforms.contains(.iPadOS))
        guard [1, 2, 3, 4].contains(schema.apiVersion), supportedPlatform else {
            throw AdaScriptError.invalidManifest("This tool requires an unsupported Studio API or platform.")
        }
        let supported = Self.supportedPermissions(apiVersion: schema.apiVersion)
        guard Set(schema.permissions).isSubset(of: supported),
              readOnlyTool || Set(schema.permissions).isSubset(of: Set(grantedPermissions)) else {
            throw AdaScriptError.invalidManifest("The tool's requested permissions are unsupported or have not been granted.")
        }
        for source in sources { try AdaScriptCommunityLowerer.validate(source: source.source) }
        let module = try GravityScriptModuleResolver.resolve(sources)
        try module.requireSynchronousCallback(className: schema.className, method: "activate", annotation: "@tool")
        try module.requireSynchronousCallback(className: schema.className, method: "deactivate", annotation: "@tool")
        self.module = module
        self.schema = schema
        self.readOnlyTool = readOnlyTool
        let guardedSources = try module.sourcesByPath.mapValues {
            ResolvedGravityScriptModule.Source(fileID: $0.fileID, source: try AdaScriptCommunityLowerer.instrument(source: $0.source))
        }
        let delegate = AnnotatedGravityRuntimeDelegate(module: module, sourcesByPath: guardedSources)
        self.delegate = delegate
        let bridge = AdaScriptToolBridge.make(permissions: readOnlyTool ? [] : Set(schema.permissions), apiVersion: schema.apiVersion)
        self.bridge = bridge
        let bundle = try AdaScriptRuntimeCoordinator.lock.withLock {
            let vm = GravityVirtualMachine(settings: .init(), delegate: delegate)
            bridge.virtualMachine = vm
            try AdaScriptIdentifiers.bind(to: vm)
            let budget = try AdaScriptCommunityBudget.install(in: vm, policy: .init(maximumCheckpoints: 20_000, maximumCallbackSeconds: 0.05))
            try vm.bindClass(with: AdaScriptToolBridge.self)
            let getters = schema.fields.enumerated().map { index, field in
                "func __ada_tool_get_\(index)(instance) { return instance.\(field.name); }"
            }.joined(separator: "\n")
            let prelude = try AdaScriptCommunityLowerer.instrument(source: AdaScriptStandardLibrary.communitySource + Self.contextPrelude)
            let binary = vm.loadGravityFile(
                from: "extern var __adaUGCBudget;\n" + prelude + "\n" + module.entrySource + "\nfunc __ada_make_tool() { return \(schema.className)(); }\n" + getters
            )
            guard delegate.errors.isEmpty else { throw AdaScriptError.compilation(delegate.errors) }
            budget.reset()
            vm.load(binary)
            guard delegate.errors.isEmpty else { throw AdaScriptError.compilation(delegate.errors) }
            budget.reset()
            guard let instance = vm.getValue(forKey: "__ada_make_tool").callConstructor(with: []), !instance.isNull else {
                throw AdaScriptError.invalidManifest("Unable to instantiate tool '\(schema.id)'.")
            }
            guard let context = vm.getValue(forKey: "__ada_make_context").callConstructor(with: [bridge]), !context.isNull else {
                throw AdaScriptError.invalidManifest("Unable to create the editor tool context.")
            }
            return (vm, budget, instance, context)
        }
        virtualMachine = bundle.0
        budget = bundle.1
        instance = bundle.2
        context = bundle.3
    }

    /// Activation stages registrations; the editor publishes them only after UI validation succeeds.
    public func activate(requirePanel: Bool = true) throws {
        guard !readOnlyTool else { throw AdaScriptError.invalidManifest("Read-only tools cannot activate editor panels.") }
        guard !isActive else {
            return
        }
        try AdaScriptRuntimeCoordinator.lock.withLock {
            bridge.isRegistering = true
            defer { bridge.isRegistering = false }
            try invoke("activate", arguments: [context])
            guard !requirePanel || !bridge.panels.isEmpty else { throw AdaScriptError.invalidManifest("The tool did not register a .ui panel.") }
            panels = bridge.panels
            try refreshValues()
            isActive = true
        }
    }

    public func validateAction(_ action: String) throws {
        try AdaScriptRuntimeCoordinator.lock.withLock {
            guard action != "activate", action != "deactivate", instance.hasMethod(named: action) else {
                throw AdaScriptError.invalidManifest("Missing tool action '\(action)'.")
            }
            try module.requireSynchronousCallback(className: schema.className, method: action, annotation: "@tool")
        }
    }

    /// Runs an AI tool in a fresh, unactivated runtime with no editor permissions or context argument.
    public func performReadOnlyTool(_ action: String, inputJSON: String) throws -> String {
        guard readOnlyTool, !isFailed, inputJSON.utf8.count <= 16_000 else {
            throw AdaScriptError.invalidManifest("Read-only Studio tool input is unavailable.")
        }
        try validateAction(action)
        return try AdaScriptRuntimeCoordinator.lock.withLock {
            budget.reset()
            let errorCount = delegate.errors.count
            guard let value = instance.callMethod(named: action, with: [inputJSON]), value.isString,
                  delegate.errors.count == errorCount else {
                throw AdaScriptError.invalidManifest("The Studio tool must return a JSON object string.")
            }
            let response = value.toString
            guard response.utf8.count <= 16_000 else {
                throw AdaScriptError.invalidManifest("The Studio tool result is too large.")
            }
            return response
        }
    }

    /// Runs an API 3 controller with detached data and no editor access.
    public func performControllerAction(_ action: String, input: UIValue, network: Bool = false) throws -> UIValue {
        guard [3, 4].contains(schema.apiVersion), !network || schema.apiVersion == 4, readOnlyTool, !isFailed, try JSONEncoder().encode(input).count <= 4_000_000 else {
            throw AdaScriptError.invalidManifest("The Studio controller is unavailable or its input is too large.")
        }
        try validateAction(action)
        return try AdaScriptRuntimeCoordinator.lock.withLock {
            budget.reset()
            let errorCount = delegate.errors.count
            let argument = AdaScriptUIValueBridge.make(input, in: virtualMachine)
            let arguments: [Any] = network ? [context, argument] : [argument]
            let native = instance.callMethod(named: action, with: arguments)
            guard delegate.errors.count == errorCount else {
                throw AdaScriptError.compilation(Array(delegate.errors.dropFirst(errorCount).prefix(4)) + ["Studio controller '\(action)' failed."])
            }
            guard let native, let result = AdaScriptUIValueBridge.detached(native, maximumNodes: 8_192, maximumStringBytes: 262_144) else {
                throw AdaScriptError.invalidManifest("The Studio controller returned unsupported or oversized data.")
            }
            return result
        }
    }

    /// Inputs are copied into exported fields before the action. Failed callbacks
    /// discard their queued edits; UI rendering itself never invokes the VM.
    public func perform(_ action: String, inputs: [String: AdaScriptSchemaField.Value], scene: AdaScriptToolScene?) throws -> [AdaScriptToolEntity] {
        try perform(action, inputs: inputs, scene: scene, extensionEvent: nil)
    }

    /// Grants the detached request interface to a tool that the editor has verified and enabled.
    public func enableExtensionRequests() {
        AdaScriptRuntimeCoordinator.lock.withLock { bridge.allowsExtensionRequests = !readOnlyTool }
    }

    /// Requests are values produced by successful callbacks. The editor authorizes and executes them.
    public func takeExtensionRequests() -> [UIValue] {
        AdaScriptRuntimeCoordinator.lock.withLock {
            defer { bridge.extensionRequests.removeAll() }
            return bridge.extensionRequests
        }
    }

    public func deliverExtensionEvent(_ event: UIValue, inputs: [String: AdaScriptSchemaField.Value]) throws {
        guard bridge.allowsExtensionRequests else { throw AdaScriptError.invalidManifest("Extension events are unavailable for this tool.") }
        _ = try perform("onExtensionEvent", inputs: inputs, scene: nil, extensionEvent: event)
    }

    private func perform(
        _ action: String,
        inputs: [String: AdaScriptSchemaField.Value],
        scene: AdaScriptToolScene?,
        extensionEvent: UIValue?
    ) throws -> [AdaScriptToolEntity] {
        guard isActive, !isFailed else { throw AdaScriptError.invalidManifest("The tool is disabled or failed; reload it before running another action.") }
        return try AdaScriptRuntimeCoordinator.lock.withLock {
            try validateAction(action)
            bridge.scene = scene
            bridge.entities = []
            bridge.animations.begin()
            bridge.isPerforming = true
            let firstExtensionRequest = bridge.extensionRequests.count
            var succeeded = false
            defer {
                bridge.isPerforming = false
                if !succeeded { bridge.extensionRequests.removeSubrange(firstExtensionRequest...) }
                bridge.animations.finish(success: succeeded)
                bridge.scene = nil
                bridge.entities = []
            }
            for field in schema.fields {
                guard let value = inputs[field.name] else { continue }
                guard Self.matches(value, field.defaultValue), instance.setStoredProperty(named: field.name, to: gravityValue(value)) else {
                    throw AdaScriptError.invalidManifest("Invalid input '\(field.name)'.")
                }
            }
            var arguments: [Any] = [context]
            if let extensionEvent { arguments.append(AdaScriptUIValueBridge.make(extensionEvent, in: virtualMachine)) }
            try invoke(action, arguments: arguments)
            try refreshValues()
            guard bridge.entities.isEmpty || (!bridge.animations.hasStagedJobs && bridge.extensionRequests.count == firstExtensionRequest) else {
                throw AdaScriptError.invalidManifest("Submit animation jobs and entity-creation batches in separate callbacks.")
            }
            succeeded = true
            return bridge.entities
        }
    }

    public func deactivate() {
        guard isActive else {
            return
        }
        AdaScriptRuntimeCoordinator.lock.withLock {
            // A retired bridge cannot write documents or register new panels.
            bridge.scene = nil
            bridge.isRetired = true
            bridge.animations.retire()
            bridge.extensionRequests.removeAll()
            if instance.hasMethod(named: "deactivate") { try? invoke("deactivate", arguments: []) }
            isActive = false
            panels = []
        }
    }

    /// Supported capabilities are versioned independently of project consent.
    public static func supportedPermissions(apiVersion: Int) -> Set<AdaScriptToolPermission> {
        if apiVersion == 1 {
            return [.documentRead, .documentWrite]
        }
        if apiVersion == 2 {
            return [.documentRead, .documentWrite, .animationRead, .animationWrite, .animationPreview]
        }
        if apiVersion == 3 {
            return [.documentRead, .documentWrite, .pluginLibrary]
        }
        if apiVersion == 4 {
            return [.pluginLibrary, .network]
        }
        return []
    }

    /// The host owns cancellation and generation checks after `perform` succeeds.
    public func takeAnimationJobs() -> [AdaScriptAnimationToolJob] {
        AdaScriptRuntimeCoordinator.lock.withLock { bridge.animations.takePending() }
    }

    /// Terminal results are consumed by a successful poll callback.
    public func completeAnimationJob(_ id: String, responseJSON: String) throws {
        guard isActive, !isFailed, !bridge.isRetired else {
            return
        }
        try AdaScriptRuntimeCoordinator.lock.withLock { try bridge.animations.complete(id, responseJSON: responseJSON) }
    }

    private func invoke(_ method: String, arguments: [Any]) throws {
        budget.reset()
        bridge.failure = nil
        let errorCount = delegate.errors.count
        guard instance.hasMethod(named: method), instance.callMethod(named: method, with: arguments) != nil,
            delegate.errors.count == errorCount
        else {
            isFailed = true
            throw AdaScriptError.compilation(Array(delegate.errors.dropFirst(errorCount)) + ["Tool callback '\(method)' failed."])
        }
        if let failure = bridge.failure { throw AdaScriptError.invalidManifest(failure) }
    }

    private func refreshValues() throws {
        var snapshot: [String: AdaScriptSchemaField.Value] = [:]
        for (index, field) in schema.fields.enumerated() {
            guard let value = virtualMachine.getValue(forKey: "__ada_tool_get_\(index)").callConstructor(with: [instance]) else {
                throw AdaScriptError.invalidManifest("Unable to read exported tool field '\(field.name)'.")
            }
            let detached: AdaScriptSchemaField.Value
            if value.isBool {
                detached = .bool(value.toBoolean)
            } else if value.isInteger {
                detached = .int(Int64(value.toInteger))
            } else if value.isDouble, value.toDouble.isFinite {
                detached = .double(value.toDouble)
            } else if value.isString {
                detached = .string(value.toString)
            } else {
                throw AdaScriptError.invalidManifest("Unsupported value in tool field '\(field.name)'.")
            }
            guard Self.matches(detached, field.defaultValue) else {
                throw AdaScriptError.invalidManifest("Type changed for tool field '\(field.name)'.")
            }
            snapshot[field.name] = detached
        }
        values = snapshot
    }

    private func gravityValue(_ value: AdaScriptSchemaField.Value) -> GSValue {
        switch value {
        case .bool(let value): GSValue(boolean: value, in: virtualMachine)
        case .int(let value): GSValue(integer: Int(value), in: virtualMachine)
        case .double(let value): GSValue(double: value, in: virtualMachine)
        case .string(let value): GSValue(string: value, in: virtualMachine)
        case .vector, .color, .enumeration, .entity, .asset:
            AnnotatedGravityValueBridge.makeGravityValue(value.reflectedDefault, virtualMachine: virtualMachine)
        }
    }

    private static func matches(_ value: AdaScriptSchemaField.Value, _ expected: AdaScriptSchemaField.Value) -> Bool {
        switch (value, expected) {
        case (.bool, .bool), (.int, .int), (.double, .double), (.string, .string): true
        default: false
        }
    }

    // Script methods retain parameter metadata for named calls. The foreign
    // bridge receives positional raw values and validates them before conversion.
    private static let contextPrelude = """

        class __AdaStudioAnimations {
            var __host;
            func init(host) { __host = host; }
            func submit(request) { return __host.submitAnimation(request); }
            func poll(job) { return __host.pollAnimation(job); }
        }
        class __AdaStudioNetwork {
            func __set(op, key, value) { if (value) { op[key] = value; } return op; }
            func getJSON(url, query, credential) {
                var op = ["kind": "json", "method": "GET", "url": url];
                __set(op, "query", query);
                return __set(op, "credential", credential);
            }
            func requestJSON(url, body, credential) {
                var op = ["kind": "json", "method": "POST", "url": url];
                __set(op, "body", body);
                return __set(op, "credential", credential);
            }
            func download(url, id, options, credential) {
                var op = ["kind": "download", "url": url, "id": id];
                __set(op, "options", options);
                return __set(op, "credential", credential);
            }
            func downloadReference(reference, id, options, credential) {
                var op = ["kind": "download", "reference": reference, "id": id];
                __set(op, "options", options);
                return __set(op, "credential", credential);
            }
            func image(url, key) { return ["kind": "image", "url": url, "id": key]; }
            func pause(id) { return ["kind": "pause", "id": id]; }
            func cancel(id) { return ["kind": "cancel", "id": id]; }
            func signIn() { return ["kind": "signIn"]; }
            func submitCode(code) { return ["kind": "signInCode", "code": code]; }
            func signOut() { return ["kind": "signOut"]; }
            func session() { return ["kind": "session"]; }
            func attach(reference, title, link, model, cover) {
                var op = ["kind": "attach", "file": reference, "title": title, "link": link];
                __set(op, "model", model);
                return __set(op, "cover", cover);
            }
            func openURL(url) { return ["kind": "openURL", "url": url]; }
        }
        class __AdaStudioContext {
            var __host;
            var animations;
            var network;
            func init(host) { __host = host; animations = __AdaStudioAnimations(host); network = __AdaStudioNetwork(); }
            var scenePath { get { return __host.scenePath; } };
            var sceneRevision { get { return __host.sceneRevision; } };
            var entityCount { get { return __host.entityCount; } };
            func addPanel(id, title, location, ui) { return __host.addPanel(id, title, location, ui); }
            func createEntity(name, x, y) { return __host.createEntity(name, x, y); }
            func requestExtension(request) { return __host.requestExtension(request); }
        }
        func __ada_make_context(host) { return __AdaStudioContext(host); }
        """
}

// Only the owning main-actor runtime accesses this bridge, inside the shared VM lock.
// Bridge calls collect detached data; they never invoke AdaUI or editor models.
@GSExportable("AdaEditorToolContext")
final class AdaScriptToolBridge {
    @GSExportableIgnore weak var virtualMachine: GravityVirtualMachine?
    @GSExportableIgnore let animations: AdaScriptAnimationToolBridge
    @GSExportableIgnore let permissions: Set<AdaScriptToolPermission>
    @GSExportableIgnore var panels: [AdaScriptToolPanel] = []
    @GSExportableIgnore var entities: [AdaScriptToolEntity] = []
    @GSExportableIgnore var scene: AdaScriptToolScene?
    @GSExportableIgnore var failure: String?
    @GSExportableIgnore var isRegistering = false
    @GSExportableIgnore var isRetired = false
    @GSExportableIgnore var isPerforming = false
    @GSExportableIgnore var allowsExtensionRequests = false
    @GSExportableIgnore var extensionRequests: [UIValue] = []

    var scenePath: String { readableScene?.path ?? "" }
    var sceneRevision: String { readableScene?.revision ?? "" }
    var entityCount: Int { readableScene?.entityCount ?? 0 }

    @GSExportableIgnore
    private var readableScene: AdaScriptToolScene? {
        guard !isRetired, permissions.contains(.documentRead) else {
            failure = "editor.documents.read permission is required."
            return nil
        }
        return scene
    }

    @GSExportableIgnore
    static func make(permissions: Set<AdaScriptToolPermission>, apiVersion: Int) -> AdaScriptToolBridge { AdaScriptToolBridge(permissions: permissions, apiVersion: apiVersion) }

    private init(permissions: Set<AdaScriptToolPermission>, apiVersion: Int) {
        self.permissions = permissions
        self.animations = .init(permissions: permissions, apiVersion: apiVersion)
    }

    func requestExtension(_ request: GSValue) -> Bool {
        guard allowsExtensionRequests, isPerforming, !isRetired, extensionRequests.count < 8,
              let value = AdaScriptUIValueBridge.detached(request, maximumNodes: 1_024, maximumStringBytes: 16_384),
              case .object = value else {
            failure = "Extension requests require a verified tool, an active callback and a bounded map."
            return false
        }
        extensionRequests.append(value)
        return true
    }

    func submitAnimation(request: GSValue) -> String {
        guard !allowsExtensionRequests else {
            failure = "Use requestExtension for signed extension animation jobs."
            return ""
        }
        guard !isRetired, !isRegistering else {
            failure = "Animation requests can only be submitted from an active action."
            return ""
        }
        do {
            guard let detached = AdaScriptUIValueBridge.detached(request, maximumNodes: 8_192, maximumStringBytes: 65_536), case .object = detached else {
                throw AdaScriptError.invalidManifest("Animation request conversion budget exceeded (8,192 values, 64 KiB UTF-8 strings, depth 64); use a bounded Map.")
            }
            let data = try JSONEncoder().encode(detached)
            guard let json = String(bytes: data, encoding: .utf8) else {
                throw CocoaError(.fileReadInapplicableStringEncoding)
            }
            return try animations.submit(json)
        } catch { failure = error.localizedDescription; return "" }
    }

    func pollAnimation(job: GSValue) -> GSValue? {
        guard let virtualMachine else {
            return nil
        }
        guard !allowsExtensionRequests else {
            failure = "Use extension events for signed extension animation jobs."
            return nil
        }
        guard !isRetired, !isRegistering, job.isString else {
            failure = "Animation jobs can only be polled from an active action."
            return AdaScriptUIValueBridge.make(.object(["status": .string("failed"), "error": .string(failure ?? "Animation job is unavailable.")]), in: virtualMachine)
        }
        do {
            let data = Data(try animations.poll(job.toString).utf8)
            return AdaScriptUIValueBridge.make(try JSONDecoder().decode(UIValue.self, from: data), in: virtualMachine)
        } catch {
            failure = error.localizedDescription
            return AdaScriptUIValueBridge.make(.object(["status": .string("failed"), "error": .string("Animation job is unavailable.")]), in: virtualMachine)
        }
    }

    func addPanel(id: GSValue, title: GSValue, location: GSValue, ui: GSValue) -> Bool {
        guard id.isString, title.isString, location.isString, ui.isString else {
            failure = "Panel arguments must be strings."
            return false
        }
        let id = id.toString
        let title = title.toString
        let location = location.toString
        let ui = ui.toString
        guard isRegistering, !isRetired, !id.isEmpty, !title.isEmpty, location == "right", !ui.isEmpty,
            panels.count < 8, !panels.contains(where: { $0.id == id })
        else {
            failure = "Invalid or duplicate panel; API 1 supports .ui panels in the right sidebar."
            return false
        }
        panels.append(.init(id: id, title: title, location: location, ui: ui))
        return true
    }

    func createEntity(name: GSValue, x: GSValue, y: GSValue) -> Bool {
        guard name.isString, x.isInteger || x.isDouble, y.isInteger || y.isDouble else {
            failure = "Entity arguments must be a name and numeric coordinates."
            return false
        }
        let name = name.toString
        let x = x.isInteger ? Double(x.toInteger) : x.toDouble
        let y = y.isInteger ? Double(y.toInteger) : y.toDouble
        guard !isRetired, !isRegistering, scene != nil, permissions.contains(.documentWrite) else {
            failure = "An open editable scene and editor.documents.write permission are required."
            return false
        }
        guard entities.count < 256, !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
            x.isFinite, y.isFinite, abs(x) < 1_000_000, abs(y) < 1_000_000
        else {
            failure = "Invalid entity or tool batch exceeds 256 entities."
            return false
        }
        entities.append(.init(name: name, x: x, y: y))
        return true
    }
}
