import Foundation
import miniaudio

/// Owns the C engine for every sound that references it. Native device/mixer
/// synchronization belongs to miniaudio; browser pumping is single-threaded.
@unsafe
final class MiniAudioStorage {
    let enginePtr: UnsafeMutablePointer<ma_engine>
    private let host: MiniAudioStorage?
    #if WASM
    private let output: WebAudioOutput?
    private var samples = [Float](repeating: 0, count: 4096 * 2)
    #endif

    convenience init(headless: Bool = false) throws {
        try self.init(headless: headless, host: nil)
    }

    convenience init(host: MiniAudioStorage) throws {
        try self.init(headless: true, host: host)
    }

    private init(headless: Bool, host: MiniAudioStorage?) throws {
        self.host = host
        let pointer = UnsafeMutablePointer<ma_engine>.allocate(capacity: 1)
        var config = ma_engine_config_init()
        config.channels = 2
        #if WASM
        config.noDevice = ma_bool32(MA_TRUE)
        config.sampleRate = 48_000
        #else
        if headless {
            config.noDevice = ma_bool32(MA_TRUE)
            config.sampleRate = host.map { ma_engine_get_sample_rate($0.enginePtr) } ?? 48_000
        }
        #endif
        let result = ma_engine_init(&config, pointer)
        guard result == MA_SUCCESS else {
            pointer.deallocate()
            throw MAError.failed("Engine initialization failed", result)
        }
        #if WASM
        do { output = headless ? nil : try WebAudioOutput() } catch {
            ma_engine_uninit(pointer); pointer.deallocate(); throw error
        }
        #endif
        enginePtr = pointer
    }
    deinit {
        // A host may still be pulling frames on its device thread. Detaching
        // joins any read of this graph before the child engine is destroyed.
        if let host {
            withExtendedLifetime(host) { _ = ma_node_detach_output_bus(ma_engine_get_node_graph(enginePtr), 0) }
        }
        ma_engine_uninit(enginePtr)
        enginePtr.deallocate()
    }

    func start() throws {
        if let host {
            // A miniaudio graph is itself a source node. The game keeps its own
            // clock, mixer, listeners and gain while the editor owns the device.
            let result = ma_node_attach_output_bus(ma_engine_get_node_graph(enginePtr), 0, ma_engine_get_endpoint(host.enginePtr), 0)
            guard result == MA_SUCCESS else {
                throw MAError.failed("Failed to connect game audio", result)
            }
            return
        }
        #if WASM
        output?.start()
        #else
        guard ma_engine_get_device(enginePtr) != nil else { return }
        let result = ma_engine_start(enginePtr)
        if result != MA_SUCCESS { throw MAError.failed("Failed to start", result) }
        #endif
    }
    func stop() throws {
        if host != nil {
            let result = ma_node_detach_output_bus(ma_engine_get_node_graph(enginePtr), 0)
            guard result == MA_SUCCESS else {
                throw MAError.failed("Failed to disconnect game audio", result)
            }
            return
        }
        #if WASM
        output?.stop()
        #else
        guard ma_engine_get_device(enginePtr) != nil else { return }
        let result = ma_engine_stop(enginePtr)
        if result != MA_SUCCESS { throw MAError.failed("Failed to stop", result) }
        #endif
    }
    func update() {
        #if WASM
        guard let output else { return }
        let frames = output.neededFrames
        guard frames > 0 else {
            return
        }
        samples.withUnsafeMutableBufferPointer { buffer in
            var read: ma_uint64 = 0
            let result = ma_engine_read_pcm_frames(enginePtr, buffer.baseAddress, ma_uint64(frames), &read)
            if result == MA_SUCCESS, read > 0 {
                output.submit(UnsafeBufferPointer(start: buffer.baseAddress, count: Int(read) * 2))
            }
        }
        #endif
    }
}
