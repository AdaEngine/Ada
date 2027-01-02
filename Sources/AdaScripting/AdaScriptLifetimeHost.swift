import AdaECS
import AdaScene
import Foundation
@_spi(Scripting) import Gravity

#if canImport(GravityAOT)
@_spi(Scripting) import GravityAOT
#endif

/// Provides one independent set of regions per live world in this module generation.
/// Only the current synchronous entry sees the world state. The VM or native module
/// lock serializes entry, retirement and callbacks issued by the script.
final class AdaScriptLifetimeHost: @unchecked Sendable {
    private enum Backend {
        case vm(GravityVirtualMachine)
        #if canImport(GravityAOT)
        case native(NativeModule)
        #endif
    }

    // C owns its pages under the backend lock. Only this host can swap state
    // into the VM and destroy it after the last synchronous call has returned.
    @safe
    private final class Owner: @unchecked Sendable {
        weak var world: WorldLifetime?
        weak var frame: WorldFrame?
        weak var scene: SceneNavigator.Installation?
        var state = unsafe gravity_lifetime()
        var executing = false
        var stopping = false
        var quarantinedSystems: Set<String> = []
        var retirementTime: Int = 0

        init(_ world: WorldLifetime, template: gravity_lifetime) {
            self.world = world
            unsafe state.allocate = template.allocate
            unsafe state.release = template.release
            unsafe state.user = template.user
            unsafe state.limit = template.limit
        }

        func end(_ scope: UInt32) {
            if scope == GL_FRAME { frame = nil } else { scene = nil }
            guard !executing else {
                return
            }
            let start = ContinuousClock.now
            unsafe gl_end(&state, scope)
            let duration = start.duration(to: .now).components
            retirementTime += Int(duration.seconds) * 1_000_000_000 + Int(duration.attoseconds / 1_000_000_000)
        }
    }

    private let backend: Backend
    private weak var diagnostics: AnnotatedGravityRuntimeDelegate?
    private var owners: [ObjectIdentifier: Owner] = [:]
    private var retired = Counters()
    private var stopped = false

    static func make(
        vm: GravityVirtualMachine,
        module: ResolvedGravityScriptModule,
        delegate: AnnotatedGravityRuntimeDelegate
    ) -> AdaScriptLifetimeHost? {
        let usesRegions = module.sourcesByPath.values.contains { source in
            source.source.contains("__adaLifetimeList") || source.source.contains("__adaLifetimeRecord")
        }
        guard usesRegions else {
            return nil
        }
        let host = AdaScriptLifetimeHost(vm: vm)
        host.diagnostics = delegate
        return host
    }

    init(vm: GravityVirtualMachine) {
        backend = .vm(vm)
    }

    #if canImport(GravityAOT)
    init(module: NativeModule) {
        backend = .native(module)
    }
    #endif

    deinit { stop() }

    private func synchronized<T>(_ action: (UnsafeMutablePointer<gravity_lifetime>) throws -> T) rethrows -> T {
        switch backend {
        case .vm(let vm):
            return try AdaScriptRuntimeCoordinator.lock.withLock {
                unsafe try vm.withLifetimeState(action)
            }
        #if canImport(GravityAOT)
        case .native(let module):
            return unsafe try module.withLifetimeState(action)
        #endif
        }
    }

    func run<T>(in world: World, phase: String, _ action: () throws -> T) throws -> T {
        unsafe try synchronized { active in
            let session = world.simulationLifetime
            let key = ObjectIdentifier(session)
            let label = "\(world.name ?? "world") / \(phase)"
            guard !stopped, session.isActive else { throw expired(label) }
            let owner: Owner
            if let current = owners[key] {
                guard current.world === session, !current.stopping, !current.executing else { throw expired(label) }
                owner = current
            } else {
                owner = unsafe Owner(session, template: active.pointee)
                guard
                    session.onEnd(
                        for: owner,
                        { [weak self, weak owner] in
                            guard let self, let owner else {
                                return
                            }
                            unsafe self.synchronized { _ in self.remove(owner, key: key) }
                        }
                    )
                else { throw expired(label) }
                owners[key] = owner
            }
            let frame = world.currentFrame
            let scene = world.getResource(SceneNavigator.self)?.currentInstallation
            try bind(frame, scope: UInt32(GL_FRAME), owner: owner, label: label)
            try bind(scene, scope: UInt32(GL_SCENE), owner: owner, label: label)
            // Swap complete region descriptors, never pointers to a Swift stack
            // variable. Re-entrant stop requests can only mark a pending retirement.
            unsafe gl_clear_error(&owner.state)
            owner.executing = true
            unsafe swap(&active.pointee, &owner.state)
            let previous = diagnostics?.lifetimeContext
            diagnostics?.lifetimeContext = label
            defer {
                unsafe gl_abort_initializer(active)
                diagnostics?.lifetimeContext = previous
                unsafe swap(&active.pointee, &owner.state)
                owner.executing = false
                if owner.stopping {
                    remove(owner, key: key)
                } else {
                    if owner.frame == nil, unsafe owner.state.frame.generation != 0 { owner.end(UInt32(GL_FRAME)) }
                    if owner.scene == nil, unsafe owner.state.scene.generation != 0 { owner.end(UInt32(GL_SCENE)) }
                }
            }
            return try action()
        }
    }

