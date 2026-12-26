import AdaEngine
import COpenXR
import SAGAVulkan

struct EyeProjection: CameraProjection {
    let matrix: Transform3D
    let near: Float
    let far: Float
    func makeClipView() -> Transform3D { matrix }
    mutating func updateView(width: Float, height: Float) {}

    init(_ eye: AXEye) {
        let l = Math.tanf(eye.left), r = Math.tanf(eye.right), b = Math.tanf(eye.down), t = Math.tanf(eye.up)
        near = 0.05
        far = 100
        let depth = far / (far - near)
        matrix = Transform3D(
            [2 / (r - l), 0, 0, 0],
            [0, 2 / (t - b), 0, 0],
            [-(r + l) / (r - l), -(t + b) / (t - b), depth, 1],
            [0, 0, -near * depth, 0]
        )
    }
}

extension AXPose {
    var transform: Transform3D {
        Transform3D(
            translation: [position.x, position.y, -position.z],
            rotation: Quat(x: -x, y: -y, z: z, w: w),
            scale: [1, 1, 1]
        )
    }
}

struct OpenXRFailure: Error, CustomStringConvertible {
    let description: String
}

// The main actor owns lifetime. It awaits each synchronous bootstrap or queue callback
// and each blocking wait in sequence. No two calls can access the native session together.
@safe final class Session: VulkanCreationProvider, @unchecked Sendable {
    let handle: OpaquePointer
    var apiVersion: UInt32 { unsafe ax_version(handle) }
    var failure: OpenXRFailure { unsafe OpenXRFailure(description: String(cString: ax_error(handle))) }

    @MainActor
    init(activity: UnsafeMutableRawPointer?) throws {
        guard let value = unsafe ax_alloc() else { throw OpenXRFailure(description: "Cannot allocate OpenXR session") }
        unsafe handle = value
        if unsafe !ax_open(handle, activity) {
            let error = failure
            unsafe ax_close(handle)
            throw error
        }
    }

    func createInstance(_ getProcAddr: UnsafeRawPointer, _ info: UnsafeRawPointer, _ result: UnsafeMutablePointer<UInt>) -> Int32 {
        unsafe ax_instance(handle, getProcAddr, info, result)
    }

    func physicalDevice(instance: UInt) throws -> UInt {
        let physical = unsafe ax_gpu(handle, instance)
        guard physical != 0 else { throw failure }
        return physical
    }

    func createDevice(_ physical: UInt, _ info: UnsafeRawPointer, _ result: UnsafeMutablePointer<UInt>) -> Int32 {
        unsafe ax_device(handle, physical, info, result)
    }

    @concurrent
    func wait() async throws {
        guard unsafe ax_wait(handle) else { throw failure }
    }
}
