#if ADA_OPENXR
import SAGACore
import SAGATypes
import SAGAVulkan
import Synchronization

package enum ImmersiveRenderError: Error {
    case rendererAlreadyRunning, invalidTexture, unavailableDevice, incompleteStereoPair
}

package final class StereoSubmission: Sendable {
    private let eyes = Mutex<[Bool?]>([nil, nil])

    package init(_ targets: [RenderTexture]) {
        for (index, target) in targets.enumerated() {
            target.immersiveSubmission = { [self] succeeded in
                eyes.withLock { $0[index] = ($0[index] ?? true) && succeeded }
            }
        }
    }

    var complete: Bool { eyes.withLock { $0 == [true, true] } }
}

extension RenderEngine {
    /// Wait for both native transfers before returning image ownership to the compositor.
    @MainActor
    package func transferStereo(_ targets: [RenderTexture], submission: StereoSubmission, left: UInt64, right: UInt64) async throws {
        guard targets.count == 2, let device = renderDevice as? SAGARenderDevice else {
            throw ImmersiveRenderError.unavailableDevice
        }
        let context = device.context
        let textures = try targets.map { target in
            guard let texture = target.gpuTexture as? SAGAGPUTexture, texture.context === context else {
                throw ImmersiveRenderError.invalidTexture
            }
            return texture
        }
        try await withCheckedThrowingContinuation { (completion: CheckedContinuation<Void, any Error>) in
            context.queue.enqueue(onUnavailable: { completion.resume(throwing: ImmersiveRenderError.unavailableDevice) }) { saga in
                do {
                    await context.queue.waitForOrderedRetirement()
                    guard submission.complete, context.errorLog.all.isEmpty else {
                        throw ImmersiveRenderError.incompleteStereoPair
                    }
                    let uses = try textures.map { try NativePass.Use($0.slot.get(), .read) }
                    let pass = NativePass(label: "OpenXR stereo transfer", uses: uses) { native in
                        guard let vk = native as? VulkanNativePassContext else { throw ImmersiveRenderError.unavailableDevice }
                        try vk.copyColor(uses[0].resource, intoAttachment: left)
                        try vk.copyColor(uses[1].resource, intoAttachment: right)
                    }
                    _ = try await saga.submitCommands([.native(pass)]).wait()
                    completion.resume()
                } catch {
                    completion.resume(throwing: error)
                }
            }
        }
    }
}
#endif
