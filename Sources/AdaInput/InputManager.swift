//
//  InputManager.swift
//  AdaEngine
//
//  Created by v.prusakov on 11/2/21.
//

import AdaECS
import AdaUtils
import Foundation
import Math

/// An object that contains inputs from keyboards, mouse, touch screens and etc.
public struct Input: Resource, Sendable {
    @_spi(Internal)
    public var mousePosition: Point = .zero

    @_spi(Internal)
    public internal(set) var eventsPool: [any InputEvent] = []

    /// Current pointer locations, including a stationary mouse, for UI/game picking composition.
    public internal(set) var pointerLocations: [InputPointerID: Point] = [:]
    private var scenePickingBlockedPointers: Set<InputPointerID> = []
    private var scenePickingBlockedEvents: Set<RID> = []

    @_spi(Internal)
    public var pendingEventsPool: [any InputEvent] = []

    // FIXME: (Vlad) Should think about capacity. We should store ~256 keycode events
    @_spi(Internal)
    public internal(set) var keyEvents: Set<KeyCode> = []

    @_spi(Internal)
    public var mouseEvents: [MouseButton: MouseEvent] = [:]

    @_spi(Internal)
    public var touches: Set<TouchEvent> = []

    @_spi(Internal)
    public internal(set) var keyboardState: KeyboardState = KeyboardState()

    var actionDefinitions: [InputAction] = []
    var actionStrengths: [String: Float] = [:]
    var justPressedActions: Set<String> = []
    var justReleasedActions: Set<String> = []
    var actionScrollDirections: Set<InputAxisDirection> = []
    var actionMouseMoved = false
    var mouseDelta: Vector2 = .zero
    var mouseWindow: RID?
    private let pointerOwner = UUID()
    private weak var pointerDriver: (any InputPointerDriver)?
    private var gameplayInputEnabled = true
    private var gameplayPointerCaptureSuspended = false
    // Windowed games can opt into mouse bindings without sending duplicate events to AdaUI.
    var mapsTouchToMouse = false
    var touchPanActive = false
    var lastTouchSpan: Float?
    var actionTouchPhases: Set<InputTouchPhase> = []

    var gamepads: [Int: Gamepad] = [:]
    var platformGamepads: PlatformGamepadInput?

    var cursorStates: [CursorShape] = [.arrow]

    public let gameControllerEngine: GameControllerEngine?

    init(gameControllerEngine: GameControllerEngine?) {
        self.gameControllerEngine = gameControllerEngine
    }

    // MARK: - Public Methods

    /// Returns set of touches on screens.
    public func getTouches() -> Set<TouchEvent> {
        return self.touches
    }

    /// Returns a set of input events.
    public func getInputEvents() -> [any InputEvent] {
        return self.eventsPool
    }

    /// Blocks scene picking for one routed pointer event without removing it from ordinary input APIs.
    public mutating func blockScenePicking(for event: any InputEvent) {
        if event is MouseEvent || event is TouchEvent {
            scenePickingBlockedEvents.insert(event.id)
        }
    }

    /// UI refreshes this state each frame so appearing overlays also block stationary pointers.
    public mutating func blockScenePicking(for pointer: InputPointerID) {
        scenePickingBlockedPointers.insert(pointer)
    }

    public func isScenePickingBlocked(eventID: RID) -> Bool {
        scenePickingBlockedEvents.contains(eventID)
    }

    public func isScenePickingBlocked(pointer: InputPointerID) -> Bool {
        scenePickingBlockedPointers.contains(pointer)
    }

    /// Returns text input events from software keyboard (iOS) or IME.
    public func getTextInputEvents() -> [TextInputEvent] {
        return self.eventsPool.compactMap { $0 as? TextInputEvent }
    }

    /// Returns keyboard visibility/frame events from the software keyboard.
    public func getKeyboardEvents() -> [KeyboardEvent] {
        return self.eventsPool.compactMap { $0 as? KeyboardEvent }
    }

    /// Returns the latest known software keyboard state.
    public func getKeyboardState() -> KeyboardState {
        return keyboardState
    }

