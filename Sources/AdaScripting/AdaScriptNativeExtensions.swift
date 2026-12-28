import AdaScriptCompilerCore
#if os(Windows) && arch(x86_64)
import CAdaNativeExtension
#endif
import Foundation
import Gravity
import Synchronization
#if os(Windows) && arch(x86_64)
import WinSDK
#endif

/// One set of native extensions for a game process. Calls and shutdown share the same lock.
public final class AdaScriptNativeExtensionSession: Sendable {
    public enum RunMode: UInt32, Sendable {
        case exported = 0
        case windowPlay = 1
    }

    public struct Package: Sendable {
        public struct Binary: Sendable {
            public let url: URL
            public let bytes: Data

            public init(url: URL, bytes: Data) {
                self.url = url
                self.bytes = bytes
            }
        }

        public let id: String
        public let api: AdaScriptNativeExtensionAPI
        public let library: URL
        let binaries: [Binary]
        let abi: UInt32
        let integerSettings: [String: Int64]
        let mode: RunMode

        public init(
            id: String,
            api: AdaScriptNativeExtensionAPI,
            library: URL,
            binaries: [Binary] = [],
            abi: UInt32 = 1,
            integerSettings: [String: Int64] = [:],
            mode: RunMode = .exported
        ) {
            self.id = id
            self.api = api
            self.library = library
            self.binaries = binaries
            self.abi = abi
            self.integerSettings = integerSettings
            self.mode = mode
        }
    }

    public enum Failure: LocalizedError {
        case unsupportedPlatform
        case load(String, Int32)
        case modifiedBinary(String)
        case conflictingBinary(String)
        case invalidImports(String)
        case dependency(String)
        case unavailable(String, String)
        case invalidArguments(String, String)
        case result(String, String)

        public var errorDescription: String? {
            switch self {
            case .unsupportedPlatform: "Native extensions require a Windows x64 game process."
            case let .load(id, status): "Could not initialize native extension \(id). \(Self.loadReason(status))"
            case let .modifiedBinary(name): "The native extension library \(name) changed before loading."
            case let .conflictingBinary(name): "A library named \(name) is already loaded in the game."
            case let .invalidImports(name): "The library \(name) imports an undeclared or unavailable dependency."
            case let .dependency(name): "Windows could not load the declared extension dependency \(name)."
            case let .unavailable(id, method): "Native extension function \(id).\(method) is unavailable."
            case let .invalidArguments(id, method): "Invalid arguments for native extension function \(id).\(method)."
            case let .result(id, method): "Native extension function \(id).\(method) returned an error or invalid result."
            }
        }

        private static func loadReason(_ status: Int32) -> String {
            #if os(Windows) && arch(x86_64)
            switch Int(status) {
            case ADA_EXTENSION_LOAD_LIBRARY: return "Windows could not load the DLL or one of its dependencies."
            case ADA_EXTENSION_LOAD_SYMBOL: return "The DLL is missing the declared native extension entry point."
            case ADA_EXTENSION_LOAD_INITIALIZE: return "The DLL reported an initialization error."
            case ADA_EXTENSION_LOAD_IDENTITY: return "The DLL's ABI, package ID, or API revision differs from the package declaration."
            case ADA_EXTENSION_LOAD_ALREADY_LOADED: return "A DLL with the same filename is already loaded."
            default: break
            }
            #endif
            return "Loader status: \(status)."
        }
    }

    enum Value: Sendable {
        case void
        case bool(Bool)
        case int(Int64)
        case float(Double)
        case string(String)
    }

    #if os(Windows) && arch(x86_64)
    private struct Loaded {
        let package: Package
        let handle: OpaquePointer
    }

    private let loaded: Mutex<[Loaded]>

    private init(loaded: sending [Loaded]) {
        self.loaded = Mutex(loaded)
    }
    #endif

    public static var isSupported: Bool {
        #if os(Windows) && arch(x86_64)
        true
        #else
        false
        #endif
    }

