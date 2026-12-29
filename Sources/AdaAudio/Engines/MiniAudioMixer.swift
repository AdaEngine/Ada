import miniaudio
import Synchronization
#if os(Android)
import Android
#elseif !os(macOS)
import Foundation
#endif

/// Owns the live graph. The mutex only protects control-side edits. The audio
/// thread reads atomics and miniaudio's graph, never the control-side state.
@unsafe
final class MiniAudioMixer: @unchecked Sendable {
    private struct Transition {
        let startFrame: UInt64
        let duration: Double
        let before: [String: MiniAudioBus.Control]
        let after: [String: MiniAudioBus.Control]
    }

    private final class VoiceRoute: @unchecked Sendable {
        weak var sound: MiniSound?
        let requested: String?

        init(_ sound: MiniSound, requested: String?) {
            self.sound = sound
            self.requested = requested
        }
    }

    @unsafe private struct State: Sendable {
        var configuration = AudioMixerConfiguration()
        var nodes: [String: MiniAudioBus]
        var ordered: [AudioMixerConfiguration.Bus]
        var solo: String?
        var playerGain: [String: Float] = [:]
        var transition: Transition?
        var snapshotStatus: AudioMixerSnapshotStatus?
        var voices: [ObjectIdentifier: VoiceRoute] = [:]
    }

    private let owner: MiniAudioStorage
    private let rootBus: MiniAudioBus
    private let state: Mutex<State>

    init(owner: MiniAudioStorage) throws {
        let rootBus = try MiniAudioBus(owner: owner)
        try rootBus.connect(to: nil)
        self.owner = owner
        self.rootBus = rootBus
        self.state = Mutex(State(nodes: [AudioMixerConfiguration.masterID: rootBus], ordered: try AudioMixerConfiguration().routingOrder()))
    }

    deinit {
        // Disconnect every child while its destination still exists.
        unsafe state.withLock { state in
            for unsafe node in unsafe state.nodes.values {
                unsafe node.disconnect()
            }
        }
    }

    var configuration: AudioMixerConfiguration { state.withLock { $0.configuration } }

    func configure(_ configuration: AudioMixerConfiguration) throws {
        let ordered = try configuration.routingOrder()
        try state.withLock { state in
            guard state.configuration != configuration else {
                return
            }
            var pending: [String: MiniAudioBus] = [:]
            for bus in ordered {
                pending[bus.id] = try state.nodes[bus.id] ?? MiniAudioBus(owner: owner)
            }
            do {
                for bus in ordered {
                    try pending[bus.id]?.connect(to: bus.parent.flatMap { pending[$0] })
                }
                for (id, node) in state.nodes where pending[id] == nil {
                    try node.connect(to: pending[configuration.resolvedBus(id)] ?? rootBus)
                    node.setDirectInputEnabled(true)
                    node.apply(.neutral, playerGain: 1)
                }
            } catch {
                for bus in state.ordered {
                    try? state.nodes[bus.id]?.connect(to: bus.parent.flatMap { state.nodes[$0] })
                }
                throw error
            }
            state.nodes = pending
            state.configuration = configuration
            state.ordered = ordered
            state.transition = nil
            state.snapshotStatus = nil
            if let solo = state.solo, pending[solo] == nil { state.solo = nil }
            for bus in ordered {
                pending[bus.id]?.apply(control(bus.settings), playerGain: state.playerGain[bus.id] ?? 1)
            }
            updateSolo(state)
            state.voices = state.voices.filter { _, voice in
                guard let sound = voice.sound else {
                    return false
                }
                _ = sound.connect(to: pending[configuration.resolvedBus(voice.requested)] ?? rootBus)
                return true
            }
        }
    }

