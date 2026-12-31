//
//  InputPlugin.swift
//  AdaEngine
//
//  Created by Vladislav Prusakov on 29.05.2025.
//

import AdaApp
import AdaECS
import Foundation
import Logging
import Math

/// The Input plugin handle system input events and ``Input`` resource to the world.
public struct InputPlugin: Plugin {
    @Local private var controllerEngine: GameControllerEngine?

    private let mapsTouchToMouse: Bool
    private let actions: [InputAction]?
    private let monitorsGameControllers: Bool

    /// Uses an explicit map, or loads `.ada/project.json` from the working directory for Swift games.
    public init(actions: [InputAction]? = nil, mapsTouchToMouse: Bool = false, monitorsGameControllers: Bool = true) {
        self.mapsTouchToMouse = mapsTouchToMouse
        self.actions = actions
        self.monitorsGameControllers = monitorsGameControllers
    }

    public func setup(in app: AppWorlds) {
        MouseCaptureComponent.registerComponent()
        #if canImport(Darwin)
            controllerEngine = monitorsGameControllers ? AppleGameControllerManager() : nil
        #else
            controllerEngine = nil
        #endif

        var input = Input(gameControllerEngine: controllerEngine)
        if monitorsGameControllers { input.platformGamepads = PlatformGamepadInput.makeDefault() }
        input.mapsTouchToMouse = mapsTouchToMouse
        do {
            if let actions {
                try input.setInputActions(actions)
            } else {
                let url = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
                    .appendingPathComponent(".ada/project.json")
                if FileManager.default.fileExists(atPath: url.path) {
                    struct ProjectInput: Decodable { var inputActions: [InputAction]? }
                    let project = try JSONDecoder().decode(ProjectInput.self, from: Data(contentsOf: url))
                    try input.setInputActions(project.inputActions ?? [])
                }
            }
        } catch {
            Logger(label: "org.adaengine.AdaInput").error("Unable to load input actions: \(error.localizedDescription)")
        }
        app
            .insertResource(input)
            .addSystem(InputStartupSystem.self, on: .startup)
            .addSystem(InputEventParseSystem.self, on: .preUpdate)
            .addSystem(InputEventsCleanupSystem.self, on: .postUpdate)
            .addSystem(MouseCaptureSystem.self, on: .postUpdate)
    }

    public func destroy(for app: borrowing AppWorlds) {
        let input = app.main.getResource(Input.self)
        input?.releasePointerCapture()
        input?.platformGamepads?.stop()
        controllerEngine?.stopMonitoring()
    }
}

private extension Input {
    mutating func updateTouchPointer(_ touch: TouchEvent) {
        let contacts = touches.filter { $0.window == touch.window }
        let wasPanning = touchPanActive
        let previous = mousePosition
        if contacts.count >= 2 {
            touchPanActive = true
            let locations = contacts.map(\.location)
            let delta = locations[0] - locations[1]
            let span = (delta.x * delta.x + delta.y * delta.y).squareRoot()
            if let baseline = lastTouchSpan, abs(span - baseline) >= 8 {
                actionScrollDirections.insert(span > baseline ? .positive : .negative)
                lastTouchSpan = span
            } else if lastTouchSpan == nil {
                lastTouchSpan = span
            }
            mousePosition = (locations[0] + locations[1]) * 0.5
        } else {
            lastTouchSpan = nil
            if !wasPanning { mousePosition = touch.location }
            if contacts.isEmpty { touchPanActive = false }
        }
        if touch.phase == .moved && wasPanning == touchPanActive {
            mouseDelta += mousePosition - previous
            actionMouseMoved = true
        }
        func event(_ button: MouseButton, _ phase: MouseEvent.Phase) -> MouseEvent {
            MouseEvent(window: touch.window, button: button, mousePosition: mousePosition, phase: phase, modifierKeys: [], time: touch.time)
        }
        if !wasPanning && touchPanActive { mouseEvents[.left] = event(.left, .cancelled) }
        let button: MouseButton = wasPanning || touchPanActive ? .middle : .left
        let active = button == .middle ? contacts.count >= 2 : !contacts.isEmpty
        let phase: MouseEvent.Phase = touch.phase == .cancelled ? .cancelled : active ? .changed : .ended
        mouseEvents[button] = event(button, phase)
    }
}

@PlainSystem
public struct InputEventParseSystem {
    @ResMut<Input>
    private var input

    private let logger = Logger(label: "org.adaengine.AdaInput")

    public init(world _: World) {}

