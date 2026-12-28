#if os(Windows) && arch(x86_64)
import Foundation
import WinSDK

/// Versioned flat exports from Valve's Steamworks SDK 1.64 client ABI.
private enum SteamworksSymbol: String, CaseIterable {
    case initialize = "SteamAPI_InitFlat"
    case shutdown = "SteamAPI_Shutdown"
    case getPipe = "SteamAPI_GetHSteamPipe"
    case userStats = "SteamAPI_SteamUserStats_v013"
    case utils = "SteamAPI_SteamUtils_v010"
    case getAppID = "SteamAPI_ISteamUtils_GetAppID"
    case setAchievement = "SteamAPI_ISteamUserStats_SetAchievement"
    case storeStats = "SteamAPI_ISteamUserStats_StoreStats"
    case initializeDispatch = "SteamAPI_ManualDispatch_Init"
    case runFrame = "SteamAPI_ManualDispatch_RunFrame"
    case nextCallback = "SteamAPI_ManualDispatch_GetNextCallback"
    case freeCallback = "SteamAPI_ManualDispatch_FreeLastCallback"
    case releaseThreadMemory = "SteamAPI_ReleaseCurrentThreadMemory"
}

@MainActor
@safe
final class SteamworksWindowsDriver: SteamworksGameDriver {
    // The DLL owns its interface pointers. Only this driver accesses them,
    // after initialization and before main-actor shutdown.
    private let library: HMODULE
    private let exports: Exports
    private let stats: UnsafeMutableRawPointer
    private let pipe: Int32
    private var active = true