    func route(_ sound: MiniSound, to id: String?) -> Bool {
        state.withLock { state in
            let identity = ObjectIdentifier(sound)
            if state.voices[identity]?.sound !== sound || state.voices[identity]?.requested != id {
                if state.voices.count.isMultiple(of: 64) { state.voices = state.voices.filter { $0.value.sound != nil } }
                state.voices[identity] = VoiceRoute(sound, requested: id)
            }
            let node = state.nodes[state.configuration.resolvedBus(id)]
            return sound.connect(to: node ?? rootBus) && (id == nil || node != nil)
        }
    }

    func hasBus(_ id: String) -> Bool {
        state.withLock { $0.nodes[$0.configuration.resolvedBus(id)] != nil }
    }

    func levels(_ id: String) -> AudioBusLevels? { state.withLock { $0.nodes[id]?.levels } }

    var snapshotStatus: AudioMixerSnapshotStatus? { state.withLock { $0.snapshotStatus } }

    func setPlayerGain(_ gain: Float, for id: String) {
        guard gain.isFinite else {
            return
        }
        state.withLock { state in
            guard let node = state.nodes[id] else {
                return
            }
            let gain = min(1, max(0, gain))
            state.playerGain[id] = gain
            node.apply(node.currentControl, playerGain: gain)
        }
    }

    func setSolo(_ id: String?) {
        state.withLock { state in
            state.solo = id.flatMap { state.nodes[$0] == nil ? nil : $0 }
            updateSolo(state)
        }
    }

    private func updateSolo(_ state: State) {
        var audible = Set<String>()
        for bus in state.ordered {
            if state.solo == nil || bus.id == state.solo || bus.parent.map(audible.contains) == true {
                audible.insert(bus.id)
            }
            state.nodes[bus.id]?.setDirectInputEnabled(audible.contains(bus.id))
        }
    }

    func applySnapshot(_ id: String, duration: Double) throws {
        try state.withLock { state in
            guard duration.isFinite, duration >= 0,
                  let snapshot = state.configuration.snapshots.first(where: { $0.id == id }) else {
                throw AudioMixerConfiguration.ValidationError.invalidSnapshot(id)
            }
            let before = state.nodes.mapValues(\.currentControl)
            let after = snapshot.settings.mapValues(control)
            state.snapshotStatus = .init(id: id, progress: duration == 0 ? 1 : 0)
            if duration == 0 {
                state.transition = nil
                for (id, settings) in after {
                    state.nodes[id]?.apply(settings, playerGain: state.playerGain[id] ?? 1)
                }
            } else {
                state.transition = Transition(
                    startFrame: ma_engine_get_time_in_pcm_frames(owner.enginePtr),
                    duration: duration,
                    before: before,
                    after: after
                )
            }
        }
    }

    func advance() {
        state.withLock { state in
            guard let transition = state.transition else {
                return
            }
            let frame = ma_engine_get_time_in_pcm_frames(owner.enginePtr)
            guard frame >= transition.startFrame else {
                return
            }
            let elapsed = Double(frame - transition.startFrame) / Double(ma_engine_get_sample_rate(owner.enginePtr))
            let fraction = Float(min(1, elapsed / transition.duration))
            for (id, target) in transition.after {
                guard let start = transition.before[id] else { continue }
                let settings = start.interpolated(to: target, fraction: fraction)
                state.nodes[id]?.apply(settings, playerGain: state.playerGain[id] ?? 1)
            }
            if let snapshot = state.snapshotStatus { state.snapshotStatus = .init(id: snapshot.id, progress: fraction) }
            if fraction == 1 { state.transition = nil }
        }
    }

    private func control(_ settings: AudioMixerConfiguration.Settings) -> MiniAudioBus.Control {
        let rate = Float(ma_engine_get_sample_rate(owner.enginePtr))
        let cutoff = settings.isLowPassEnabled ? settings.lowPassCutoffHz : nil
        let coefficient = cutoff.map { 1 - expf(-2 * .pi * $0 / rate) } ?? 1
        let gain: Float = settings.isMuted ? 0 : powf(10, settings.gainDecibels / 20)
        return .init(gain: gain, coefficient: coefficient)
    }
}

