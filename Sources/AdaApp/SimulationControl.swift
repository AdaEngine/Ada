import AdaECS
import AdaUtils

public enum SimulationMode: String, Codable, Sendable {
    case running
    case paused
}

public struct SimulationControl: Resource, Codable, Sendable {
    public var mode: SimulationMode
    public var reason: String?
    public var pendingStepCount: Int

    public init(
        mode: SimulationMode = .running,
        reason: String? = nil,
        pendingStepCount: Int = 0
    ) {
        self.mode = mode
        self.reason = reason
        self.pendingStepCount = pendingStepCount
    }
}

struct PlaytestSimulationClock {
    private(set) var isPaused = false
    private var speed: AdaUtils.TimeInterval = 1
    private var previousTick: Double?
    private var pendingSteps = 0

    mutating func configure(paused: Bool, speed: AdaUtils.TimeInterval) {
        self.speed = speed.isFinite ? min(2, max(0.25, speed)) : 1
        if isPaused != paused {
            previousTick = nil
            pendingSteps = 0
        }
        isPaused = paused
    }

    mutating func requestStep() {
        guard isPaused, pendingSteps < Int.max else {
            return
        }
        pendingSteps += 1
    }

    mutating func consumeStep() -> Bool {
        guard pendingSteps > 0 else {
            return false
        }
        pendingSteps -= 1
        return true
    }

    mutating func discardPendingSteps() {
        pendingSteps = 0
    }

    mutating func advance(at timestamp: Double, running: Bool) -> AdaUtils.TimeInterval {
        let lastTick = previousTick
        previousTick = running && timestamp.isFinite ? timestamp : nil
        guard let previousTick, let lastTick else {
            return 0
        }
        return AdaUtils.TimeInterval(max(0, previousTick - lastTick)) * speed
    }
}
