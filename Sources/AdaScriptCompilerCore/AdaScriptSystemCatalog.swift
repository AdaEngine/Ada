/// A single signature table drives the restricted VM, project checker and language tools.
public struct AdaScriptSystemOperation: Sendable {
    public let family: String
    public let name: String
    public let parameters: [AdaScriptType]
    public let result: AdaScriptType
    public let permissions: [AdaScriptToolPermission]
    public let argumentNames: [String]
    public var id: String { family + "." + name }
    public var isJob: Bool { result == Self.ticket }
    public var signedOnly: Bool { permissions.contains(.native) || permissions.contains(.speech) }

    public var member: AdaScriptMemberType {
        let arguments = zip(argumentNames, parameters).map { "\($0): \($1.displayName)" }.joined(separator: ", ")
        let hosts = signedOnly ? "Windows and Linux x64, signed package" : "Windows, Linux and macOS"
        let access = permissions.isEmpty ? "no additional permission" : "requires " + permissions.map(\.rawValue).joined(separator: " + ")
        return .init(
            type: result,
            callable: .init(parameters: parameters, returnType: result),
            detail: "\(id)(\(arguments)) -> \(result.displayName) · Studio API 5 · \(hosts) · \(access)",
            insertText: "\(name)(\(argumentNames.joined(separator: ", ")))",
            kind: .method
        )
    }

    private static let bytes = AdaScriptType.named("Bytes")
    private static let ticket = AdaScriptType.named("Ticket")
    private static let handle = AdaScriptType.named("NativeHandle")
    private static let map = AdaScriptType.map(key: .string, value: .any)

    private init(
        _ family: String,
        _ signature: String,
        _ parameters: [AdaScriptType],
        _ result: AdaScriptType,
        _ permissions: AdaScriptToolPermission...
    ) {
        self.family = family
        let parts = signature.split(separator: " ").map(String.init)
        self.name = parts[0]
        self.argumentNames = Array(parts.dropFirst())
        self.parameters = parameters
        self.result = result
        self.permissions = permissions
    }

    public static let all: [Self] = [
        .init("system", "os", [], .string),
        .init("system", "architecture", [], .string),
        .init("system", "api", [], .int),
        .init("system", "supports operation", [.string], .bool),
        .init("system", "cancel job", [ticket], .bool),
        .init("json", "parse text", [.string], map),
        .init("json", "encode value", [.any], map),
        .init("bytes", "of values", [.list(.int)], bytes),
        .init("bytes", "utf8 text", [.string], bytes),
        .init("bytes", "text data", [bytes], .string),
        .init("bytes", "size data", [bytes], .int),
        .init("bytes", "concat first second", [bytes, bytes], bytes),
        .init("bytes", "slice data offset count", [bytes, .int, .int], bytes),
        .init("bytes", "find data byte start", [bytes, .int, .int], .int),
        .init("bytes", "read data offset width order", [bytes, .int, .int, .string], .int),
        .init("bytes", "pack value width order", [.int, .int, .string], bytes),
        .init("files", "list root path cursor limit", [.string, .string, .string, .int], ticket, .workspaceRead),
        .init("files", "stat root path", [.string, .string], ticket, .workspaceRead),
        .init("files", "readText root path", [.string, .string], ticket, .workspaceRead),
        .init("files", "read root path", [.string, .string], ticket, .workspaceRead),
        .init("files", "range root path offset count", [.string, .string, .int, .int], ticket, .workspaceRead),
        .init("files", "stream root path", [.string, .string], ticket, .workspaceRead),
        .init("files", "mkdir root path", [.string, .string], ticket, .workspaceWrite),
        .init("files", "writeText root path text", [.string, .string, .string], ticket, .workspaceWrite),
        .init("files", "write root path data", [.string, .string, bytes], ticket, .workspaceWrite),
        .init("files", "copy root path destination", [.string, .string, .string], ticket, .workspaceRead, .workspaceWrite),
        .init("files", "move root path destination", [.string, .string, .string], ticket, .workspaceWrite, .workspaceDelete),
        .init("files", "replace root path data", [.string, .string, bytes], ticket, .workspaceWrite, .workspaceDelete),
        .init("files", "remove root path", [.string, .string], ticket, .workspaceDelete),
        .init("network", "getJSON endpoint credential", [.string, .string], ticket, .network),
        .init("network", "postJSON endpoint body credential", [.string, .any, .string], ticket, .network),
        .init("network", "streamJSON endpoint body credential", [.string, .any, .string], ticket, .network),
        .init("network", "getText endpoint credential", [.string, .string], ticket, .network),
        .init("network", "getBytes endpoint credential", [.string, .string], ticket, .network),
        .init("network", "download endpoint root path credential", [.string, .string, .string, .string], ticket, .network, .workspaceWrite),
        .init("network", "pause job", [ticket], ticket, .network),
        .init("network", "resume job", [ticket], ticket, .network),
        .init("process", "run program arguments stdin", [.string, .list(.string), bytes], ticket, .process),
        .init("process", "spawn program arguments", [.string, .list(.string)], ticket, .process),
        .init("process", "write child data", [ticket, bytes], ticket, .process),
        .init("process", "closeInput child", [ticket], ticket, .process),
        .init("process", "running child", [ticket], ticket, .process),
        .init("process", "stop child", [ticket], ticket, .process),
        .init("sockets", "connect peer", [.string], ticket, .sockets),
        .init("sockets", "listen peer", [.string], ticket, .sockets),
        .init("sockets", "bind peer", [.string], ticket, .sockets),
        .init("sockets", "send socket data", [ticket, bytes], ticket, .sockets),
        .init("sockets", "sendText socket text", [ticket, .string], ticket, .sockets),
        .init("sockets", "close socket", [ticket], ticket, .sockets),
        .init("native", "open module", [.string], ticket, .native),
        .init("native", "call module function arguments", [.string, .string, .list(.any)], ticket, .native),
        .init("native", "read buffer offset count", [handle, .int, .int], ticket, .native),
        .init("native", "write buffer offset data", [handle, .int, bytes], ticket, .native),
        .init("native", "subview buffer offset count writable", [handle, .int, .int, .bool], ticket, .native),
        .init("native", "release owner", [handle], ticket, .native),
        .init("speech", "register languages format", [.list(.string), .string], .bool, .speech),
        .init("speech", "ready", [], .bool, .speech),
        .init("speech", "preview text", [.string], .bool, .speech),
        .init("speech", "finish text", [.string], .bool, .speech),
        .init("speech", "fail code", [.string], .bool, .speech),
    ]

