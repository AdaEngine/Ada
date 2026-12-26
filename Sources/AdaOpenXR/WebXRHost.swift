#if os(WASI)
import _CJavaScriptKit
import JavaScriptEventLoop
import JavaScriptKit

/// Entry point for the standalone browser room. The page owns frame scheduling.
@MainActor
public enum WebXRBrowser {
    public static func launch(_ body: @escaping @MainActor () async throws -> Void) {
        JavaScriptEventLoop.installGlobalExecutor()
        Task { @MainActor in
            do {
                try await body()
            } catch {
                print("WebXRRoom: \(error)")
                _ = JSObject.global.__adaWebXR.object?.fail?(String(describing: error))
            }
        }
        swjs_unsafe_event_loop_yield()
    }

    static func run(_ draw: (XRTrackedFrame?) async throws -> Void) async throws {
        guard let driver = JSObject.global.__adaWebXR.object, driver.next.function != nil else {
            throw OpenXRFailure(description: "WebXRRoom needs the browser driver from export-web.")
        }
        while !Task.isCancelled {
            // A new request also commits the preceding frame. There is only one outstanding draw.
            let snapshot: XRTrackedFrame? = await withCheckedContinuation { continuation in
                let receive = JSOneshotClosure { values in
                    continuation.resume(returning: values.first.flatMap(XRTrackedFrame.init))
                    return .undefined
                }
                _ = driver.next?(receive)
            }
            try await draw(snapshot)
        }
    }
}
#endif
