#if (os(Windows) || os(Linux)) && arch(x86_64)
import CStudioSystem
import Foundation

/// Lives only in the helper. An address never appears in a Studio packet.
/// A view has a narrowed span, while references to owners can be passed
/// through the ABI with their original address and declared type.
final class EditorNativeLibrary {
    typealias Wire = EditorNativeProtocol
    typealias Value = Wire.Value
    typealias Module = EditorSystemManifest.Module
    typealias Failure = EditorSystemError

    private struct Owner {
        let type: String
        let pointer: UnsafeMutableRawPointer
        let destructor: Int
        let parents: Set<UUID>
    }

    private struct Span {
        let owner: UUID
        let offset: Int
        let length: Int?
        let writable: Bool

        func range(_ index: Int64, _ count: Int64) throws -> Range<Int> {
            guard let length, index >= 0, count >= 0, index <= length, count <= length - Int(index) else { throw Failure.bounds }
            let start = offset + Int(index)
            return start..<(start + Int(count))
        }
    }

    private let module: Module
    private let handle: OpaquePointer
    private var owners: [UUID: Owner] = [:]
    private var spans: [UUID: Span] = [:]
    private var order: [UUID] = []

    init(module: Module, directory: URL) throws {
        self.module = module
        guard let handle = ada_library_create() else { throw Failure.unavailable }
        self.handle = handle
        do {
            for file in module.dependencies + [module.library] {
                let count = file == module.library ? UInt32(module.functions.count) : 0
                let url = directory.appendingPathComponent(file)
                guard unsafe ada_library_load(handle, url.path, count) == 1 else { throw Failure.mismatch }
            }
            for (index, function) in module.functions.enumerated() {
                guard unsafe ada_library_match(handle, UInt32(index), function.id, function.signature) == 1 else { throw Failure.mismatch }
            }
        } catch {
            // All stored properties have been initialized. Deinit unloads the images.
            throw error
        }
    }

    deinit {
        for id in order.reversed() {
            if let owner = owners[id] { try? destroy(owner) }
        }
        unsafe ada_library_close(handle)
    }

    func execute(_ command: Wire.Command) throws -> Value {
        switch command {
        case let .call(name, arguments):
            return try call(name, arguments)
        case let .read(id, index, count):
            guard let span = spans[id], let owner = owners[span.owner] else { throw Failure.expired }
            let range = try span.range(index, count)
            guard range.count <= Wire.maxBytes else { throw Failure.limit }
            return unsafe .bytes(Data(bytes: owner.pointer.advanced(by: range.lowerBound), count: range.count))
        case let .write(id, index, bytes):
            guard let span = spans[id], let owner = owners[span.owner] else { throw Failure.expired }
            guard span.writable else { throw Failure.readOnly }
            let range = try span.range(index, Int64(bytes.count))
            guard range.count <= Wire.maxBytes else { throw Failure.limit }
            bytes.withUnsafeBytes { source in
                if let base = source.baseAddress {
                    unsafe owner.pointer.advanced(by: range.lowerBound).copyMemory(from: base, byteCount: range.count)
                }
            }
            return .integer(Int64(range.count))
        case let .subview(id, index, length, writable):
            guard let span = spans[id] else { throw Failure.expired }
            guard !writable || span.writable else { throw Failure.readOnly }
            guard spans.count < 256 else { throw Failure.limit }
            let range = try span.range(index, length)
            let view = UUID()
            spans[view] = Span(owner: span.owner, offset: range.lowerBound, length: range.count, writable: writable)
            return .reference(view)
        case .release(let id):
            guard let span = spans[id] else { throw Failure.expired }
            guard span.owner == id, let owner = owners[id] else { throw Failure.denied }
            guard !owners.values.contains(where: { $0.parents.contains(id) }) else { throw Failure.inUse }
            spans = spans.filter { $0.value.owner != id }
            owners[id] = nil
            order.removeAll { $0 == id }
            try destroy(owner)
            return .boolean(true)
        case .open, .shutdown: throw Failure.denied
        }
    }

    private func destroy(_ owner: Owner) throws {
        var input = AdaStudioValue()
        unsafe input.address = owner.pointer
        var output = AdaStudioValue()
        guard unsafe ada_library_invoke(handle, UInt32(owner.destructor), &input, 1, &output) == 1 else { throw Failure.io }
    }

