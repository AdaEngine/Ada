import Foundation

/// Turns the editor's per-frame camera samples into at most 15 presence messages per second.
struct EditorSessionPresencePublisher {
    private var last: EditorSessionPresence?
    private var lastSentAt: TimeInterval?
    private var sequence = 0

    mutating func sample(
        scene: String, camera: EditorSessionCamera, selected: String?, playing: Bool, at now: TimeInterval
    ) -> EditorSessionPresence? {
        var current = EditorSessionPresence(
            scene: scene,
            camera: playing && last?.scene == scene ? last?.camera ?? camera : camera,
            selected: selected,
            playing: playing,
            sequence: sequence
        )
        guard current.isValid, current != last,
              now - (lastSentAt ?? -.infinity) >= 1.0 / 15,
              sequence < EditorSessionMessage.maximumRevision else { return nil }
        sequence += 1
        current.sequence = sequence
        last = current
        lastSentAt = now
        return current
    }
}