    public static let byID = Dictionary(uniqueKeysWithValues: all.map { ($0.id, $0) })
    public static let families = Dictionary(grouping: all, by: \.family)

    static func members(panel: AdaScriptMemberType?) -> [String: [String: AdaScriptMemberType]] {
        var result: [String: [String: AdaScriptMemberType]] = [:]
        var context: [String: AdaScriptMemberType] = [:]
        context["addPanel"] = panel
        for (family, operations) in families {
            let type = "$AdaDesktop." + family
            context[family] = .init(type: .named(type), detail: "Studio API 5 · " + family)
            result[type] = Dictionary(uniqueKeysWithValues: operations.map { ($0.name, $0.member) })
        }
        result["$AdaDesktopToolContext"] = context
        return result
    }

    static func issue(on receiver: AdaScriptType, name: String, count: Int, tool: AdaScriptAnnotationSyntax) -> String? {
        let prefix = "$AdaDesktop."
        guard case let .named(type) = receiver, type.hasPrefix(prefix),
              let operation = byID[String(type.dropFirst(prefix.count)) + "." + name] else {
            return nil
        }
        if count != operation.parameters.count {
            return "\(operation.id) expects \(operation.parameters.count) arguments, got \(count)."
        }
        for permission in operation.permissions where !tool.toolValues("permissions").contains(.string(permission.rawValue)) {
            return "\(operation.id) requires the \(permission.rawValue) permission."
        }
        let platforms = tool.toolValues("platforms")
        if operation.signedOnly, platforms.contains(.string("macos")) {
            return "\(operation.id) requires a signed Windows or Linux x64 package."
        }
        if platforms.isEmpty || platforms.contains(.string("ipados")) {
            return "\(operation.id) requires an explicit desktop Studio target."
        }
        return nil
    }
}

public extension AdaScriptAnnotationSyntax {
    var isDesktopTool: Bool {
        name == "tool" && values.contains { $0.label == "api" && $0.value == .number("5") }
    }

    internal func toolValues(_ label: String) -> [AdaScriptAnnotationValue] {
        guard case let .list(values)? = values.first(where: { $0.label == label })?.value else {
            return []
        }
        return values
    }
}
