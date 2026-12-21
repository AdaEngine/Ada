#if os(macOS)
import AdaEngine
import AdaMCPCore
import Foundation
import MCP

/// Studio subscribes only while the Performance panel is visible. Recording
/// and trace collection stay in the process that owns the game's world.
enum WindowProfileCommand: Codable {
    case subscribe, unsubscribe, cancel, stop
    case record(delay: Double, duration: Int)
    case select(String?)
}

struct WindowProfileSnapshot: Codable {
    let target: AdaMCPPerformanceTarget
    let physics: [PhysicsPerformanceSnapshot]
    let scheduledStart: Date?
    let active: Value?
    let captures: [Value]
    let selected: String?
    let capture: Value?
    let error: String?
}

@MainActor
final class WindowPlayPerformance {
    private let model = EditorPerformanceModel()
    private var sentCapture: String?
    private var announcedTarget: String?

    static func install(in worlds: AppWorlds) {
        let recorder = AdaMCPTraceRecorder(configuration: .init(continuousRecording: false))
        let active = AdaMCPTraceRecorder.activeGlobalRecorder() ?? (recorder.installAsGlobalTracerIfPossible() ? recorder : nil)
        worlds.insertResource(AdaMCPProfilerResource(profiler: AdaMCPProfiler(traceRecorder: active)))
    }

    func handle(_ command: WindowProfileCommand) {
        switch command {
        case .subscribe:
            sentCapture = nil
            model.appear()
        case .unsubscribe:
            model.disappear()
        case .cancel:
            model.cancelScheduledRecording()
        case .stop:
            model.stopRecording()
        case let .record(delay, duration):
            model.recordingDelaySeconds = delay
            model.recordingDurationSeconds = duration
            model.record()
        case let .select(id):
            sentCapture = nil
            model.selectCapture(id)
        }
    }

    func update(targetID: String?) throws -> WindowPlayMessage? {
        guard let targetID else {
            return nil
        }
        if announcedTarget != targetID {
            model.selectTarget(targetID)
        } else if !model.isVisible {
            return nil
        }
        guard let target = model.target, target.id == targetID else {
            return nil
        }
        let snapshot = WindowProfileSnapshot(
            target: target,
            physics: model.physicsSnapshots,
            scheduledStart: model.scheduledStart,
            active: model.activeCapture,
            captures: model.captures,
            selected: model.selectedCaptureID,
            capture: sentCapture == model.selectedCaptureID ? nil : model.capture,
            error: model.errorMessage
        )
        let data = try JSONEncoder().encode(snapshot)
        announcedTarget = targetID
        sentCapture = model.capture == nil ? nil : model.selectedCaptureID
        return WindowPlayMessage(kind: .profileUpdate, body: data)
    }
}
#endif