    /// Returns `true` if you are pressing the Latin key in the current keyboard layout.
    public func isKeyPressed(_ keyCode: KeyCode) -> Bool {
        return self.keyEvents.contains(keyCode)
    }

    /// Returns true if you are pressing the mouse button specified with MouseButton.
    public func isMouseButtonPressed(_ button: MouseButton) -> Bool {
        guard let phase = self.mouseEvents[button]?.phase else {
            return false
        }

        return phase == .began || phase == .changed
    }

    /// Returns `true` if you are released the mouse button.
    public func isMouseButtonRelease(_ button: MouseButton) -> Bool {
        return self.mouseEvents[button]?.phase == .ended
    }

    /// Get mouse position on window.
    public func getMousePosition() -> Vector2 {
        self.mousePosition
    }

    /// Relative motion accumulated this input frame, in logical pointer units.
    public func getMouseDelta() -> Vector2 { mouseDelta }

    /// Signed horizontal and vertical gameplay scroll in this frame, in platform scroll units.
    /// Repeated reads do not consume events. UI-owned events are excluded.
    public func getScrollDelta() -> Vector2 {
        scrollDelta(matching: nil)
    }

    /// Sums events whose precision and Shift state match both arguments at the time of the event.
    public func getScrollDelta(precise: Bool, shifted: Bool) -> Vector2 {
        scrollDelta(matching: (precise, shifted))
    }

    private func scrollDelta(matching filter: (precise: Bool, shifted: Bool)?) -> Vector2 {
        var delta = Vector2.zero
        for event in eventsPool {
            guard let mouse = event as? MouseEvent, mouse.button == .scrollWheel,
                  mouse.phase != .cancelled, mouse.scrollDelta.x.isFinite, mouse.scrollDelta.y.isFinite,
                  !isScenePickingBlocked(eventID: mouse.id) else { continue }
            if let filter, mouse.hasPreciseScrollingDeltas != filter.precise || mouse.modifierKeys.contains(.shift) != filter.shifted {
                continue
            }
            delta += mouse.scrollDelta
        }
        return delta
    }

    /// Installs a platform driver without retaining the window manager.
    @_spi(Internal) @MainActor
    public mutating func attachPointerDriver(_ driver: (any InputPointerDriver)?) {
        pointerDriver = driver
    }

    @MainActor
    public func releasePointerCapture() { pointerDriver?.releaseMouseMode(owner: pointerOwner) }

    /// Keep a native release available during a world update without retaining the event buffers.
    @MainActor
    package var pointerReleaseAction: (@MainActor () -> Void)? {
        guard let pointerDriver else {
            return nil
        }
        return { [weak pointerDriver, owner = pointerOwner] in
            pointerDriver?.releaseMouseMode(owner: owner)
        }
    }

    /// Releases the game's pointer lease until the next primary press in its canvas.
    @_spi(Internal) @MainActor
    public mutating func suspendGameplayPointerCapture() {
        gameplayPointerCaptureSuspended = true
        releasePointerCapture()
    }

    @_spi(Internal)
    public var isGameplayInputEnabled: Bool { gameplayInputEnabled }

    /// Gates input and clears held state at the host's world access boundary.
    @_spi(Internal) @MainActor
    public mutating func setGameplayInputEnabled(_ enabled: Bool) {
        guard gameplayInputEnabled != enabled else {
            return
        }
        gameplayInputEnabled = enabled
        platformGamepads?.resetDeliveredControls()
        guard !enabled else {
            return
        }

        suspendGameplayPointerCapture()
        keyEvents.removeAll(keepingCapacity: true)
        mouseEvents.removeAll(keepingCapacity: true)
        touches.removeAll(keepingCapacity: true)
        touchPanActive = false
        lastTouchSpan = nil
        pointerLocations.removeAll(keepingCapacity: true)
        scenePickingBlockedPointers.removeAll(keepingCapacity: true)
        scenePickingBlockedEvents.removeAll(keepingCapacity: true)
        pendingEventsPool.removeAll { !($0 is GamepadConnectionEvent) }
        eventsPool.removeAll(keepingCapacity: true)
        mouseDelta = .zero
        mouseWindow = nil
        keyboardState = KeyboardState()
        gamepads = gamepads.mapValues {
            var gamepad = $0
            gamepad.buttonsPressed.removeAll(keepingCapacity: true)
            gamepad.axisValues.removeAll(keepingCapacity: true)
            return gamepad
        }
        actionStrengths.removeAll(keepingCapacity: true)
        beginActionFrame()
    }

