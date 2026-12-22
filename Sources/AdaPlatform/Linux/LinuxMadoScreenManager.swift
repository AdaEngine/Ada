#if os(Linux)
@_spi(Internal) import AdaUI
import Mado
import Math
import Synchronization

final class LinuxMadoScreenManager: ScreenManager {
    private let screens: Mutex<[LinuxMadoScreen]>

    init(_ monitors: [Monitor]) {
        screens = Mutex(monitors.map(LinuxMadoScreen.init))
    }

    func getMainScreen() -> Screen? {
        let screens = screens.withLock { $0 }
        return (screens.first { $0.monitor.isPrimary } ?? screens.first).map(makeScreen)
    }

    func getScreens() -> [Screen] { screens.withLock { $0 }.map(makeScreen) }

    func screen(for monitor: Monitor) -> Screen {
        let native = screens.withLock { screens in
            if let screen = screens.first(where: { $0.monitor == monitor }) {
                return screen
            }
            let screen = LinuxMadoScreen(monitor)
            screens.append(screen)
            return screen
        }
        return makeScreen(from: native)
    }

    func getScreenScale(for screen: Screen) -> Float {
        (screen.systemScreen as? LinuxMadoScreen).map { Float($0.monitor.scaleFactor) } ?? 1
    }

    func getSize(for screen: Screen) -> Size {
        guard let monitor = (screen.systemScreen as? LinuxMadoScreen)?.monitor else {
            return .zero
        }
        return Size(width: Float(monitor.size.width), height: Float(monitor.size.height))
    }

    func getBrightness(for _: Screen) -> Float { 1 }
    func makeScreen(from systemScreen: SystemScreen) -> Screen { Screen(systemScreen: systemScreen, screenManager: self) }
}

private final class LinuxMadoScreen: SystemScreen, Sendable {
    let monitor: Monitor

    init(_ monitor: Monitor) {
        self.monitor = monitor
    }
}
#endif