/// Each bus has a group for directly attached voices and a processing node that
/// also receives child buses. Separating the inputs lets Solo isolate nested buses.
@unsafe
final class MiniAudioBus: @unchecked Sendable {
    struct Control {
        static let neutral = Self(gain: 1, coefficient: 1)
        var gain: Float
        var coefficient: Float

        func interpolated(to target: Self, fraction: Float) -> Self {
            Self(
                gain: gain + (target.gain - gain) * fraction,
                coefficient: coefficient + (target.coefficient - coefficient) * fraction
            )
        }
    }

    private final class Signal {
        let gain = Atomic<Float>(1)
        let coefficient = Atomic<Float>(1)
        let leftPeak = Atomic<Float>(0)
        let rightPeak = Atomic<Float>(0)
        // Only accessed by miniaudio's single graph consumer.
        var left: Float = 0
        var right: Float = 0
    }

    private static let contextOffset = unsafe MemoryLayout<ma_node_base>.stride
    private let owner: MiniAudioStorage
    private let signal: Signal
    private let table: UnsafeMutablePointer<ma_node_vtable>
    private let node: UnsafeMutableRawPointer
    let input: UnsafeMutablePointer<ma_sound_group>
    private var destination: UnsafeMutableRawPointer?
    private(set) var currentControl = Control.neutral

    init(owner: MiniAudioStorage) throws {
        let signal = Signal()
        let table = UnsafeMutablePointer<ma_node_vtable>.allocate(capacity: 1)
        table.initialize(to: ma_node_vtable(
            onProcess: processMixerBus,
            onGetRequiredInputFrameCount: nil,
            inputBusCount: 1,
            outputBusCount: 1,
            flags: UInt32(MA_NODE_FLAG_CONTINUOUS_PROCESSING.rawValue | MA_NODE_FLAG_ALLOW_NULL_INPUT.rawValue)
        ))
        let node = UnsafeMutableRawPointer.allocate(
            byteCount: Self.contextOffset + MemoryLayout<UnsafeMutableRawPointer>.stride,
            alignment: max(MemoryLayout<ma_node_base>.alignment, MemoryLayout<UnsafeMutableRawPointer>.alignment)
        )
        node.advanced(by: Self.contextOffset).storeBytes(of: Unmanaged.passUnretained(signal).toOpaque(), as: UnsafeMutableRawPointer.self)
        var channels: ma_uint32 = 2
        var config = ma_node_config_init()
        config.vtable = UnsafePointer(table)
        let nodeResult = withUnsafePointer(to: &channels) { pointer in
            config.pInputChannels = pointer
            config.pOutputChannels = pointer
            return ma_node_init(ma_engine_get_node_graph(owner.enginePtr), &config, nil, node)
        }
        guard nodeResult == MA_SUCCESS else {
            node.deallocate()
            table.deallocate()
            throw MAError.failed("Mixer node initialization failed", nodeResult)
        }
        let input = UnsafeMutablePointer<ma_sound_group>.allocate(capacity: 1)
        // This group only combines direct inputs. Resampling here would retain samples after a voice stops.
        let flags = UInt32(
            MA_SOUND_FLAG_NO_SPATIALIZATION.rawValue | MA_SOUND_FLAG_NO_PITCH.rawValue | MA_SOUND_FLAG_NO_DEFAULT_ATTACHMENT.rawValue
        )
        let groupResult = ma_sound_group_init(owner.enginePtr, flags, nil, input)
        var result = groupResult
        if result == MA_SUCCESS { result = ma_node_attach_output_bus(UnsafeMutableRawPointer(input), 0, node, 0) }
        guard result == MA_SUCCESS else {
            if groupResult == MA_SUCCESS { ma_sound_group_uninit(input) }
            input.deallocate()
            ma_node_uninit(node, nil)
            node.deallocate()
            table.deallocate()
            throw MAError.failed("Mixer group initialization failed", result)
        }
        self.owner = owner
        self.signal = signal
        self.table = table
        self.node = node
        self.input = input
    }