    /// Get mouse mode for active window.
    @MainActor
    public func getMouseMode() -> MouseMode {
        pointerDriver?.mouseMode(owner: pointerOwner) ?? .visible
    }

    /// Set mouse mode for active window.
    @MainActor
    public mutating func setMouseMode(_ mode: MouseMode) {
        if mode == .visible {
            releasePointerCapture()
        } else if gameplayInputEnabled && !gameplayPointerCaptureSuspended {
            pointerDriver?.requestMouseMode(mode, owner: pointerOwner, window: mouseWindow)
        }
    }

    /// Set current cursor shape.
    @MainActor
    public mutating func setCursorShape(_ shape: CursorShape) {
        self.cursorStates = [shape]
        //        Application.shared.windowManager.setCursorShape(shape)
    }

    /// Pushes a new cursor shape onto the stack and sets it as the current cursor shape.
    @MainActor
    public mutating func pushCursorShape(_ shape: CursorShape) {
        self.cursorStates.append(shape)
        //        Application.shared.windowManager.setCursorShape(shape)
    }

    /// Pops the last cursor shape from the stack and sets it as the current cursor shape.
    @MainActor
    public mutating func popCursorShape() {
        if self.cursorStates.count > 2 {
            self.cursorStates.removeLast()
        }

        //        let shape = self.cursorStates.last!
        //        Application.shared.windowManager.setCursorShape(shape)
    }

    // Set custom image for cursor.
    // Parameters: cursor shape, optional texture, and hotspot.
    //    @MainActor
    //    public static func setCursorImage(for shape: Input.CursorShape, texture: Texture2D?, hotSpot: Vector2 = .zero) {
    //        Application.shared.windowManager.setCursorImage(for: shape, texture: texture, hotspot: hotSpot)
    //    }

    // Get current cursor shape.
    //    @MainActor
    //    public static func getCurrentCursorShape() -> CursorShape {
    //        Application.shared.windowManager.getCursorShape()
    //    }

    // MARK: Internal

    @MainActor
    @_spi(Internal) public mutating func removeEvents() {
        for event in eventsPool {
            if let touch = event as? TouchEvent, touch.phase == .ended || touch.phase == .cancelled {
                pointerLocations[.touch(window: touch.window, contact: touch.contactID)] = nil
            } else if let mouse = event as? MouseEvent, mouse.phase == .cancelled {
                pointerLocations[.mouse(window: mouse.window)] = nil
            }
        }
        self.eventsPool.removeAll()
    }

    @MainActor
    @_spi(Internal) public mutating func flushPendingEvents() {
        scenePickingBlockedEvents.removeAll(keepingCapacity: true)
        scenePickingBlockedPointers.removeAll(keepingCapacity: true)
        self.eventsPool.append(contentsOf: self.pendingEventsPool)
        self.pendingEventsPool.removeAll(keepingCapacity: true)
    }

    @MainActor
    @_spi(Internal) public mutating func receiveEvent<T: InputEvent>(_ event: T) {
        guard gameplayInputEnabled || event is GamepadConnectionEvent else {
            return
        }
        if let mouse = event as? MouseEvent, mouse.button == .left, mouse.phase == .began {
            gameplayPointerCaptureSuspended = false
        }
        self.pendingEventsPool.append(event)
    }

    // MARK: - Gamepad Public Methods

    /// Retrieves an array of IDs for all currently connected gamepads.
    ///
    /// Gamepad IDs are typically assigned by the system.
    /// - Returns: An array of ``Input.Gamepad`` values representing the IDs of connected gamepads.
    public func getConnectedGamepads() -> [Gamepad] {
        return Array(self.gamepads.values)
    }

