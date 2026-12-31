#if (os(Windows) || os(Linux)) && arch(x86_64)
import AdaScripting
import Foundation

/// A VM handle is minted by Studio, scoped to this session and mapped to
/// one particular helper. A restarted helper cannot recover old bindings.
actor EditorSystemNative {
    typealias Value = AdaScriptSystemValue
    typealias Wire = EditorNativeProtocol
    typealias Failure = EditorSystemError

    private struct Binding {
        let module: String
        let remote: UUID
        let owner: UUID
    }

    private var connections: [String: EditorNativeConnection] = [:]
    private var references: [UUID: Binding] = [:]
    private var waiters: [CheckedContinuation<Void, Never>] = []
    private var busy = false
    private var closed = false

    private func reserve() async {
        if busy {
            await withCheckedContinuation { waiters.append($0) }
        } else { busy = true }
    }

    private func next() {
        if waiters.isEmpty {
            busy = false
        } else { waiters.removeFirst().resume() }
    }

    func close() async {
        closed = true
        await reserve()
        defer { next() }
        references.removeAll()
        let helpers = Array(connections.values)
        connections.removeAll()
        await withTaskGroup(of: Void.self) { tasks in
            for helper in helpers { tasks.addTask { await helper.close() } }
        }
    }

    func execute(_ job: EditorSystemJob) async throws -> Value {
        await reserve()
        defer { next() }
        guard !closed, job.access.signed != nil else { throw Failure.denied }
        try await job.access.check()
        let args = job.arguments
        if let name = args[0].string {
            guard let module = job.access.manifest.modules?.first(where: { $0.id == name }) else { throw Failure.denied }
            if job.operation == "native.open" {
                if connections[name] == nil {
                    guard connections.count < 4 else { throw Failure.limit }
                    connections[name] = try await EditorNativeConnection.open(job, module: name)
                }
                return .bool(true)
            }
            guard job.operation == "native.call", let id = args[1].string, let values = args[2].array,
                  let function = module.functions.first(where: { $0.id == id }),
                  !module.functions.contains(where: { $0.release == id }) else { throw Failure.denied }
            guard function.arguments.count == values.count else { throw Failure.wrongType }
            let arguments: [Wire.Value] = try values.map {
                if case .reference(let handle) = $0 {
                    guard let binding = references[handle] else { throw Failure.expired }
                    guard binding.module == name else { throw Failure.wrongType }
                    return .reference(binding.remote)
                }
                return try Wire.Value($0)
            }
            return try await perform(.call(id, arguments), module: name)
        }
        guard case .reference(let id) = args[0], let binding = references[id] else { throw Failure.expired }
        let target = binding.remote
        let name = binding.module
        switch job.operation {
        case "native.read":
            return try await perform(.read(target, try integer(args[1]), try integer(args[2])), module: name)
        case "native.write":
            guard let bytes = args[2].data, bytes.count <= Wire.maxBytes else { throw Failure.limit }
            return try await perform(.write(target, try integer(args[1]), bytes), module: name)
        case "native.subview":
            guard case .bool(let writable) = args[3] else { throw Failure.wrongType }
            let view = Wire.Command.subview(target, try integer(args[1]), try integer(args[2]), writable)
            return try await perform(view, module: name, owner: binding.owner)
        case "native.release":
            guard id == binding.owner else { throw Failure.denied }
            let result = try await perform(.release(target), module: name)
            references = references.filter { $0.value.owner != id }
            return result
        default: throw Failure.denied
        }
    }

    private func integer(_ value: Value) throws -> Int64 {
        guard let number = value.integer, number >= 0 else { throw Failure.bounds }
        return number
    }

    private func perform(_ command: Wire.Command, module: String, owner: UUID? = nil) async throws -> Value {
        guard let worker = connections[module] else { throw Failure.closed }
        let response: Wire.Reply
        do {
            response = try await worker.exchange(command)
        } catch {
            if EditorSystemError(error) != .limit {
                connections[module] = nil
                references = references.filter { $0.value.module != module }
            }
            throw error
        }
        switch response {
        case .failure(let code): throw Failure(rawValue: code) ?? .malformed
        case .result(.reference(let remote)):
            guard references.count < 1_024 else { throw Failure.limit }
            let id = UUID()
            references[id] = Binding(module: module, remote: remote, owner: owner ?? id)
            return .reference(id)
        case .result(let value): return value.detached
        }
    }
}
#endif