    nonisolated static func validateLibrary(at url: URL) throws {
        guard url.isFileURL, url.lastPathComponent.lowercased() == "steam_api64.dll",
              let attributes = try? url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey]),
              attributes.isRegularFile == true, attributes.isSymbolicLink != true
        else { throw SteamworksClientError.libraryMissing }
        guard let size = attributes.fileSize, (1...67_108_864).contains(size),
              let data = try? Data(contentsOf: url, options: .mappedIfSafe)
        else { throw SteamworksClientError.incompatibleLibrary }
        try validateLibrary(data)
    }

    nonisolated static func validateLibrary(_ bytes: Data) throws {
        try SteamworksPortableExecutable(bytes).validateExports()
    }

    init(appID: UInt32, libraryURL: URL) throws {
        let absolutePath = libraryURL.resolvingSymlinksInPath().path.replacingOccurrences(of: "/", with: "\\")
        guard let library = unsafe absolutePath.withCString(encodedAs: UTF16.self, {
            unsafe LoadLibraryExW($0, nil, DWORD(LOAD_LIBRARY_SEARCH_DLL_LOAD_DIR | LOAD_LIBRARY_SEARCH_SYSTEM32))
        }) else { throw SteamworksClientError.libraryLoadFailed }
        var keepLibrary = false
        defer { if !keepLibrary { _ = unsafe FreeLibrary(library) } }

        let exports = unsafe try Exports(library: library)
        // Valve's flat initializer accepts a nil diagnostic buffer.
        let result = exports.initialize(nil)
        guard result == 0 else { throw SteamworksClientError.initializationFailed(result) }
        defer { if !keepLibrary { exports.shutdown() } }

        guard let stats = unsafe exports.userStats(), let utils = unsafe exports.utils() else {
            throw SteamworksClientError.incompatibleLibrary
        }
        let effectiveAppID = unsafe exports.getAppID(utils)
        guard effectiveAppID == appID else { throw SteamworksClientError.unexpectedAppID }
        exports.initializeDispatch()
        let pipe = exports.getPipe()
        guard pipe > 0 else { throw SteamworksClientError.initializationFailed(1) }
        unsafe self.library = library
        self.exports = exports
        unsafe self.stats = stats
        self.pipe = pipe
        keepLibrary = true
    }

    isolated deinit {
        shutdown()
        _ = unsafe FreeLibrary(library)
    }

    func setAchievement(_ name: String) -> Bool {
        unsafe name.withCString { unsafe exports.setAchievement(stats, $0) }
    }

    func storeStats() -> Bool { unsafe exports.storeStats(stats) }

    func dispatchStatsResults(_ receive: (UInt64, Bool) -> Void) {
        // Valve's Win64 CallbackMsg_t is 24 bytes. Copy the result while the
        // client still owns the callback and release every fetched message.
        defer { exports.releaseThreadMemory() }
        exports.runFrame(pipe)
        unsafe withUnsafeTemporaryAllocation(byteCount: 24, alignment: 8) { buffer in
            guard let message = buffer.baseAddress else {
                return
            }
            for _ in 0..<256 {
                guard unsafe exports.nextCallback(pipe, message) else { break }
                defer { exports.freeCallback(pipe) }
                let callback = unsafe message.loadUnaligned(fromByteOffset: 4, as: Int32.self)
                guard callback == 1_102, // UserStatsStored_t
                      unsafe message.loadUnaligned(fromByteOffset: 16, as: Int32.self) >= 12,
                      let payload = unsafe message.loadUnaligned(fromByteOffset: 8, as: UnsafeRawPointer?.self)
                else { continue }
                let game = unsafe payload.loadUnaligned(as: UInt64.self)
                let result = unsafe payload.loadUnaligned(fromByteOffset: 8, as: Int32.self)
                receive(game, result == 1) // k_EResultOK
            }
        }
    }

    func shutdown() {
        guard active else {
            return
        }
        active = false
        exports.shutdown()
    }

    @safe
    private struct Exports {
        let initialize: @convention(c) (UnsafeMutableRawPointer?) -> Int32
        let shutdown: @convention(c) () -> Void
        let getPipe: @convention(c) () -> Int32
        let userStats: @convention(c) () -> UnsafeMutableRawPointer?
        let utils: @convention(c) () -> UnsafeMutableRawPointer?
        let getAppID: @convention(c) (UnsafeMutableRawPointer) -> UInt32
        let setAchievement: @convention(c) (UnsafeMutableRawPointer, UnsafePointer<CChar>) -> Bool
        let storeStats: @convention(c) (UnsafeMutableRawPointer) -> Bool
        let initializeDispatch: @convention(c) () -> Void
        let runFrame: @convention(c) (Int32) -> Void
        let nextCallback: @convention(c) (Int32, UnsafeMutableRawPointer) -> Bool
        let freeCallback: @convention(c) (Int32) -> Void
        let releaseThreadMemory: @convention(c) () -> Void

        @unsafe init(library: HMODULE) throws {
            unsafe initialize = try Self.load(.initialize, from: library)
            unsafe shutdown = try Self.load(.shutdown, from: library)
            unsafe getPipe = try Self.load(.getPipe, from: library)
            unsafe userStats = try Self.load(.userStats, from: library)
            unsafe utils = try Self.load(.utils, from: library)
            unsafe getAppID = try Self.load(.getAppID, from: library)
            unsafe setAchievement = try Self.load(.setAchievement, from: library)
            unsafe storeStats = try Self.load(.storeStats, from: library)
            unsafe initializeDispatch = try Self.load(.initializeDispatch, from: library)
            unsafe runFrame = try Self.load(.runFrame, from: library)
            unsafe nextCallback = try Self.load(.nextCallback, from: library)
            unsafe freeCallback = try Self.load(.freeCallback, from: library)
            unsafe releaseThreadMemory = try Self.load(.releaseThreadMemory, from: library)
        }

        @unsafe
        private static func load<T>(_ symbol: SteamworksSymbol, from library: HMODULE) throws -> T {
            guard let address = unsafe GetProcAddress(library, symbol.rawValue) else {
                throw SteamworksClientError.incompatibleLibrary
            }
            return unsafe unsafeBitCast(address, to: T.self)
        }
    }
}

/// PE32+ export table inspection keeps project configuration and staging from
/// executing DLL initialization code just to recover the supported ABI.
private struct SteamworksPortableExecutable {
    private struct Section {
        let address: Int
        let fileStart: Int
        let fileSize: Int
    }

    private let data: Data

    init(_ data: Data) {
        self.data = data
    }