    /// Retrieves a gamepad by its ID.
    ///
    /// Gamepad IDs are typically assigned by the system.
    /// - Parameter gamepadId: The unique identifier of the gamepad.
    /// - Returns: A ``Gamepad`` value representing the gamepad, or `nil` if the gamepad is not connected.
    public func getConnectedGamepad(for gamepadId: Gamepad.ID) -> Gamepad? {
        return self.gamepads[gamepadId]
    }
}

extension Input {
    // GamepadInfo is now defined inside the Input class.
    // No need to redefine it here.

    /// Available list of mouse modes.
    public enum MouseMode: Sendable {
        /// Hides and freezes the system cursor while relative motion remains available.
        /// Supported by the macOS and Windows drivers; unsupported hosts remain visible.
        case captured

        /// Makes the mouse cursor visible if it is hidden.
        case visible

        /// Makes the mouse cursor hidden if it is visible.
        case hidden

        /// Confines the mouse cursor to the game window, and make it hidden.
        /// - WARNING: Not supported.
        case confinedHidden

        /// Confines the mouse cursor to the game window, and make it visible.
        /// - WARNING: Not supported.
        case confined
    }

    /// Available list of cursor shapes.
    public enum CursorShape: Sendable {
        /// Standard cursor.
        case arrow

        /// Ussually used to show a link or other interactive item.
        case pointingHand

        /// Usually used to show where the text cursor will appear.
        case iBeam

        /// Usually used to show that application is busy and performing some operation. Also automatically shown when something blocking the main thread.
        case wait

        /// Typically appears over regions in which a drawing operation can be performed or for selections.
        case cross

        /// Busy cursor. Indicates that the application is busy performing an operation.
        case busy

        /// Drag cursor. Usually displayed when dragging something.
        case drag

        /// Can drop cursor. Usually displayed when dragging something to indicate that it can be dropped at the current position.
        case drop

        /// Used to indicate resizing to left.
        case resizeLeft

        /// Used to indicate resizing to right.
        case resizeRight

        /// Used to indicate horizontal resizing.
        case resizeLeftRight

        /// Used to indicate resizing to up.
        case resizeUp

        /// Used to indicate resizing to down.
        case resizeDown

        /// Used to indicate vertical resizing.
        case resizeUpDown

        /// Move cursor. Indicates that something can be moved.
        case move

        /// Forbidden cursor. Indicates that the current action is forbidden (for example, when dragging something) or that the control at a position is disabled.
        case forbidden

        /// Usually a question mark indicate some help.
        case help
    }
}

extension Input {
    /// The latest known software keyboard geometry for the active window.
    public struct KeyboardState: Hashable, Sendable {
        public var isVisible: Bool
        public var frame: Rect
        public var occludedFrame: Rect
        public var occludedHeight: Float
        public var animationDuration: AdaUtils.TimeInterval
        public var animationCurve: Int

        public init(
            isVisible: Bool = false,
            frame: Rect = .zero,
            occludedFrame: Rect = .zero,
            occludedHeight: Float = 0,
            animationDuration: AdaUtils.TimeInterval = 0,
            animationCurve: Int = 0
        ) {
            self.isVisible = isVisible
            self.frame = frame
            self.occludedFrame = occludedFrame
            self.occludedHeight = occludedHeight
            self.animationDuration = animationDuration
            self.animationCurve = animationCurve
        }

        public init(event: KeyboardEvent) {
            self.init(
                isVisible: event.isVisible,
                frame: event.endFrame,
                occludedFrame: event.occludedFrame,
                occludedHeight: event.occludedHeight,
                animationDuration: event.animationDuration,
                animationCurve: event.animationCurve
            )
        }
    }
}

/// Contains information about a connected gamepad.
public struct GamepadInfo: Hashable, Sendable {
    /// The name of the gamepad, often provided by the system or manufacturer.
    public let name: String
    /// An optional string describing the type or category of the gamepad (e.g., "Xbox Controller", "DualShock 4").
    public let type: String?