    @MainActor
    public func update(context _: UpdateContext) {
        input.beginActionFrame()
        input.mouseDelta = .zero
        if let gamepads = input.platformGamepads {
            gamepads.poll(into: &input)
        }
        input.flushPendingEvents()
        for event in input.eventsPool {
            switch event {
            case let keyEvent as KeyEvent:
                if keyEvent.keyCode == .none && keyEvent.isRepeated {
                    continue
                }

                if keyEvent.status == .down {
                    input.keyEvents.insert(keyEvent.keyCode)
                } else {
                    input.keyEvents.remove(keyEvent.keyCode)
                }
            case let mouseEvent as MouseEvent:
                if mouseEvent.button != .scrollWheel, mouseEvent.phase == .changed {
                    let previous = input.pointerLocations[.mouse(window: mouseEvent.window)]
                    if let delta = mouseEvent.motionDelta {
                        if delta.x.isFinite && delta.y.isFinite { input.mouseDelta += delta }
                    } else if let previous {
                        let delta = mouseEvent.mousePosition - previous
                        if delta.x.isFinite && delta.y.isFinite { input.mouseDelta += delta }
                    }
                }
                input.mouseWindow = mouseEvent.window
                input.pointerLocations[.mouse(window: mouseEvent.window)] = mouseEvent.mousePosition
                input.mouseEvents[mouseEvent.button] = mouseEvent
                if mouseEvent.button == .scrollWheel, mouseEvent.scrollDelta.y != 0 {
                    input.actionScrollDirections.insert(mouseEvent.scrollDelta.y > 0 ? .positive : .negative)
                }
                if mouseEvent.button != .scrollWheel, mouseEvent.phase == .changed {
                    input.actionMouseMoved = true
                }
            case let touchEvent as TouchEvent:
                input.pointerLocations[.touch(window: touchEvent.window, contact: touchEvent.contactID)] = touchEvent.location
                input.touches = input.touches.filter {
                    $0.contactID != touchEvent.contactID || $0.window != touchEvent.window
                }
                switch touchEvent.phase {
                case .began,
                    .moved:
                    input.touches.insert(touchEvent)
                case .ended,
                    .cancelled:
                    break
                }
                if input.mapsTouchToMouse { input.updateTouchPointer(touchEvent) }
                switch touchEvent.phase {
                case .began: input.actionTouchPhases.insert(.began)
                case .moved: input.actionTouchPhases.insert(.moved)
                case .ended: input.actionTouchPhases.insert(.ended)
                case .cancelled: input.actionTouchPhases.insert(.cancelled)
                }
            case let keyboardEvent as KeyboardEvent:
                input.keyboardState = Input.KeyboardState(event: keyboardEvent)
            case let gamepadConnectionEvent as GamepadConnectionEvent:
                if gamepadConnectionEvent.isConnected {
                    guard input.gamepads[gamepadConnectionEvent.gamepadId] == nil else { continue }
                    let controllerType = gamepadConnectionEvent.gamepadInfo?.type ?? "Unknown"
                    let controllerName = gamepadConnectionEvent.gamepadInfo?.name ?? "Unknown"

                    input.gamepads[gamepadConnectionEvent.gamepadId] = Gamepad(
                        gamepadId: gamepadConnectionEvent.gamepadId,
                        info: gamepadConnectionEvent.gamepadInfo,
                        gameControllerEngine: input.gameControllerEngine
                    )

                    logger.info("Gamepad connected: ID \(gamepadConnectionEvent.gamepadId), Name: \(controllerName), Type: \(controllerType)")
                } else {
                    input.gamepads.removeValue(forKey: gamepadConnectionEvent.gamepadId)
                    logger.info("Gamepad disconnected: ID \(gamepadConnectionEvent.gamepadId)")
                }
            case let gamepadButtonEvent as GamepadButtonEvent:
                guard var gamepadState = input.gamepads[gamepadButtonEvent.gamepadId] else {
                    continue
                }

                if gamepadButtonEvent.isPressed {
                    gamepadState.buttonsPressed.insert(gamepadButtonEvent.button)
                } else {
                    gamepadState.buttonsPressed.remove(gamepadButtonEvent.button)
                }
                input.gamepads[gamepadButtonEvent.gamepadId] = gamepadState
            case let gamepadAxisEvent as GamepadAxisEvent:
                guard var gamepadState = input.gamepads[gamepadAxisEvent.gamepadId] else {
                    continue
                }

                gamepadState.axisValues[gamepadAxisEvent.axis] = gamepadAxisEvent.value
                input.gamepads[gamepadAxisEvent.gamepadId] = gamepadState
            default:
                break
            }
            input.updateActionStates()
        }
    }
}

@System
@inline(__always)
@MainActor
public func InputEventsCleanup(
    _ input: ResMut<Input>
) {
    input.wrappedValue.removeEvents()
}

@System
@inline(__always)
@MainActor
public func InputStartup(
    _ world: World
) {
    guard let controllerEngine = world.getResource(Input.self)?.gameControllerEngine else {
        return
    }
    // Monitoring publishes already-connected controllers synchronously.
    let stream = controllerEngine.makeEventStream()
    controllerEngine.startMonitoring()
    let task = Task { @MainActor [weak world] in
        for await event in stream {
            guard let world, world.getResource(Input.self) != nil else {
                return
            }
            world.getRefResource(Input.self).wrappedValue.receiveEvent(event)
        }
    }
    world.insertResource(GameControllerInputMonitor(task: task, engine: controllerEngine))
}

@MainActor
private final class GameControllerInputMonitor: Resource {
    let task: Task<Void, Never>
    let engine: any GameControllerEngine

    init(task: Task<Void, Never>, engine: any GameControllerEngine) {
        self.task = task
        self.engine = engine
    }

    isolated deinit {
        task.cancel()
        engine.stopMonitoring()
    }
}