    deinit {
        ma_sound_group_uninit(input)
        input.deallocate()
        ma_node_uninit(node, nil)
        node.deallocate()
        table.deallocate()
    }

    func connect(to parent: MiniAudioBus?) throws {
        let next = parent?.node ?? ma_engine_get_endpoint(owner.enginePtr)
        guard next != destination else {
            return
        }
        let result = ma_node_attach_output_bus(node, 0, next, 0)
        guard result == MA_SUCCESS else { throw MAError.failed("Mixer route failed", result) }
        destination = next
    }

    func disconnect() {
        unsafe ma_node_detach_output_bus(node, 0)
        unsafe destination = nil
    }

    func setDirectInputEnabled(_ enabled: Bool) { ma_sound_group_set_volume(input, enabled ? 1 : 0) }

    func apply(_ control: Control, playerGain: Float) {
        currentControl = control
        signal.gain.store(control.gain * playerGain, ordering: .relaxed)
        signal.coefficient.store(control.coefficient, ordering: .relaxed)
    }

    var levels: AudioBusLevels {
        .init(left: signal.leftPeak.load(ordering: .relaxed), right: signal.rightPeak.load(ordering: .relaxed))
    }

    static func process(
        node: UnsafeMutableRawPointer?,
        inputs: UnsafeMutablePointer<UnsafePointer<Float>?>?,
        inputCount: UnsafeMutablePointer<ma_uint32>?,
        outputs: UnsafeMutablePointer<UnsafeMutablePointer<Float>?>?,
        outputCount: UnsafeMutablePointer<ma_uint32>?
    ) {
        guard let node, let output = outputs?.pointee, let outputCount else {
            return
        }
        let context = node.advanced(by: contextOffset).load(as: UnsafeMutableRawPointer.self)
        let signal = Unmanaged<Signal>.fromOpaque(context).takeUnretainedValue()
        let input = inputs?.pointee
        let count = min(inputCount?.pointee ?? 0, outputCount.pointee)
        let gain = signal.gain.load(ordering: .relaxed)
        let coefficient = signal.coefficient.load(ordering: .relaxed)
        var left = signal.left
        var right = signal.right
        var leftPeak: Float = 0
        var rightPeak: Float = 0
        for frame in 0..<Int(outputCount.pointee) {
            let index = frame * 2
            let hasInput = frame < Int(count)
            let leftInput = hasInput ? input?[index] ?? 0 : 0
            let rightInput = hasInput ? input?[index + 1] ?? 0 : 0
            left += (leftInput - left) * coefficient
            right += (rightInput - right) * coefficient
            output[index] = left * gain
            output[index + 1] = right * gain
            leftPeak = max(leftPeak, abs(output[index]))
            rightPeak = max(rightPeak, abs(output[index + 1]))
        }
        signal.left = abs(left) < 1e-20 ? 0 : left
        signal.right = abs(right) < 1e-20 ? 0 : right
        signal.leftPeak.store(leftPeak, ordering: .relaxed)
        signal.rightPeak.store(rightPeak, ordering: .relaxed)
    }
}

@unsafe
private func processMixerBus(
    _ node: UnsafeMutableRawPointer?,
    _ inputs: UnsafeMutablePointer<UnsafePointer<Float>?>?,
    _ inputCount: UnsafeMutablePointer<ma_uint32>?,
    _ outputs: UnsafeMutablePointer<UnsafeMutablePointer<Float>?>?,
    _ outputCount: UnsafeMutablePointer<ma_uint32>?
) {
    unsafe MiniAudioBus.process(node: node, inputs: inputs, inputCount: inputCount, outputs: outputs, outputCount: outputCount)
}