    public static func approvesWindowsImage(_ bytes: Data, isEntry: Bool, abi: UInt32 = 1) -> Bool {
        #if os(Windows) && arch(x86_64)
        return unsafe bytes.withUnsafeBytes { buffer in
            let view = unsafe buffer.bindMemory(to: UInt8.self)
            return unsafe ada_extension_validate_pe(view.baseAddress, view.count, isEntry ? abi : 0) != 0
        }
        #else
        return false
        #endif
    }

    public static func validatesWindowsImports(_ bytes: Data, privateLibraries: [String]) -> Bool {
        #if os(Windows) && arch(x86_64)
        return unsafe privateLibraries.joined(separator: "\n").withCString { names in
            unsafe bytes.withUnsafeBytes { buffer in
                let view = unsafe buffer.bindMemory(to: UInt8.self)
                return unsafe ada_extension_validate_imports(view.baseAddress, view.count, names) != 0
            }
        }
        #else
        return false
        #endif
    }

    public static func start(_ packages: [Package]) throws -> AdaScriptNativeExtensionSession {
        #if os(Windows) && arch(x86_64)
        var pins: [UnsafeMutableRawPointer] = []
        defer { for file in pins { unsafe ada_extension_unpin(file) } }
        for binary in packages.flatMap(\.binaries) {
            let file = unsafe windowsPath(binary.url).withUnsafeBufferPointer { path in
                unsafe binary.bytes.withUnsafeBytes { bytes in
                    let data = unsafe bytes.bindMemory(to: UInt8.self)
                    return unsafe ada_extension_pin(path.baseAddress, data.baseAddress, data.count)
                }
            }
            guard let file else { throw Failure.modifiedBinary(binary.url.lastPathComponent) }
            unsafe pins.append(file)
        }
        var active: [Loaded] = []
        do {
            for package in packages {
                let dependencies = package.binaries.filter { $0.url != package.library }
                let privateLibraries = dependencies.map { $0.url.lastPathComponent }
                for binary in package.binaries {
                    let name = binary.url.lastPathComponent
                    guard validatesWindowsImports(binary.bytes, privateLibraries: privateLibraries) else {
                        throw Failure.invalidImports(name)
                    }
                    let isLoaded = unsafe (Array(name.utf16) + [0]).withUnsafeBufferPointer {
                        unsafe GetModuleHandleW($0.baseAddress) != nil
                    }
                    guard !isLoaded else { throw Failure.conflictingBinary(name) }
                }
                for dependency in dependencies {
                    let loaded = unsafe windowsPath(dependency.url).withUnsafeBufferPointer {
                        unsafe ada_extension_load_dependency($0.baseAddress) != 0
                    }
                    guard loaded else { throw Failure.dependency(dependency.url.lastPathComponent) }
                }
                var failure: Int32 = 0
                let handle = unsafe open(package, dependencies: dependencies, failure: &failure)
                guard let handle else { throw Failure.load(package.id, failure) }
                active.append(Loaded(package: package, handle: handle))
            }
        } catch {
            for item in active.reversed() { unsafe ada_extension_close(item.handle) }
            throw error
        }
        return AdaScriptNativeExtensionSession(loaded: active)
        #else
        throw Failure.unsupportedPlatform
        #endif
    }

