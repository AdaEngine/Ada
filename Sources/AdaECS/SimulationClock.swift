import AdaUtils

/// Task-scoped clock override for offline simulation and frame capture.
/// Child schedulers inherit the step; an explicitly supplied scheduler step takes precedence.
public enum SimulationClock {
    @TaskLocal public static var fixedDeltaTime: AdaUtils.TimeInterval?

    package enum PlaytestFrame: Sendable {
        case update(AdaUtils.TimeInterval)
        case step

        var deltaTime: AdaUtils.TimeInterval {
            switch self {
            case let .update(delta): delta
            case .step: 1 / 60
            }
        }
    }

    @TaskLocal package static var playtestFrame: PlaytestFrame?
}
