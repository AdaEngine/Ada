#if os(Windows)
import AdaApp
import AdaECS
import AdaInput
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
        world
            .addPlugin(MainSchedulerPlugin())
            .addPlugin(InputPlugin(actions: []))
            .addPlugin(AppPlatformPlugin())
        world.insertResource(ApplicationFramePacing(maximumFramesPerSecond: 1))
        try await world.build()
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

        let updates = AsyncStream<Void>.makeStream(bufferingPolicy: .bufferingNewest(1))
        var consumedKey = false
        world.onPlaytestSimulationMeasured = { _ in
            consumedKey = consumedKey || world.main.getResource(Input.self)?.isKeyPressed(.a) == true
            updates.continuation.yield(())
        }
        let runner = Task {
            defer { updates.continuation.finish() }
            try await application.run(world)
        }
        defer {
            world.onPlaytestSimulationMeasured = nil
            application.terminate()
            runner.cancel()
        }

        var frames = updates.stream.makeAsyncIterator()
        try #require(await frames.next(isolation: MainActor.shared) != nil)
        try await Task.sleep(for: .milliseconds(200))
        let aKey = WPARAM(0x41)
        let aScanCodeAndRepeatCount = LPARAM((0x1E << 16) | 1)
        try #require(unsafe PostMessageW(systemWindow.hwnd, UINT(WM_KEYDOWN), aKey, aScanCodeAndRepeatCount))
        try await Task.sleep(for: .milliseconds(600))
        #expect(consumedKey, "The HWND key event should reach an Ada update before the 1 Hz frame deadline")

        application.terminate()
        try await runner.value
    }
}
#endif