    #if os(Windows) && arch(x86_64)
    private static func open(_ package: Package, dependencies: [Package.Binary], failure: inout Int32) -> OpaquePointer? {
        let keys = package.integerSettings.keys.sorted()
        let keyStrings = unsafe keys.map { key in unsafe key.withCString { unsafe _strdup($0) } }
        let pathStrings = unsafe dependencies.map { binary in
            unsafe binary.url.path.withCString { unsafe _strdup($0) }
        }
        defer {
            unsafe keyStrings.forEach { unsafe free($0) }
            unsafe pathStrings.forEach { unsafe free($0) }
        }
        guard unsafe keyStrings.allSatisfy({ unsafe $0 != nil }), unsafe pathStrings.allSatisfy({ unsafe $0 != nil }) else {
            failure = Int32(ADA_EXTENSION_LOAD_INITIALIZE)
            return nil
        }
        let integers = unsafe zip(keys, keyStrings).map { key, pointer in
            unsafe AdaExtensionIntegerV2(key: UnsafePointer(pointer), value: package.integerSettings[key, default: 0])
        }
        let paths = unsafe pathStrings.map { unsafe UnsafePointer($0) }
        return unsafe integers.withUnsafeBufferPointer { integers in
            unsafe paths.withUnsafeBufferPointer { paths in
                var context = unsafe AdaExtensionHostV2(
                    struct_size: UInt32(MemoryLayout<AdaExtensionHostV2>.size),
                    run_mode: package.mode.rawValue,
                    integers: integers.baseAddress,
                    integer_count: UInt32(integers.count),
                    runtime_paths: paths.baseAddress,
                    runtime_path_count: UInt32(paths.count)
                )
                return unsafe windowsPath(package.library).withUnsafeBufferPointer { path in
                    unsafe package.id.withCString { id in
                        unsafe ada_extension_open(path.baseAddress, id, package.api.revision, package.abi, &context, &failure)
                    }
                }
            }
        }
    }

    private static func windowsPath(_ url: URL) -> [UInt16] {
        Array(url.path.replacingOccurrences(of: "/", with: "\\").utf16) + [0]
    }
    #endif

    deinit { shutdown() }

    public func shutdown() {
        #if os(Windows) && arch(x86_64)
        loaded.withLock { state in
            for item in state.reversed() { unsafe ada_extension_close(item.handle) }
            state.removeAll()
        }
        #endif
    }

    func tick() {
        #if os(Windows) && arch(x86_64)
        loaded.withLock { state in
            for item in state { unsafe ada_extension_tick(item.handle) }
        }
        #endif
    }

