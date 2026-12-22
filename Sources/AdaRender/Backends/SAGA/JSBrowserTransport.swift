//
//  JSBrowserTransport.swift
//  AdaEngine
//

#if SAGA_WEBGPU && canImport(SAGAWebHost) && canImport(JavaScriptKit)
    import JavaScriptKit
    import SAGATypes
    import SAGAWebHost

    /// Sends SAGA opcode packets to the page's JavaScript WebGPU host (`host.handle(Uint8Array)`).
    struct JSBrowserTransport: BrowserTransport, @unchecked Sendable {
        let host: JSObject

        func send(_ bytes: [UInt8]) async throws -> [UInt8] {
            try await reply(to: host.handle?(JSTypedArray<UInt8>(bytes)))
        }

        func send(_ bytes: [UInt8], onSubmitted: @escaping @Sendable () -> Void) async throws -> [UInt8] {
            let callback = JSOneshotClosure { _ in
                onSubmitted()
                return .undefined
            }
            defer { callback.release() }
            return try await reply(to: host.handle?(JSTypedArray<UInt8>(bytes), callback))
        }

        private func reply(to response: JSValue?) async throws -> [UInt8] {
            guard let pending = response?.object, let promise = JSPromise(pending) else {
                throw GPUError.backendFailure("SAGA browser host returned no promise")
            }
            let reply: JSValue = try await withCheckedThrowingContinuation { continuation in
                // Both promise branches share one Swift callback. The branch that runs
                // releases it even when the other branch is never called.
                let settle = JSOneshotClosure { arguments in
                    if arguments[0].boolean == true {
                        continuation.resume(returning: arguments[1])
                    } else {
                        continuation.resume(throwing: GPUError.backendFailure(arguments[1].description))
                    }
                    return .undefined
                }
                guard let fulfilled = settle.bind?(JSValue.undefined, true),
                      let rejected = settle.bind?(JSValue.undefined, false),
                      let then: ((any ConvertibleToJSValue...) -> JSValue) = promise.jsObject.then else {
                    settle.release()
                    continuation.resume(throwing: GPUError.backendFailure("SAGA browser host promise is not callable"))
                    return
                }
                _ = then(fulfilled, rejected)
            }
            guard let array = JSTypedArray<UInt8>(from: reply) else {
                throw GPUError.backendFailure("SAGA browser host returned a non-byte reply")
            }
            return array.withUnsafeBytes { unsafe Array($0) }
        }
    }
#endif
