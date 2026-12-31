import AdaScriptCompilerCore
import struct Foundation.UUID
import Gravity

/// Only issued after a successful callback. The host rechecks its effective grant before dispatch.
public struct AdaScriptSystemRequest: Sendable, Equatable {
    public let operation: String
    public let arguments: [AdaScriptSystemValue]
    public let ticket: UUID?
}

public struct AdaScriptSystemEvent: Sendable {
    public enum Status: String, Sendable {
        case ready, data, progress, paused, completed, cancelled, failed

        var isTerminal: Bool { self == .completed || self == .cancelled || self == .failed }
    }

    public let ticket: UUID
    public let status: Status
    public let payload: AdaScriptSystemValue
    public let code: String
    public let message: String
    public let http: HTTPResponse?

    /// Only the status and the host's public response metadata cross into the VM.
    public struct HTTPResponse: Sendable {
        public let status: Int
        public let headers: [String: String]

        public init(status: Int, headers: [String: String]) {
            self.status = status
            self.headers = headers
        }
    }

    public init(
        ticket: UUID,
        status: Status,
        payload: AdaScriptSystemValue = .null,
        code: String = "",
        message: String = "",
        http: HTTPResponse? = nil
    ) {
        self.http = http
        self.ticket = ticket
        self.status = status
        self.payload = payload
        self.code = code
        self.message = message
    }
}

/// Access is serialized by the runtime. Never wait for a host service while holding the VM lock.
final class AdaScriptSystemBridge {
    typealias Value = AdaScriptSystemValue
    typealias Operation = AdaScriptSystemOperation

    private struct Job {
        let operation: String
        let box: GSValue
        let root: String
        var sent = false
    }

    private let permissions: Set<AdaScriptToolPermission>
    private var staged: [AdaScriptSystemRequest] = []
    private var pending: [AdaScriptSystemRequest] = []
    private var jobs: [UUID: Job] = [:]
    private var boxes: [UUID: GSValue] { jobs.mapValues(\.box) }
    private var converted = 0

    init(permissions: Set<AdaScriptToolPermission>) {
        self.permissions = permissions
    }

    static var supported: Bool {
        #if os(Windows) || os(macOS) || os(Linux)
        true
        #else
        false
        #endif
    }

    private static var platform: String {
        #if os(Windows)
        "windows"
        #elseif os(macOS)
        "macos"
        #elseif os(Linux)
        "linux"
        #else
        "unavailable"
        #endif
    }

    private static var architecture: String {
        #if arch(x86_64)
        "x64"
        #elseif arch(arm64)
        "arm64"
        #else
        "other"
        #endif
    }

    private static func supports(_ operation: Operation) -> Bool {
        supported && (!operation.signedOnly || (platform != "macos" && architecture == "x64"))
    }

    /// Keep a VM root until the last callback for a ticket. Reuse a bounded set of global slots.
    private func issue(_ operation: String, in vm: GravityVirtualMachine) throws -> UUID {
        let occupied = Set(jobs.values.map(\.root))
        guard let root = (0..<32).lazy.map({ "@ada.job.\($0)" }).first(where: { !occupied.contains($0) }) else {
            throw AdaScriptError.invalidManifest("Too many active system jobs.")
        }
        let id = UUID()
        let box = GSValue(value: AdaScriptSystemBox.wrap(.ticket(id)), in: vm)
        vm.setValue(box, forKey: root)
        jobs[id] = Job(operation: operation, box: box, root: root)
        return id
    }

    private func remove(_ id: UUID, in vm: GravityVirtualMachine) {
        if let job = jobs.removeValue(forKey: id) { vm.setValue(GSValue(nullIn: vm), forKey: job.root) }
    }

    func finish(success: Bool, in vm: GravityVirtualMachine) {
        if success {
            pending.append(contentsOf: staged)
        } else {
            for id in staged.compactMap(\.ticket) { remove(id, in: vm) }
        }
        staged = []
        converted = 0
    }

    func retire(in vm: GravityVirtualMachine) {
        finish(success: false, in: vm)
        pending = []
        for id in Array(jobs.keys) { remove(id, in: vm) }
    }