    func validateExports() throws {
        guard read(at: 0, as: UInt16.self) == 0x5A4D, let peAddress = address(at: 60),
              read(at: peAddress, as: UInt32.self) == 0x0000_4550,
              let machine = read(at: peAddress + 4, as: UInt16.self),
              let sections = read(at: peAddress + 6, as: UInt16.self),
              let optionalSize = read(at: peAddress + 20, as: UInt16.self),
              let characteristics = read(at: peAddress + 22, as: UInt16.self),
              let format = read(at: peAddress + 24, as: UInt16.self)
        else { throw SteamworksClientError.incompatibleLibrary }
        guard machine == 0x8664, format == 0x20B else { throw SteamworksClientError.wrongArchitecture }

        let optionalHeader = peAddress + 24
        let sectionTable = optionalHeader + Int(optionalSize)
        guard characteristics & 0x2000 != 0, // IMAGE_FILE_DLL
              optionalSize >= 120,
              sectionTable + Int(sections) * 40 <= data.count,
              let directoryCount = address(at: optionalHeader + 108), directoryCount > 0,
              let exportAddress = address(at: optionalHeader + 112), exportAddress > 0,
              let exportSize = address(at: optionalHeader + 116), exportSize >= 40
        else { throw SteamworksClientError.incompatibleLibrary }

        var ranges: [Section] = []
        for index in 0..<Int(sections) {
            let entry = sectionTable + index * 40
            guard let virtualStart = address(at: entry + 12), let fileSize = address(at: entry + 16),
                  let fileStart = address(at: entry + 20), fileStart <= data.count - fileSize
            else { throw SteamworksClientError.incompatibleLibrary }
            ranges.append(Section(address: virtualStart, fileStart: fileStart, fileSize: fileSize))
        }
        try validateExportDirectory(at: exportAddress, size: exportSize, sections: ranges)
    }

    private func validateExportDirectory(at rva: Int, size: Int, sections: [Section]) throws {
        guard let directory = offset(for: rva, length: size, sections: sections),
              let functionCount = address(at: directory + 20),
              let nameCount = address(at: directory + 24),
              let functionAddress = address(at: directory + 28),
              let namesAddress = address(at: directory + 32),
              let ordinalsAddress = address(at: directory + 36),
              let functions = offset(for: functionAddress, length: functionCount * 4, sections: sections),
              let names = offset(for: namesAddress, length: nameCount * 4, sections: sections),
              let ordinals = offset(for: ordinalsAddress, length: nameCount * 2, sections: sections)
        else { throw SteamworksClientError.incompatibleLibrary }

        var requiredNames = Set(SteamworksSymbol.allCases.map(\.rawValue))
        for index in 0..<nameCount {
            guard let nameAddress = address(at: names + index * 4),
                  let start = offset(for: nameAddress, length: 1, sections: sections),
                  let name = string(at: start), requiredNames.contains(name)
            else { continue }
            guard let ordinal = read(at: ordinals + index * 2, as: UInt16.self),
                  Int(ordinal) < functionCount,
                  let target = address(at: functions + Int(ordinal) * 4),
                  target > 0, !(rva..<(rva + size)).contains(target),
                  offset(for: target, length: 1, sections: sections) != nil
            else { throw SteamworksClientError.incompatibleLibrary }
            requiredNames.remove(name)
            if requiredNames.isEmpty {
                return
            }
        }
        throw SteamworksClientError.incompatibleLibrary
    }

    private func offset(for address: Int, length: Int, sections: [Section]) -> Int? {
        for section in sections where address >= section.address {
            let displacement = address - section.address
            if displacement <= section.fileSize - length {
                return section.fileStart + displacement
            }
        }
        return nil
    }

    private func string(at position: Int) -> String? {
        let bytes = data[position..<min(position + 128, data.count)]
        guard let end = bytes.firstIndex(of: 0) else {
            return nil
        }
        return String(bytes: bytes[..<end], encoding: .ascii)
    }

    private func address(at position: Int) -> Int? {
        read(at: position, as: UInt32.self).map(Int.init)
    }

    private func read<Value: FixedWidthInteger>(at position: Int, as _: Value.Type) -> Value? {
        guard position >= 0, position <= data.count - MemoryLayout<Value>.size else {
            return nil
        }
        return unsafe data.withUnsafeBytes { bytes in
            unsafe Value(littleEndian: bytes.loadUnaligned(fromByteOffset: position, as: Value.self))
        }
    }
}
#endif
