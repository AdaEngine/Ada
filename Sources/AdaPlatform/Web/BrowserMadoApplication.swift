#if WASM && canImport(Mado)
import AdaApp
import AdaECS
@_spi(Internal) import AdaInput
@_spi(Internal) import AdaUI
import Foundation
import JavaScriptEventLoop
import JavaScriptKit

final class BrowserMadoApplication: Application {
    private let manager: BrowserMadoWindowManager

    override init(argc: Int32, argv: UnsafeMutablePointer<UnsafeMutablePointer<CChar>?>) throws {
        JavaScriptEventLoop.installGlobalExecutor()
        manager = try BrowserMadoWindowManager(screenManager: BrowserScreenManager())
        unsafe try super.init(argc: argc, argv: argv)
        windowManager = manager
        UIWindowManager.setShared(manager)
    }

    override func run(_ appWorlds: AppWorlds) async throws {
        manager.inputRef = appWorlds.main.getRefResource(Input.self)
        defer { manager.requestExit() }
        var pacing = BrowserFramePacing()
        try await appWorlds.update()
        manager.requestFrames()
        for await frame in manager.frames {
            try Task.checkCancellation()
            if frame == .event || pacing.shouldUpdate(
                at: JSObject.global.performance.now().number,
                policy: appWorlds.getResource(ApplicationFramePacing.self)
            ) {
                try await appWorlds.update()
            }
            manager.requestFrames()
        }
    }

    override func terminate() { manager.requestExit() }

    override func openURL(_ url: URL) -> Bool {
        JSObject.global.window.open(url.absoluteString).object != nil
    }

    override func showAlert(_ alert: Alert) {
        let message = [alert.title, alert.message].compactMap { $0 }.joined(separator: "\n\n")
        _ = JSObject.global.window.alert(message)
        alert.buttons.first?.action?()
    }
}
#endif