    internal init(name: String, type: String? = nil) {
        self.name = name
        self.type = type
    }
}

/// Represents a connected gamepad.
public struct Gamepad: Sendable {
    /// The type alias for the gamepad ID.
    public typealias ID = Int

    /// The unique identifier of the gamepad.
    public let gamepadId: ID

    /// The buttons currently pressed on the gamepad.
    var buttonsPressed: Set<GamepadButton> = []

    /// The current values of the gamepad's axes.
    var axisValues: [GamepadAxis: Float] = [:]

    /// Retrieves information about the specified gamepad, such as its name and type.
    ///
    /// Gamepad IDs are typically assigned by the system.
    /// - Parameter gamepadId: The unique identifier of the gamepad.
    /// - Returns: A `GamepadInfo` struct containing details about the gamepad, or `nil` if the gamepad is not connected.
    public internal(set) var info: GamepadInfo?  // TODO: Populate this later

    private let gameControllerEngine: GameControllerEngine?

    init(
        gamepadId: ID,
        info: GamepadInfo? = nil,
        gameControllerEngine: GameControllerEngine?
    ) {
        self.gamepadId = gamepadId
        self.info = info
        // Initialize all axes to 0.0
        for axis in [GamepadAxis.leftStickX, .leftStickY, .rightStickX, .rightStickY, .leftTrigger, .rightTrigger] {
            axisValues[axis] = 0.0
        }
        self.gameControllerEngine = gameControllerEngine
    }

    /// Checks if the specified button is currently pressed on the given gamepad.
    ///
    /// Gamepad IDs are typically assigned by the system.
    /// - Parameters:
    ///   - button: The `GamepadButton` to check.
    /// - Returns: `true` if the button is pressed, `false` otherwise or if the gamepad is not connected.
    public func isGamepadButtonPressed(_ button: GamepadButton) -> Bool {
        return self.buttonsPressed.contains(button)
    }

    /// Retrieves the current value of the specified axis on the given gamepad.
    ///
    /// Axis values are typically in the range of -1.0 to 1.0 for sticks, and 0.0 to 1.0 for triggers.
    /// Gamepad IDs are typically assigned by the system.
    /// - Parameters:
    ///   - axis: The `GamepadAxis` to query.
    /// - Returns: The current value of the axis as a `Float`, or 0.0 if the gamepad is not connected or the axis is not found.
    public func getAxisValue(_ axis: GamepadAxis) -> Float {
        return self.axisValues[axis] ?? 0.0
    }

    /// Triggers haptic feedback on the specified gamepad.
    ///
    /// This function will attempt to trigger rumble on the connected gamepad.
    /// The behavior and availability of haptics depend on the platform and the specific gamepad hardware.
    /// - Parameters:
    ///   - lowFrequency: The intensity of the low-frequency motor (typically 0.0 to 1.0).
    ///   - highFrequency: The intensity of the high-frequency motor (typically 0.0 to 1.0).
    ///   - duration: The duration of the rumble effect in seconds.
    public func rumble(
        lowFrequency: Float,
        highFrequency: Float,
        duration: Float
    ) {
        gameControllerEngine?
            .rumbleGamepad(
                gamepadId: gamepadId,
                lowFrequency: lowFrequency,
                highFrequency: highFrequency,
                duration: duration
            )
    }
}

/// A protocol that defines the interface for a game controller engine.
public protocol GameControllerEngine: AnyObject, Sendable {
    func startMonitoring()

    func stopMonitoring()

    /// Makes a stream of input events.
    func makeEventStream() -> AsyncStream<any InputEvent>

    /// Rumbles the gamepad.
    /// - Parameters:
    ///   - gamepadId: The ID of the gamepad to rumble.
    ///   - lowFrequency: The low frequency of the rumble.
    ///   - highFrequency: The high frequency of the rumble.
    ///   - duration: The duration of the rumble.
    func rumbleGamepad(
        gamepadId: Int,
        lowFrequency: Float,
        highFrequency: Float,
        duration: Float
    )
}