    private func call(_ name: String, _ arguments: [Value]) throws -> Value {
        guard let index = module.functions.firstIndex(where: { $0.id == name }),
              !module.functions.contains(where: { $0.release == name }) else { throw Failure.denied }
        let function = module.functions[index]
        guard arguments.count == function.arguments.count else { throw Failure.wrongType }
        guard function.release == nil || (owners.count < 64 && spans.count < 256) else { throw Failure.limit }
        var buffers: [NSMutableData] = []
        var parents: Set<UUID> = []
        var inputs = try zip(function.arguments, arguments).map { type, value in
            try encode(value, type: type, buffers: &buffers, parents: &parents)
        }
        // Keep UTF-8 and byte arguments alive until any borrowed return has been copied.
        return try withExtendedLifetime(buffers) {
            var output = AdaStudioValue()
            let count = UInt32(inputs.count)
            guard unsafe ada_library_invoke(handle, UInt32(index), &inputs, count, &output) == 1 else { throw Failure.io }
            return try decode(output, function: function, parents: parents)
        }
    }

    private func encode(
        _ value: Value,
        type: String,
        buffers: inout [NSMutableData],
        parents: inout Set<UUID>
    ) throws -> AdaStudioValue {
        var slot = AdaStudioValue()
        switch (type, value) {
        case ("bool", .boolean(let flag)): slot.integer = flag ? 1 : 0
        case ("i32", .integer(let number)) where Int32(exactly: number) != nil: slot.integer = number
        case ("u32", .integer(let number)) where UInt32(exactly: number) != nil: slot.integer = number
        case ("i64", .integer(let number)): slot.integer = number
        case ("f32", .number(let number)) where Float(number).isFinite: slot.number = Double(Float(number))
        case ("f64", .number(let number)) where number.isFinite: slot.number = number
        case ("utf8", .text(let string)):
            let bytes = NSMutableData(data: Data(string.utf8))
            slot.length = UInt64(bytes.length)
            bytes.append(Data([0]))
            unsafe slot.address = bytes.mutableBytes
            buffers.append(bytes)
        case ("bytes", .bytes(let data)):
            let bytes = NSMutableData(data: data)
            slot.length = UInt64(bytes.length)
            unsafe slot.address = bytes.mutableBytes
            buffers.append(bytes)
        case (_, .null) where type.hasPrefix("?ptr:"): break
        case (_, .reference(let id)):
            guard let span = spans[id] else { throw Failure.expired }
            guard span.owner == id, let owner = owners[id], owner.type == type || "?" + owner.type == type else { throw Failure.wrongType }
            parents.insert(id)
            unsafe slot.address = owner.pointer
            slot.length = UInt64(span.length ?? 0)
        default: throw Failure.wrongType
        }
        return slot
    }

    private func decode(_ value: AdaStudioValue, function: Module.Function, parents: Set<UUID>) throws -> Value {
        switch function.result {
        case "void": return .null
        case "bool" where (0...1).contains(value.integer): return .boolean(value.integer != 0)
        case "i64": return .integer(value.integer)
        case "i32" where Int32(exactly: value.integer) != nil: return .integer(value.integer)
        case "u32" where UInt32(exactly: value.integer) != nil: return .integer(value.integer)
        case "f32" where Float(value.number).isFinite: return .number(Double(Float(value.number)))
        case "f64" where value.number.isFinite: return .number(value.number)
        case "bytes", "utf8":
            guard value.length <= Wire.maxBytes else { throw Failure.limit }
            var bytes = Data()
            if value.length > 0 {
                guard let address = unsafe value.address else { throw Failure.malformed }
                bytes = unsafe Data(bytes: address, count: Int(value.length))
            }
            if function.result == "bytes" {
                return .bytes(bytes)
            }
            guard let text = String(data: bytes, encoding: .utf8) else { throw Failure.encoding }
            return .text(text)
        default:
            guard let release = function.release, let destructor = module.functions.firstIndex(where: { $0.id == release }) else { throw Failure.mismatch }
            guard let pointer = unsafe value.address else {
                guard function.nullable == true else { throw Failure.invalid }
                return .null
            }
            guard !owners.values.contains(where: { unsafe $0.pointer == pointer }) else { throw Failure.mismatch }
            let owner = unsafe Owner(type: function.result, pointer: pointer, destructor: destructor, parents: parents)
            guard function.sized != true || value.length <= 64 * 1_024 * 1_024 else {
                try destroy(owner)
                throw Failure.limit
            }
            let id = UUID()
            owners[id] = owner
            order.append(id)
            spans[id] = Span(owner: id, offset: 0, length: function.sized == true ? Int(value.length) : nil, writable: function.writable == true)
            return .reference(id)
        }
    }
}
#endif