    func take() -> [AdaScriptSystemRequest] {
        for id in pending.compactMap(\.ticket) { jobs[id]?.sent = true }
        defer { pending = [] }
        return pending
    }

    func receive(_ event: AdaScriptSystemEvent, in vm: GravityVirtualMachine) throws -> GSValue {
        guard let job = jobs[event.ticket], job.sent else { throw AdaScriptError.invalidManifest("Unknown or expired system ticket.") }
        let value = Value.object([
            "ticket": .ticket(event.ticket), "operation": .string(job.operation), "status": .string(event.status.rawValue),
            "payload": event.payload, "code": .string(event.code), "message": .string(event.message),
            "httpStatus": event.http.map { .integer(Int64($0.status)) } ?? .null,
            "headers": .object(event.http?.headers.mapValues(Value.string) ?? [:])
        ])
        return value.make(in: vm, tickets: boxes)
    }

    func consume(_ event: AdaScriptSystemEvent, in vm: GravityVirtualMachine) {
        if event.status.isTerminal { remove(event.ticket, in: vm) }
    }

    func call(_ id: String, arguments: GSValue, registering: Bool, in vm: GravityVirtualMachine) throws -> GSValue {
        guard let operation = Operation.byID[id], Self.supports(operation),
              operation.permissions.allSatisfy(permissions.contains),
              let values = Value.detach(arguments, in: vm)?.array, values.count == operation.parameters.count,
              zip(values, operation.parameters).enumerated().allSatisfy({ index, pair in
                  if pair.0 == .null, ["credential", "stdin"].contains(operation.argumentNames[index]) {
                      return true
                  }
                  return pair.0.matches(pair.1)
              }) else {
            throw AdaScriptError.invalidManifest("Unavailable system operation, missing permission or invalid arguments for \(id).")
        }
        let value: Value
        if let result = pure(operation, values) {
            value = result
        } else {
            guard registering == (id == "speech.register"), staged.count < 16, pending.count + staged.count < 32,
                  values.compactMap(\.ticket).allSatisfy({ jobs[$0] != nil }) else {
                throw AdaScriptError.invalidManifest("System call has no live ticket or exceeds the current callback's authority.")
            }
            let ticket = operation.isJob ? try issue(id, in: vm) : nil
            staged.append(.init(operation: id, arguments: values, ticket: ticket))
            value = ticket.map(Value.ticket) ?? .bool(true)
        }
        converted += value.data?.count ?? 0
        guard converted <= 8 * 1_024 * 1_024 else { throw AdaScriptError.invalidManifest("Byte conversion limit exceeded.") }
        return value.make(in: vm, tickets: boxes)
    }

    private func pure(_ operation: Operation, _ values: [Value]) -> Value? {
        switch operation.id {
        case "system.api": return .integer(5)
        case "system.os": return .string(Self.platform)
        case "system.architecture": return .string(Self.architecture)
        case "system.supports": return .bool(values[0].string.flatMap { Operation.byID[$0] }.map(Self.supports) ?? false)
        case "json.parse", "json.encode": return AdaScriptSystemJSON.convert(operation.id, values[0])
        default: return operation.family == "bytes" ? Value.convertBytes(operation.id, values) : nil
        }
    }

    /// API 5 has a different network surface and no gallery controller.
    static let prelude: String = {
        var classes = ""
        var properties = ""
        var initialization = ""
        for (family, operations) in Operation.families.sorted(by: { $0.key < $1.key }) {
            let type = "__AdaSystem_" + family
            properties += "var \(family);\n"
            initialization += "\(family) = \(type)(host);\n"
            classes += "class \(type) { var __host; func init(host) { __host = host; }\n"
            for operation in operations {
                let arguments = operation.parameters.indices.map { "p\($0)" }.joined(separator: ", ")
                classes += "func \(operation.name)(\(arguments)) { return __host.systemCall(\"\(operation.id)\", [\(arguments)]); }\n"
            }
            classes += "}\n"
        }
        return classes + """
            class __AdaSystemContext {
                var __host;
                \(properties)
                func init(host) { __host = host; \(initialization) }
                func addPanel(id, title, location, ui) { return __host.addPanel(id, title, location, ui); }
            }
            func __ada_make_context(host) { return __AdaSystemContext(host); }
            """
    }()
}
