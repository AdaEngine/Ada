import AgentRuntime
import AnyLanguageModel
import Foundation
import PluginSDK
import Protocols
import SloppyRuntime

struct PlanProvider: ModelProvider {
    let id = "playground"
    let supportedModels: [String]
    let bridge: Bridge

    func createLanguageModel(for modelName: String) async throws -> any LanguageModel {
        guard supportedModels.contains(modelName) else { throw TurnError.unavailable }
        return PlanLanguageModel(bridge: bridge)
    }
}

/// The local edge retains the Responses transport and streams text deltas directly to the tab.
/// Only the final snapshot is handed back to RuntimeSystem.
struct PlanLanguageModel: LanguageModel {
    typealias UnavailableReason = Never
    let bridge: Bridge

    func respond<Content: Generable>(
        within session: LanguageModelSession,
        to prompt: Prompt,
        generating type: Content.Type,
        includeSchemaInPrompt: Bool,
        options: GenerationOptions
    ) async throws -> LanguageModelSession.Response<Content> {
        guard type == String.self, let delegate = session.toolExecutionDelegate else { throw TurnError.unavailable }
        try await bridge.begin()
        var entries: [Transcript.Entry] = []
        while true {
            try Task.checkCancellation()
            let step = try await bridge.next()
            if step.calls.isEmpty {
                let content = GeneratedContent(step.text)
                return LanguageModelSession.Response(
                    content: try Content(content), rawContent: content, transcriptEntries: ArraySlice(entries)
                )
            }
            let calls = try step.calls.map {
                Transcript.ToolCall(id: $0.id, toolName: $0.function.name, arguments: try GeneratedContent(json: $0.function.arguments))
            }
            entries.append(.toolCalls(Transcript.ToolCalls(calls)))
            for call in calls {
                await delegate.didGenerateToolCalls([call], in: session)
                let decision = await delegate.toolCallDecision(for: call, in: session)
                guard case .provideOutput(let segments) = decision else { throw TurnError.interrupted }
                let output = Transcript.ToolOutput(id: call.id, toolName: call.toolName, segments: segments)
                await delegate.didExecuteToolCall(call, output: output, in: session)
                entries.append(.toolOutput(output))
            }
            try await bridge.record(step)
        }
    }

    func streamResponse<Content: Generable>(
        within session: LanguageModelSession,
        to prompt: Prompt,
        generating type: Content.Type,
        includeSchemaInPrompt: Bool,
        options: GenerationOptions
    ) -> sending LanguageModelSession.ResponseStream<Content> {
        let stream = AsyncThrowingStream<LanguageModelSession.ResponseStream<Content>.Snapshot, any Error> { continuation in
            let task = Task {
                do {
                    let response = try await respond(
                        within: session, to: prompt, generating: type, includeSchemaInPrompt: includeSchemaInPrompt, options: options
                    )
                    continuation.yield(.init(content: response.content.asPartiallyGenerated(), rawContent: response.rawContent))
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
        return LanguageModelSession.ResponseStream(stream: stream)
    }
}

@main
struct Host {
    static func main() async throws {
        let start = try await Wire.read(Start.self)
        let bridge = try Bridge(start)
        let provider = PlanProvider(supportedModels: [start.model], bridge: bridge)
        let runtime = SloppyRuntimeBootstrap.makeSystem(
            modelProvider: provider, memoryStore: InMemoryMemoryStore(), configuration: .init(defaultModel: start.model)
        )
        await runtime.setChannelToolAllowList(channelId: start.channel, toolIDs: Set(start.names))
        _ = await runtime.postMessage(
            channelId: start.channel,
            request: ChannelMessageRequest(userId: "creator", content: await bridge.goal, model: start.model),
            onResponseChunk: { _ in !Task.isCancelled },
            toolInvoker: { request in await bridge.invoke(request) },
            forceInlineResponse: true,
            nativeLoopConfig: NativeAgentLoopConfig(enforceToolRoundLimit: false, maxOutputTokens: 16_384),
            nativeLoopOutcomeHandler: { result in await bridge.finish(result) }
        )
        try Wire.send(["kind": await bridge.status])
    }
}
