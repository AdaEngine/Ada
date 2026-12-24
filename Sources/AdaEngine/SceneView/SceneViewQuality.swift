import AdaECS
import Synchronization

/// Local editing policy. A SceneView without a source retains its previous behavior.
@_spi(AdaEngine)
public struct SceneViewQuality: Sendable, Equatable {
    public enum Mode: String, Sendable, CaseIterable {
        case auto = "Auto"
        case performance = "Performance"
        case balanced = "Balanced"
        case cinematic = "Cinematic"
    }

    public var mode: Mode
    public var target: Int

    public init(mode: Mode = .auto, target: Int = 60) {
        self.mode = mode
        self.target = [60, 90, 120].contains(target) ? target : 60
    }

    var frameBudget: Double {
        switch mode {
        case .auto: 1 / Double(target)
        case .performance: 1 / 120
        case .balanced: 1 / 75
        case .cinematic: 0
        }
    }

    var steps: ClosedRange<Int> {
        switch mode {
        case .auto: 4...8
        case .performance: 4...6
        case .balanced: 6...8
        case .cinematic: 8...8
        }
    }
}

@_spi(AdaEngine)
public final class SceneViewQualitySource: Resource, Sendable {
    private let preference: @MainActor @Sendable () -> SceneViewQuality?
    private let latest = Mutex<(quality: SceneViewQuality?, aspect: Float)>((nil, 1))
    public var current: (quality: SceneViewQuality?, aspect: Float) { latest.withLock { $0 } }

    @MainActor func read(aspect: Float) -> SceneViewQuality? {
        let value = preference()
        latest.withLock { $0 = (value, aspect) }
        return value
    }

    public init(_ read: @escaping @MainActor @Sendable () -> SceneViewQuality?) {
        preference = read
    }
}
