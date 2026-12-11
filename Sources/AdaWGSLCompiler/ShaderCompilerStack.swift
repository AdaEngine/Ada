#if canImport(Darwin)
import Darwin
import Dispatch
import Foundation
import Synchronization
#endif

/// Keeps SAGA's recursive shader compilation off Apple's small executor stacks.
package enum ShaderCompilerStack {
    package static func run<Value: Sendable>(_ compile: @escaping @Sendable () throws -> Value) throws -> Value {
        #if canImport(Darwin)
        // Debug builds use large parser frames even for valid, moderately nested shaders.
        // The compiler still enforces its own nesting and work limits on the larger stack.
        let stackSize = 8 * 1024 * 1024
        if Darwin.pthread_get_stacksize_np(Darwin.pthread_self()) < stackSize {
            try Task.checkCancellation()
            let job = CompilationJob<Value>()
            let thread = Thread {
                let result = Result(catching: compile)
                job.result.withLock { $0 = result }
                job.finished.signal()
            }
            thread.name = "AdaEngine shader compiler"
            thread.stackSize = stackSize
            thread.start()

            // These entry points are synchronous. The worker does not call renderer or actor-isolated code.
            job.finished.wait()
            try Task.checkCancellation()
            guard let result = job.result.withLock({ $0 }) else {
                throw CompilationError.missingResult
            }
            return try result.get()
        }
        #endif
        return try compile()
    }

    #if canImport(Darwin)
    private final class CompilationJob<Value: Sendable>: Sendable {
        let finished = DispatchSemaphore(value: 0)
        let result = Mutex<Result<Value, any Error>?>(nil)
    }

    private enum CompilationError: Error {
        case missingResult
    }
    #endif
}
