import AgentRuntime
import Foundation
import Protocols

enum Wire {
    // The launcher bounds and frames each write. Keep pipe waits off the cooperative pool.
    static func read<Value: Decodable & Sendable>(_ type: Value.Type) async throws -> Value {
        try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global().async {
                guard let line = readLine(), line.utf8.count <= 4_194_304 else {
                    continuation.resume(throwing: TurnError.interrupted)
                    return
                }
                continuation.resume(with: Result { try JSONDecoder().decode(type, from: Data(line.utf8)) })
            }
        }
    }

    static func send(_ value: some Encodable) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.withoutEscapingSlashes]
        let payload = try encoder.encode(value)
        guard payload.count <= 4_194_304 else { throw TurnError.oversized }
        try FileHandle.standardOutput.write(contentsOf: Data("@ada:".utf8) + payload + Data([10]))
    }
}

struct Step: Decodable, Sendable {
    let calls: [EditorCall]
    let text: String
}

struct Receipt: Decodable, Sendable {
    let callID: String
    let generation: Int
    let output: String
    let failed: Bool
    let images: [String]?
    let feedback: String?
}

actor Bridge {
    private struct Request: Encodable {
        let kind = "model"
        let messages: [Message]
    }

    private var context: Context
    private let names: Set<String>
    private var pending: [String: EditorCall] = [:]
    private var ids: Set<String> = []
    private var receipts: [String: Receipt] = [:]
    private var failures: Set<String> = []
    private var revision: Int
    private var started = false
    private var steps = 0
    private var finished = false
    private(set) var status = "interrupted"
    var goal: String { context.goal.content }

    init(_ start: Start) throws {
        context = try Context(start: start)
        names = Set(start.names)
        revision = start.generation
    }

    func begin() throws {
        guard !started else { throw TurnError.interrupted }
        started = true
    }

    func next() async throws -> Step {
        guard pending.isEmpty else { throw TurnError.interrupted }
        guard steps < 40 else {
            status = "limit"
            throw TurnError.interrupted
        }
        steps += 1
        do {
            try Wire.send(Request(messages: context.request()))
        } catch TurnError.oversized {
            status = "oversized"
            throw TurnError.oversized
        }
        let step = try await Wire.read(Step.self)
        for call in step.calls {
            guard names.contains(call.function.name), ids.insert(call.id).inserted else { throw TurnError.interrupted }
            pending[call.id] = call
        }
        finished = step.calls.isEmpty && !step.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        return step
    }

    func invoke(_ request: ToolInvocationRequest) async -> ToolInvocationResult {
        do {
            guard let id = request.argumentDiagnostics?.toolCallId,
                  let call = pending.removeValue(forKey: id), request.tool == call.function.name else { throw TurnError.interrupted }
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.sortedKeys]
            guard let arguments = String(data: try encoder.encode(request.arguments), encoding: .utf8) else {
                throw TurnError.interrupted
            }
            let key = request.tool + ":" + arguments
            if failures.contains(key) {
                status = "repeated"
                throw TurnError.interrupted
            }
            try Wire.send(["kind": "tool", "id": id])
            let receipt = try await Wire.read(Receipt.self)
            guard receipt.callID == id, receipt.generation >= revision else { throw TurnError.interrupted }
            if receipt.generation != revision { failures.removeAll() }
            revision = receipt.generation
            if receipt.failed { failures.insert(key) }
            receipts[id] = receipt
            return .init(tool: request.tool, ok: !receipt.failed, data: .string(receipt.output))
        } catch {
            return .init(tool: request.tool, ok: false, error: .init(code: "tool_loop_detected", message: "Stopped editor request", retryable: false))
        }
    }

    func record(_ step: Step) throws {
        guard pending.isEmpty, receipts.count == step.calls.count else { throw TurnError.interrupted }
        var messages = [Message(role: "assistant", content: step.text, toolCalls: step.calls)]
        var images: [String] = []
        var diagnostics: String?
        for call in step.calls {
            guard let receipt = receipts.removeValue(forKey: call.id) else { throw TurnError.interrupted }
            messages.append(Message(role: "tool", content: receipt.output, toolCallID: call.id))
            images += receipt.images ?? []
            if let feedback = receipt.feedback { diagnostics = feedback }
        }
        context.record(messages, images: Array(images.suffix(4)), diagnostics: diagnostics)
    }

    func finish(_ outcome: NativeAgentLoopOutcome) {
        if finished && outcome.finishedNaturally && outcome.turnExitReason != .fallbackNoModel { status = "complete" }
    }
}
