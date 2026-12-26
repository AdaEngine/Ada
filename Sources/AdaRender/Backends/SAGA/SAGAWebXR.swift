#if os(WASI) && SAGA_WEBGPU && canImport(SAGAWebHost)
import SAGACore
import SAGATypes
import Synchronization

/// Only publish a complete mono preview or stereo pair to the browser.
package final class WebXRSubmission: Sendable {
    private let results: Mutex<[Bool?]>

    package init(_ targets: [RenderTexture]) {
        results = Mutex(Array(repeating: nil, count: targets.count))
        for (index, target) in targets.enumerated() {
            target.immersiveSubmission = { [self] succeeded in
                results.withLock { $0[index] = ($0[index] ?? true) && succeeded }
            }
        }
    }

    var complete: Bool { results.withLock { !$0.isEmpty && $0.allSatisfy { $0 == true } } }
}

extension RenderEngine {
    @MainActor
    package func presentWebXR(_ targets: [RenderTexture], submission: WebXRSubmission) async throws {
        guard let device = renderDevice as? SAGARenderDevice else { throw GPUError.unsupported("Missing WebXR device") }
        let context = device.context
        let textures = try targets.map { target in
            guard let texture = target.gpuTexture as? SAGAGPUTexture, texture.context === context else {
                throw GPUError.validation("Invalid WebXR target")
            }
            return texture
        }
        try await withCheckedThrowingContinuation { (completion: CheckedContinuation<Void, any Error>) in
            context.queue.enqueue(onUnavailable: { completion.resume(throwing: GPUError.backendFailure("WebXR device lost")) }) { saga in
                do {
                    await context.queue.waitForOrderedRetirement()
                    guard submission.complete else { throw GPUError.backendFailure("Incomplete WebXR frame") }
                    for texture in textures {
                        try await saga.present(texture.slot.get()).wait()
                    }
                    completion.resume()
                } catch {
                    completion.resume(throwing: error)
                }
            }
        }
    }
}
#endif
