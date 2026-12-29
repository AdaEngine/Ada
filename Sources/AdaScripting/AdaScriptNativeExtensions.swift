import AdaScriptCompilerCore
#if os(Windows) || os(macOS) || os(Linux) || os(Android)
import CAdaNativeExtension
#endif
#if os(Android)
import Android
import Crypto
#elseif os(Linux)
import Glibc
#endif
import Foundation
import Gravity
import Synchronization
#if os(Windows) && arch(x86_64)
import WinSDK
#endif

public enum AdaScriptNativeExtensionTarget: String, Codable, CaseIterable, Sendable {
    case windowsX64 = "windows-x64"
    case linuxX64 = "linux-x64"
    case androidArm64 = "android-arm64"

    public var folder: String { "bin/\(rawValue)/" }

    public static var current: Self? {
        #if os(Windows) && arch(x86_64)
        .windowsX64
        #elseif os(Linux) && arch(x86_64)
        .linuxX64
        #elseif os(Android) && arch(arm64)
        .androidArm64
        #else
        nil
        #endif
    }
}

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

    /// Metadata for native libraries included in the signed Android application.
    public struct InstalledPackage: Codable, Sendable {
        public struct Library: Codable, Sendable {
            public let name: String
            public let sha256: String

            public init(name: String, sha256: String) {
                self.name = name
                self.sha256 = sha256
            }
        }

        public let id: String
        public let apiData: Data
        public let library: String
        public let binaries: [Library]
        public let abi: UInt32
        public let settings: [String: Int64]

        public init(id: String, apiData: Data, library: String, binaries: [Library], abi: UInt32, settings: [String: Int64]) {
            self.id = id
            self.apiData = apiData
            self.library = library
            self.binaries = binaries
            self.abi = abi
            self.settings = settings
        }
    }

    /// The Android APK builder checks the signed payload inventory before packaging.
    /// The installed native-library directory is owned by the operating system.
    public static func startInstalled(at inventory: URL, libraries: URL) throws -> AdaScriptNativeExtensionSession {
        #if os(Android) && arch(arm64)
        guard AdaScriptNativeExtensionTarget.current == .androidArm64 else { throw Failure.unsupportedPlatform }
        let data = try Data(contentsOf: inventory)
        guard data.count <= 2 * 1_024 * 1_024 else { throw Failure.invalidInventory }
        let entries = try JSONDecoder().decode([InstalledPackage].self, from: data)
        guard entries.count <= 16, Set(entries.map(\.id)).count == entries.count else { throw Failure.invalidInventory }
        let root = libraries.resolvingSymlinksInPath().standardizedFileURL
        let packages = try entries.map { entry in
            guard AdaScriptNativeExtensionAPI.isPackageID(entry.id),
                  !entry.binaries.isEmpty, entry.binaries.count <= 21,
                  entry.binaries.contains(where: { $0.name == entry.library }) else { throw Failure.invalidInventory }
            let binaries = try entry.binaries.map { binary in
                let name = binary.name
                let alphabet = "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-_."
                guard name.hasPrefix("lib"), name.hasSuffix(".so"), name.allSatisfy({ alphabet.contains($0) }),
                      name.utf8.count <= 72 else { throw Failure.invalidInventory }
                let url = root.appendingPathComponent(name)
                let values = try url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey])
                guard values.isRegularFile == true, values.isSymbolicLink != true, let size = values.fileSize,
                      size > 0, size <= 16 * 1024 * 1024 else { throw Failure.modifiedBinary(name) }
                let bytes = try Data(contentsOf: url)
                guard Data(SHA256.hash(data: bytes)).base64EncodedString() == binary.sha256 else {
                    throw Failure.modifiedBinary(name)
                }
                return Package.Binary(url: url, bytes: bytes)
            }
            return Package(
                id: entry.id, api: try AdaScriptNativeExtensionAPI.decode(entry.apiData),
                library: root.appendingPathComponent(entry.library), binaries: binaries,
                abi: entry.abi, integerSettings: entry.settings
            )
        }
        return try start(packages)
        #else
        throw Failure.unsupportedPlatform
        #endif
    }

    public enum Failure: LocalizedError {
        case unsupportedPlatform
        case invalidInventory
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
            case .unsupportedPlatform: "The game process does not support this native extension target."
            case .invalidInventory: "The packaged native extension inventory is invalid."
            case let .load(id, status): "Could not initialize native extension \(id). \(Self.loadReason(status))"
            case let .modifiedBinary(name): "The native extension library \(name) changed before loading."
            case let .conflictingBinary(name): "A library named \(name) is already loaded in the game."
            case let .invalidImports(name): "The library \(name) imports an undeclared or unavailable dependency."
            case let .dependency(name): "The game could not load the declared extension dependency \(name)."
            case let .unavailable(id, method): "Native extension function \(id).\(method) is unavailable."
            case let .invalidArguments(id, method): "Invalid arguments for native extension function \(id).\(method)."
            case let .result(id, method): "Native extension function \(id).\(method) returned an error or invalid result."
            }
        }

        private static func loadReason(_ status: Int32) -> String {
            #if os(Windows) && arch(x86_64) || (os(Linux) && arch(x86_64)) || (os(Android) && arch(arm64))
            switch Int(status) {
            case ADA_EXTENSION_LOAD_LIBRARY: return "The operating system could not load the library or one of its dependencies."
            case ADA_EXTENSION_LOAD_SYMBOL: return "The library is missing the declared native extension entry point."
            case ADA_EXTENSION_LOAD_INITIALIZE: return "The library reported an initialization error."
            case ADA_EXTENSION_LOAD_IDENTITY: return "The library's ABI, package ID, or API revision differs from the package declaration."
            case ADA_EXTENSION_LOAD_ALREADY_LOADED: return "A library with the same filename is already loaded."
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

    #if os(Windows) && arch(x86_64) || (os(Linux) && arch(x86_64)) || (os(Android) && arch(arm64))
    private struct Loaded {
        let package: Package
        let handle: OpaquePointer
    }

    private let loaded: Mutex<[Loaded]>

    private init(loaded: sending [Loaded]) {
        self.loaded = Mutex(loaded)
    }
    #endif

    public static var isSupported: Bool { AdaScriptNativeExtensionTarget.current != nil }

    public static var canInspectWindowsImage: Bool {
        #if os(Windows) && arch(x86_64)
        true
        #else
        false
        #endif
    }

    public static func validatesELF(
        _ bytes: Data, target: AdaScriptNativeExtensionTarget, entryABI: UInt32,
        privateLibraries: [String], filename: String
    ) -> Bool {
        #if os(Windows) || os(macOS) || os(Linux) || os(Android)
        let platform: Int
        switch target {
        case .linuxX64: platform = ADA_EXTENSION_TARGET_LINUX_X64
        case .androidArm64: platform = ADA_EXTENSION_TARGET_ANDROID_ARM64
        case .windowsX64: return false
        }
        return unsafe privateLibraries.joined(separator: "\n").withCString { names in
            unsafe bytes.withUnsafeBytes { buffer in
                let view = unsafe buffer.bindMemory(to: UInt8.self)
                return unsafe filename.withCString {
                    unsafe ada_extension_validate_elf(view.baseAddress, view.count, UInt32(platform), entryABI, names, $0) != 0
                }
            }
        }
        #else
        return false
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
        #elseif (os(Linux) && arch(x86_64)) || (os(Android) && arch(arm64))
        return try startELF(packages)
        #else
        throw Failure.unsupportedPlatform
        #endif
    }

    #if (os(Linux) && arch(x86_64)) || (os(Android) && arch(arm64))
    private static func startELF(_ packages: [Package]) throws -> AdaScriptNativeExtensionSession {
        AdaScriptNativeExtensionSession(loaded: try loadELF(packages))
    }

    private static func loadELF(_ packages: [Package]) throws -> [Loaded] {
        guard let target = AdaScriptNativeExtensionTarget.current else { throw Failure.unsupportedPlatform }
        var pins: [URL: UnsafeMutableRawPointer] = [:]
        var names: Set<String> = []
        defer { unsafe pins.values.forEach { unsafe ada_extension_unpin_posix($0) } }
        for package in packages {
            guard let entry = package.binaries.first(where: { $0.url == package.library }) else {
                throw Failure.modifiedBinary(package.library.lastPathComponent)
            }
            let dependencies = package.binaries.filter { $0.url != package.library }
            var available: [String] = []
            for binary in dependencies + [entry] {
                let name = binary.url.lastPathComponent
                let isEntry = binary.url == package.library
                guard names.insert(name.lowercased()).inserted else { throw Failure.conflictingBinary(name) }
                guard validatesELF(binary.bytes, target: target, entryABI: isEntry ? package.abi : 0,
                                   privateLibraries: available, filename: name) else {
                    throw Failure.invalidImports(name)
                }
                let pin = unsafe binary.url.path.withCString { path in
                    unsafe binary.bytes.withUnsafeBytes { bytes in
                        let data = unsafe bytes.bindMemory(to: UInt8.self)
                        return unsafe ada_extension_pin_posix(path, data.baseAddress, data.count)
                    }
                }
                guard let pin else { throw Failure.modifiedBinary(name) }
                unsafe pins[binary.url] = pin
                available.append(name)
            }
        }
        var active: [Loaded] = []
        do {
            for package in packages {
                let dependencies = package.binaries.filter { $0.url != package.library }
                for dependency in dependencies {
                    let loaded = unsafe dependency.url.path.withCString { path in
                        unsafe ada_extension_load_dependency_posix(path, pins[dependency.url]) != 0
                    }
                    guard loaded else { throw Failure.dependency(dependency.url.lastPathComponent) }
                }
                var failure: Int32 = 0
                let handle = unsafe open(package, dependencies: dependencies, pin: pins[package.library], failure: &failure)
                guard let handle else { throw Failure.load(package.id, failure) }
                active.append(Loaded(package: package, handle: handle))
            }
        } catch {
            for item in active.reversed() { unsafe ada_extension_close(item.handle) }
            throw error
        }
        return active
    }
    #endif

    #if (os(Windows) && arch(x86_64)) || (os(Linux) && arch(x86_64)) || (os(Android) && arch(arm64))
    private static func duplicate(_ value: String) -> UnsafeMutablePointer<CChar>? {
        #if os(Windows)
        return unsafe value.withCString { unsafe _strdup($0) }
        #else
        return unsafe value.withCString { unsafe strdup($0) }
        #endif
    }

    private static func open(_ package: Package, dependencies: [Package.Binary], pin: UnsafeMutableRawPointer? = nil, failure: inout Int32) -> OpaquePointer? {
        let keys = package.integerSettings.keys.sorted()
        let keyStrings = unsafe keys.map { unsafe duplicate($0) }
        let pathStrings = unsafe dependencies.map { unsafe duplicate($0.url.path) }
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
                #if os(Windows)
                return unsafe windowsPath(package.library).withUnsafeBufferPointer { path in
                    unsafe package.id.withCString { id in
                        unsafe ada_extension_open(path.baseAddress, id, package.api.revision, package.abi, &context, &failure)
                    }
                }
                #else
                return unsafe package.library.path.withCString { path in
                    unsafe package.id.withCString { id in
                        unsafe ada_extension_open_posix(path, pin, id, package.api.revision, package.abi, &context, &failure)
                    }
                }
                #endif
            }
        }
    }

    private static func windowsPath(_ url: URL) -> [UInt16] {
        Array(url.path.replacingOccurrences(of: "/", with: "\\").utf16) + [0]
    }
    #endif

    deinit { shutdown() }

    public func shutdown() {
        #if os(Windows) && arch(x86_64) || (os(Linux) && arch(x86_64)) || (os(Android) && arch(arm64))
        loaded.withLock { state in
            for item in state.reversed() { unsafe ada_extension_close(item.handle) }
            state.removeAll()
        }
        #endif
    }

    func tick() {
        #if os(Windows) && arch(x86_64) || (os(Linux) && arch(x86_64)) || (os(Android) && arch(arm64))
        loaded.withLock { state in
            for item in state { unsafe ada_extension_tick(item.handle) }
        }
        #endif
    }

    func invoke(_ id: String, _ method: String, arguments: [GSValue]) throws -> Value {
        #if os(Windows) && arch(x86_64) || (os(Linux) && arch(x86_64)) || (os(Android) && arch(arm64))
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
