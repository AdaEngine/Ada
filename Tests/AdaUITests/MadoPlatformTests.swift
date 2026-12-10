#if os(Windows)
import AdaApp
import AdaECS
@_spi(Internal) @testable import AdaPlatform
import AdaRender
@_spi(Internal) import AdaUI
import Foundation
import Math
import Testing
import WinSDK

@Suite("Mado desktop platform", .serialized)
@MainActor
struct MadoPlatformTests {
    @Test(.enabled(if: ProcessInfo.processInfo.environment["ADAENGINE_MADO_WINDOW_TESTS"] == "1"))
    func standaloneWindowsUseMado() async throws {
        try RenderEngine.setupRenderEngine()
        let world = AppWorlds(main: World())
        AppPlatformPlugin().setup(in: world)
        let application = try #require(Application.shared)
        let window = UIWindow(
            frame: Rect(x: 0, y: 0, width: 640, height: 480),
            configuration: .init(title: "AdaEngine Mado test", minimumSize: Size(width: 100, height: 100)),
            windowManager: application.windowManager
        )
        defer { window.close() }

        let systemWindow = try #require(window.systemWindow as? WindowsSystemWindow)
        var className = [WCHAR](repeating: 0, count: 256)
        let capacity = Int32(className.count)
        let length = unsafe GetClassNameW(systemWindow.hwnd, &className, capacity)
        try #require(length > 0)
        #expect(String(decoding: className.prefix(Int(length)), as: UTF16.self).hasPrefix("Mado."),
                "The production window must belong to Mado")
        #expect(application.windowManager.windows[window.id] === window)
        #expect(systemWindow.size == Size(width: 640, height: 480))
    }
}
#endif