    /// Quarantine a failing system in this world only. Other systems and
    /// installations of the module in other worlds may continue to run.
    func runSystem(in world: World, phase: String, _ action: () throws -> Bool) throws {
        try run(in: world, phase: phase) {
            guard let owner = owners[ObjectIdentifier(world.simulationLifetime)],
                !owner.quarantinedSystems.contains(phase)
            else { return }
            var completed = false
            defer {
                if !completed { owner.quarantinedSystems.insert(phase) }
            }
            completed = try action()
        }
    }

    func retrySystem(_ identifier: String, in world: World) {
        unsafe synchronized { _ in
            _ = owners[ObjectIdentifier(world.simulationLifetime)]?.quarantinedSystems.remove(identifier)
        }
    }

    private func expired(_ label: String) -> AdaScriptError {
        .invalidManifest("lifetime.expired: cannot enter \(label). Start a new call on the live owner.")
    }

    private func bind(_ token: WorldLifetime?, scope: UInt32, owner: Owner, label: String) throws {
        let isFrame = scope == GL_FRAME
        let current: WorldLifetime? = isFrame ? owner.frame : owner.scene
        if let current {
            guard current === token, current.isActive else { throw expired(label) }
            return
        }
        guard let token else {
            return
        }
        guard
            token.onEnd(
                for: owner,
                { [weak self, weak owner] in
                    guard let self, let owner else {
                        return
                    }
                    unsafe self.synchronized { _ in owner.end(scope) }
                }
            )
        else { throw expired(label) }
        guard unsafe gl_begin(&owner.state, scope) != 0 else {
            token.removeObserver(owner)
            throw expired(label)
        }
        if isFrame { owner.frame = token as? WorldFrame } else { owner.scene = token }
    }

    /// Retire instance slots even when an attachment is removed between frames.
    func drop(instance: UInt) {
        unsafe synchronized { active in
            for owner in owners.values {
                if owner.executing {
                    unsafe gl_drop_instance(active, instance)
                } else {
                    unsafe gl_drop_instance(&owner.state, instance)
                }
            }
        }
    }

    private func remove(_ owner: Owner, key: ObjectIdentifier) {
        guard owners[key] === owner else {
            return
        }
        owner.stopping = true
        guard !owner.executing else {
            return
        }
        owner.world?.removeObserver(owner)
        owner.frame?.removeObserver(owner)
        owner.scene?.removeObserver(owner)
        unsafe gl_destroy(&owner.state)
        retired.add(owner)
        owners.removeValue(forKey: key)
    }

    func stop() {
        unsafe synchronized { _ in
            stopped = true
            for (key, owner) in owners { remove(owner, key: key) }
        }
    }

    var statistics: [String: Int] {
        unsafe synchronized { _ in
            var counters = retired
            for owner in owners.values { counters.add(owner) }
            return counters.dictionary
        }
    }

    private struct Counters {
        var live = 0
        var frameLive = 0
        var peak = 0
        var reserved = 0
        var roots = 0
        var requests = 0
        var bytes = 0
        var frames = 0
        var scenes = 0
        var retirementTime = 0
        var limit = 0

        mutating func add(_ owner: Owner) {
            let state = unsafe owner.state
            frameLive += unsafe state.frame.live
            live += unsafe state.frame.live + state.scene.live
            peak = unsafe max(peak, state.peak)
            reserved += unsafe state.reserved
            roots += unsafe Int(state.frame.roots) + Int(state.scene.roots)
            requests += unsafe Int(clamping: state.requests)
            bytes += unsafe Int(clamping: state.bytes)
            frames += unsafe Int(clamping: state.frame.retirements)
            scenes += unsafe Int(clamping: state.scene.retirements)
            retirementTime += owner.retirementTime
            limit = unsafe max(limit, state.limit)
        }

        var dictionary: [String: Int] {
            [
                "live": live, "frameLive": frameLive, "peak": peak, "reserved": reserved, "roots": roots,
                "requests": requests, "bytes": bytes, "frames": frames, "scenes": scenes,
                "resetNanoseconds": retirementTime, "limit": limit,
            ]
        }
    }
}

extension Optional where Wrapped == AdaScriptLifetimeHost {
    func withLifetimeSystem(in world: World, phase: String, _ action: () throws -> Bool) throws {
        if let self { try self.runSystem(in: world, phase: phase, action) } else { _ = try action() }
    }

    /// An ordinary module requires no world registration or region context switch.
    func withLifetime<T>(in world: World, phase: String, _ action: () throws -> T) throws -> T {
        if let self {
            return try self.run(in: world, phase: phase, action)
        }
        return try action()
    }
}