    func invoke(_ id: String, _ method: String, arguments: [GSValue]) throws -> Value {
        #if os(Windows) && arch(x86_64)
        return try loaded.withLock { state in
            guard let item = state.first(where: { $0.package.id == id }),
                  let signature = item.package.api.methods.first(where: { $0.name == method }) else {
                throw Failure.unavailable(id, method)
            }
            guard signature.parameters.count == arguments.count else {
                throw Failure.invalidArguments(id, method)
            }
            var input: [AdaExtensionValueV1] = []
            var strings: [UInt8] = []
            var offsets: [Int: Int] = [:]
            for (index, pair) in zip(signature.parameters, arguments).enumerated() {
                var value = AdaExtensionValueV1()
                switch pair.0.type {
                case .bool where pair.1.isBool:
                    value.type = UInt32(ADA_EXTENSION_BOOL)
                    value.integer = pair.1.toBoolean ? 1 : 0
                case .int where pair.1.isInteger:
                    value.type = UInt32(ADA_EXTENSION_INT)
                    value.integer = pair.1.toInteger
                case .float where pair.1.isDouble || pair.1.isInteger:
                    value.type = UInt32(ADA_EXTENSION_FLOAT)
                    value.real = pair.1.isDouble ? pair.1.toDouble : Double(pair.1.toInteger)
                    guard value.real.isFinite else { throw Failure.invalidArguments(id, method) }
                case .string where pair.1.isString:
                    let length = unsafe Int(pair.1.toGravityString.pointee.len)
                    guard length <= Int(ADA_EXTENSION_RESULT_LIMIT), let pointer = unsafe pair.1.toGravityCString else {
                        throw Failure.invalidArguments(id, method)
                    }
                    let bytes = unsafe UnsafeBufferPointer(start: pointer, count: length)
                    offsets[index] = strings.count
                    strings.append(contentsOf: unsafe bytes.map { UInt8(bitPattern: $0) })
                    strings.append(0)
                    value.type = UInt32(ADA_EXTENSION_STRING)
                    value.byte_count = UInt32(length)
                default:
                    throw Failure.invalidArguments(id, method)
                }
                input.append(value)
            }
            var result = AdaExtensionValueV1()
            var output = Array(repeating: UInt8(0), count: signature.result == .string ? Int(ADA_EXTENSION_RESULT_LIMIT) : 0)
            let status = unsafe strings.withUnsafeBufferPointer { storage in
                for (index, offset) in offsets { unsafe input[index].bytes = storage.baseAddress?.advanced(by: offset) }
                return unsafe input.withUnsafeBufferPointer { values in
                    unsafe output.withUnsafeMutableBufferPointer { buffer in
                        unsafe method.withCString { name in
                            unsafe ada_extension_invoke(
                                item.handle,
                                name,
                                values.baseAddress,
                                UInt32(values.count),
                                &result,
                                buffer.baseAddress,
                                UInt32(buffer.count)
                            )
                        }
                    }
                }
            }
            guard status == 0 else { throw Failure.result(id, method) }
            switch signature.result {
            case .void where result.type == UInt32(ADA_EXTENSION_VOID):
                return .void
            case .bool where result.type == UInt32(ADA_EXTENSION_BOOL) && (0...1).contains(result.integer):
                return .bool(result.integer == 1)
            case .int where result.type == UInt32(ADA_EXTENSION_INT):
                return .int(result.integer)
            case .float where result.type == UInt32(ADA_EXTENSION_FLOAT) && result.real.isFinite:
                return .float(result.real)
            case .string where result.type == UInt32(ADA_EXTENSION_STRING) && result.byte_count <= output.count:
                if let string = String(bytes: output.prefix(Int(result.byte_count)), encoding: .utf8) {
                    return .string(string)
                }
            default:
                break
            }
            throw Failure.result(id, method)
        }
        #else
        throw Failure.unsupportedPlatform
        #endif
    }
}

@GSExportable("AdaNativeExtensionDispatcher")
final class AdaScriptNativeExtensionBridge {
    private let session: AdaScriptNativeExtensionSession?
    // The VM retains the bridged object until its globals are released.
    private unowned let vm: GravityVirtualMachine
    private let report: @Sendable (String) -> Void

    private init(session: AdaScriptNativeExtensionSession?, vm: GravityVirtualMachine, report: @escaping @Sendable (String) -> Void) {
        self.session = session
        self.vm = vm
        self.report = report
    }

    @GSExportableIgnore
    static func usesExtensions(in source: String) -> Bool {
        source.contains("__adaNativeExtensions.invoke(")
    }

    @GSExportableIgnore
    static func bind(
        to vm: GravityVirtualMachine,
        session: AdaScriptNativeExtensionSession?,
        report: @escaping @Sendable (String) -> Void
    ) throws -> String {
        try vm.bindClass(with: AdaScriptNativeExtensionBridge.self)
        vm.setValue(AdaScriptNativeExtensionBridge(session: session, vm: vm, report: report), forKey: "__adaNativeExtensions")
        return "extern var __adaNativeExtensions;\n"
    }

    func invoke(_ package: String, _ method: String, _ arguments: GSValue) -> GSValue {
        do {
            guard let session, arguments.isList else { throw AdaScriptNativeExtensionSession.Failure.unavailable(package, method) }
            switch try session.invoke(package, method, arguments: arguments.toList) {
            case .void: return GSValue(nullIn: vm)
            case let .bool(value): return GSValue(boolean: value, in: vm)
            case let .int(value): return GSValue(integer: Int(value), in: vm)
            case let .float(value): return GSValue(double: value, in: vm)
            case let .string(value): return GSValue(string: value, in: vm)
            }
        } catch {
            report(error.localizedDescription)
            return GSValue(nullIn: vm)
        }
    }
}
