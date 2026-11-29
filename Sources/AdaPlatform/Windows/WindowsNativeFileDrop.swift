#if os(Windows)
    @_spi(Internal) import AdaUI
    import CWindowsFileDrop
    import Dispatch
    import Foundation
    import Math
    import Synchronization

    /// A window's native drop destination. The HWND thread uses a snapshot to
    /// answer OLE synchronously, and delivers UI callbacks on the main actor.
    @_spi(Internal)
    public final class WindowsNativeFileDrop: Sendable {
        private struct Destination: Equatable, Sendable {
            let id: UUID
            let revision: UInt64
        }

        private struct Target: Sendable {
            let destination: Destination
            let frame: Rect
            let accepts: @Sendable ([URL]) -> Bool
            let onHover: @MainActor @Sendable (Bool) -> Void
            let onDrop: @MainActor @Sendable ([URL]) -> Void
        }

        private struct State: Sendable {
            var target: Target?
            var dragDestination: Destination?
            var isHovering = false
        }

        private let state = Mutex(State())

        init() {}

        @MainActor
        public static func attach(to window: UIWindow) -> WindowsNativeFileDrop? {
            (window.windowManager as? WindowsWindowManager)?.fileDropDestination(for: window)
        }

        @MainActor
        public func setTarget(
            id: UUID,
            revision: UInt64,
            frame: Rect,
            accepts: @escaping @Sendable ([URL]) -> Bool,
            onHover: @escaping @MainActor @Sendable (Bool) -> Void,
            onDrop: @escaping @MainActor @Sendable ([URL]) -> Void
        ) {
            let target = Target(
                destination: Destination(id: id, revision: revision),
                frame: frame,
                accepts: accepts,
                onHover: onHover,
                onDrop: onDrop
            )
            state.withLock { state in
                if state.target?.destination != target.destination {
                    state.isHovering = false
                }
                state.target = target
            }
        }

        @MainActor
        public func clearTarget(id: UUID) {
            state.withLock { state in
                guard state.target?.destination.id == id else {
                    return
                }
                state.target = nil
                state.isHovering = false
            }
        }

        func register(onWindow address: UInt) -> Bool {
            guard let window = unsafe UnsafeMutableRawPointer(bitPattern: address) else {
                return false
            }
            let context = unsafe Unmanaged.passRetained(self).toOpaque()
            let callback: AdaWindowsFileDropCallback = { context, phase, x, y, files, canCopy in
                guard let context = unsafe context else {
                    return 0
                }
                let endpoint = unsafe Unmanaged<WindowsNativeFileDrop>.fromOpaque(context).takeUnretainedValue()
                let urls = unsafe Self.fileURLs(from: files)
                return endpoint.handle(phase, at: Point(x, y), urls: urls, canCopy: canCopy != 0) ? 1 : 0
            }
            let releaseContext: @convention(c) (UnsafeMutableRawPointer?) -> Void = { context in
                if let context = unsafe context {
                    unsafe Unmanaged<WindowsNativeFileDrop>.fromOpaque(context).release()
                }
            }
            return unsafe adaWindowsRegisterFileDrop(window, context, callback, releaseContext) != 0
        }

        private func handle(_ phase: AdaWindowsFileDropPhase, at point: Point, urls: [URL], canCopy: Bool) -> Bool {
            // Directory and readability checks can touch disk. Keep the shared
            // state lock free while the native thread checks the input.
            let target = state.withLock { $0.target }
            let hasFiles = (phase == AdaWindowsFileDropEnter || phase == AdaWindowsFileDropCommit)
                && target?.accepts(urls) == true
            return state.withLock { state in
                if phase == AdaWindowsFileDropEnter {
                    state.dragDestination = hasFiles ? target?.destination : nil
                }
                guard let current = state.target, current.destination == target?.destination,
                      current.destination == state.dragDestination
                else {
                    if phase == AdaWindowsFileDropCommit {
                        state.dragDestination = nil
                    }
                    return false
                }
                let inside = canCopy && current.frame.width > 0 && current.frame.height > 0
                    && current.frame.contains(point: point)
                if phase == AdaWindowsFileDropCommit {
                    state.dragDestination = nil
                    updateHover(false, target: current, state: &state)
                    guard inside, hasFiles else {
                        return false
                    }
                    DispatchQueue.main.async { [weak self] in
                        guard self?.isCurrent(current) == true else {
                            return
                        }
                        current.onDrop(urls)
                    }
                    return true
                }
                let isHovering = inside && phase != AdaWindowsFileDropLeave
                updateHover(isHovering, target: current, state: &state)
                return isHovering
            }
        }

        private func updateHover(_ hovering: Bool, target: Target, state: inout State) {
            guard state.isHovering != hovering else {
                return
            }
            state.isHovering = hovering
            DispatchQueue.main.async { [weak self] in
                guard self?.isCurrent(target) == true else {
                    return
                }
                target.onHover(hovering)
            }
        }

        private func isCurrent(_ target: Target) -> Bool {
            state.withLock { $0.target?.destination == target.destination }
        }

        private static func fileURLs(from files: UnsafeMutableRawPointer?) -> [URL] {
            guard let files = unsafe files else {
                return []
            }
            let count = unsafe adaWindowsFileDropCount(files)
            return (0..<count).compactMap { index in
                let count = unsafe adaWindowsFileDropPath(files, index, nil, 0) + 1
                guard count > 1 else {
                    return nil
                }
                var path = [UInt16](repeating: 0, count: Int(count))
                let length = unsafe adaWindowsFileDropPath(files, index, &path, count)
                guard length > 0, length < count else {
                    return nil
                }
                return URL(fileURLWithPath: String(decoding: path.prefix(Int(length)), as: UTF16.self))
            }
        }
    }
#endif
