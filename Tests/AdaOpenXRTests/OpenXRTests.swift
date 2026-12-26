import AdaEngine
@testable import AdaOpenXR
@_spi(Internal) import AdaRender
import COpenXR
import Testing

@Suite("OpenXR")
struct OpenXRTests {
    @Test func triggerRoutesAimWithoutSqueezeAndRequiresNeutralAfterLoss() {
        var state = XRInteractionState()
        var raw = AXHand()
        raw.grip.w = 1
        raw.aim.w = 1
        raw.aim.position.z = -0.5
        raw.gripValid = true
        raw.aimValid = true
        raw.active = 12
        func sample(_ trigger: Float) -> [SpatialGrip] {
            raw.trigger = trigger
            let side = state.update(raw, joints: [], side: .rightHand, time: 1)
            return OpenXRInput(
                left: OpenXRController(), right: state.controller,
                leftInteractor: OpenXRInteractor(), rightInteractor: side,
                head: .identity, floorBased: false, delta: 0, reset: false
            ).grips
        }
        #expect(sample(1).isEmpty)
        #expect(sample(0).isEmpty)
        let press = sample(0.8)
        #expect(press.first?.interactor == .rightHand)
        #expect(press.first?.ray?.origin.z == 0.5)
        #expect(press.first?.ray?.direction.z == 1)
        #expect(sample(0.5).count == 1)
        raw.aimValid = false
        #expect(sample(1).isEmpty)
        raw.aimValid = true
        #expect(sample(1).isEmpty)
        #expect(sample(0).isEmpty)
        #expect(sample(1).count == 1)
    }

    private func fingers(distance: Float = 0.06, curl: Bool = false, offset: Float = 0) -> [OpenXRJointSample?] {
        var samples = [OpenXRJointSample?](repeating: nil, count: OpenXRJoint.allCases.count)
        func put(_ joint: OpenXRJoint, _ x: Float, _ z: Float) {
            samples[joint.rawValue] = OpenXRJointSample(pose: Transform3D(translation: [x + offset, 0, z]), radius: 0.008)
        }
        put(.palm, 0, 0)
        put(.wrist, 0, -0.05)
        put(.thumbTip, distance, curl ? 0.01 : 0.12)
        for pair: (OpenXRJoint, OpenXRJoint) in [
            (.indexProximal, .indexTip), (.middleProximal, .middleTip), (.ringProximal, .ringTip), (.littleProximal, .littleTip)
        ] {
            put(pair.0, 0, 0.04)
            put(pair.1, 0, curl ? 0.01 : 0.12)
        }
        return samples
    }

    @Test func pinchEndsAtTrackedContactAndCancelsOnMissingJoint() {
        var state = XRInteractionState()
        func sample(_ joints: [OpenXRJointSample?]) -> OpenXRInteractor {
            state.update(AXHand(), joints: joints, side: .leftHand, time: 1)
        }
        let open = fingers()
        let pinched = fingers(distance: 0.01)
        _ = sample(open)
        #expect(sample(pinched).selection?.interactor == .leftHand)
        let released = sample(fingers(offset: 0.1))
        #expect(released.selection == nil)
        #expect(released.selectionEnd?.pose.origin.x == 0.13)
        #expect(sample(open).selectionEnd == nil)
        _ = sample(pinched)
        var lost = pinched
        lost[OpenXRJoint.indexTip.rawValue] = nil
        let interrupted = sample(lost)
        #expect(interrupted.selection == nil && interrupted.selectionEnd == nil)
        #expect(sample(pinched).selection == nil)
        #expect(sample(open).selectionEnd == nil)
    }

    @Test func capturedSideWaitsForReleaseWithoutBlockingOtherHand() {
        var routing = XRPanelRouting()
        let ray = Ray(origin: .zero, direction: [0, 0, 1])
        let target = SpatialGrip(interactor: .rightHand, pose: .identity, ray: ray)
        let holding = OpenXRInteractor(source: .controller, grab: .squeeze, grip: .identity)
        var input = OpenXRInput(
            left: OpenXRController(), right: OpenXRController(),
            leftInteractor: holding, rightInteractor: holding,
            head: .identity, floorBased: false, delta: 0, reset: false
        )
        input.rightInteractor.selection = target
        let captured = routing.gameplay(&input, remaining: SpatialInput())
        #expect(captured.grips.map(\.interactor) == [.leftHand])
        #expect(input.rightInteractor.grab == nil)
        input.rightInteractor = holding
        #expect(routing.gameplay(&input, remaining: SpatialInput()).grips.count == 1)
        input.rightInteractor = OpenXRInteractor(source: .controller)
        _ = routing.gameplay(&input, remaining: SpatialInput())
        input.rightInteractor = holding
        #expect(routing.gameplay(&input, remaining: SpatialInput()).grips.count == 2)
        input.rightInteractor = OpenXRInteractor(source: .controller, selection: target)
        let unclaimed = input.panelInput
        #expect(routing.gameplay(&input, remaining: unclaimed).grips.map(\.interactor) == [.leftHand])
    }

    @Test func pinchHysteresisAndDeliberateThrow() {
        var state = XRInteractionState()
        let open = state.update(AXHand(), joints: fingers(), side: .leftHand, time: 0)
        #expect(open.source == .hand && open.hand?.palm.isOpen == true)
        #expect(open.hand?.joints.count == 26)
        let start = state.update(AXHand(), joints: fingers(distance: 0.018), side: .leftHand, time: 10_000_000)
        #expect(start.grab == .pinch)
        let hold = state.update(AXHand(), joints: fingers(distance: 0.032, offset: 0.02), side: .leftHand, time: 20_000_000)
        #expect(hold.grab == .pinch)
        let release = state.update(AXHand(), joints: fingers(offset: 0.04), side: .leftHand, time: 30_000_000)
        #expect(release.grab == nil)
        #expect((release.releaseVelocity?.x ?? 0) > 1)
    }

    @Test func fistAndPointAreDistinctAndTrackingLossCancels() {
        var state = XRInteractionState()
        var point = fingers(curl: true)
        point[OpenXRJoint.indexTip.rawValue] = fingers()[OpenXRJoint.indexTip.rawValue]
        #expect(state.update(AXHand(), joints: point, side: .rightHand, time: 1).hand?.isPointing == true)
        _ = state.update(AXHand(), joints: fingers(), side: .rightHand, time: 2)
        let held = state.update(AXHand(), joints: fingers(curl: true), side: .rightHand, time: 3)
        #expect(held.grab == .fist)
        var partial = fingers(curl: true)
        partial[OpenXRJoint.middleTip.rawValue] = nil
        let lost = state.update(AXHand(), joints: partial, side: .rightHand, time: 4)
        #expect(lost.grab == nil && lost.releaseVelocity == nil)
        #expect(state.update(AXHand(), joints: fingers(curl: true), side: .rightHand, time: 5).grab == nil)
    }

    @Test func sourceSwitchDoesNotInheritGrip() {
        var state = XRInteractionState()
        var raw = AXHand()
        raw.grip.w = 1
        raw.gripValid = true
        raw.active = 8
        _ = state.update(raw, joints: [], side: .leftHand, time: 0)
        raw.squeeze = 1
        #expect(state.update(raw, joints: fingers(), side: .leftHand, time: 1).grab == .squeeze)
        let changed = state.update(AXHand(), joints: fingers(distance: 0.01), side: .leftHand, time: 2)
        #expect(changed.source == .hand && changed.grab == nil && changed.releaseVelocity == nil)
        #expect(state.update(raw, joints: [], side: .leftHand, time: 3).grab == nil)
    }

    @Test func neutralRequiresFullReleaseAfterLoss() {
        var state = XRInteractionState()
        _ = state.update(AXHand(), joints: fingers(), side: .leftHand, time: 1)
        _ = state.update(AXHand(), joints: fingers(distance: 0.018), side: .leftHand, time: 2)
        var partial = fingers()
        partial[OpenXRJoint.indexTip.rawValue] = nil
        _ = state.update(AXHand(), joints: partial, side: .leftHand, time: 3)
        _ = state.update(AXHand(), joints: fingers(distance: 0.032), side: .leftHand, time: 4)
        #expect(state.update(AXHand(), joints: fingers(distance: 0.02), side: .leftHand, time: 5).grab == nil)
        var bent = fingers()
        for joint in [OpenXRJoint.indexTip, .middleTip, .ringTip, .littleTip] {
            bent[joint.rawValue] = OpenXRJointSample(pose: Transform3D(translation: [0, 0, 0.06]), radius: nil)
        }
        state = XRInteractionState()
        _ = state.update(AXHand(), joints: bent, side: .leftHand, time: 6)
        #expect(state.update(AXHand(), joints: fingers(curl: true), side: .leftHand, time: 7).grab == nil)
    }

    @Test func closingFistDuringPinchDoesNotThrow() {
        var state = XRInteractionState()
        _ = state.update(AXHand(), joints: fingers(), side: .rightHand, time: 0)
        _ = state.update(AXHand(), joints: fingers(distance: 0.02), side: .rightHand, time: 10_000_000)
        let closed = state.update(AXHand(), joints: fingers(curl: true), side: .rightHand, time: 20_000_000)
        #expect(closed.grab == .pinch && closed.releaseVelocity == nil)
    }

    @Test func restingControllerDoesNotFlickerDuringBriefOcclusion() {
        var state = XRInteractionState()
        var raw = AXHand()
        raw.grip.w = 1
        raw.gripValid = true
        raw.active = 8
        _ = state.update(raw, joints: [], side: .leftHand, time: 0)
        #expect(state.update(raw, joints: fingers(), side: .leftHand, time: 500_000_000).source == .hand)
        #expect(state.update(raw, joints: [], side: .leftHand, time: 510_000_000).source == .unavailable)
        #expect(state.update(raw, joints: fingers(), side: .leftHand, time: 520_000_000).source == .hand)
        raw.trigger = 1
        #expect(state.update(raw, joints: fingers(), side: .leftHand, time: 530_000_000).source == .controller)
    }

    @Test func asymmetricFrustum() {
        var eye = AXEye()
        eye.left = atan(-0.5)
        eye.right = atan(1.5)
        eye.down = atan(-1.0)
        eye.up = atan(0.75)
        let matrix = EyeProjection(eye).makeClipView()
        let near = matrix * Vector4(-0.5, -1, 1, 1)
        let far = matrix * Vector4(3, 1.5, 2, 1)
        #expect(abs(near.x / near.w + 1) < 0.0001)
        #expect(abs(near.y / near.w + 1) < 0.0001)
        #expect(abs(far.x / far.w - 1) < 0.0001)
        #expect(abs(far.y / far.w - 1) < 0.0001)
        #expect(far.z / far.w > near.z / near.w)
    }

    @Test func gripLossRequiresRelease() {
        var state = GripLatch()
        let actual = [(true, 0), (true, 0.9), (false, 0.9), (true, 0.9), (true, 0), (true, 0.9)]
            .map { state.update(valid: $0.0, squeeze: Float($0.1)) }
        #expect(actual == [false, true, false, false, false, true])
    }

    @Test func alreadySqueezedOnResume() {
        var state = GripLatch()
        let samples: [Float] = [1, 0.45, 0, 0.8, 0.55, 0.2]
        let actual = samples.map { state.update(valid: true, squeeze: $0) }
        #expect(actual == [false, false, false, true, true, false])
    }

    @Test func forwardIsPositiveZ() {
        var pose = AXPose()
        pose.w = 1
        pose.position.z = -2
        #expect(pose.transform.origin == Vector3(0, 0, 2))
    }

    @Test func profileAndTrackingLossSuppressVelocityForOneController() {
        var left = GripLatch()
        var right = GripLatch()
        var hand = AXHand()
        hand.grip.w = 1
        hand.gripValid = true
        hand.velocity = AXVector(x: 1, y: 2, z: -3)
        hand.velocityValid = true
        hand.active = 8
        _ = OpenXRController(hand, origin: .identity, latch: &left)
        _ = OpenXRController(hand, origin: .identity, latch: &right)
        hand.squeeze = 1
        let held = OpenXRController(hand, origin: .identity, latch: &right)
        hand.gripValid = false
        let lost = OpenXRController(hand, origin: .identity, latch: &left)
        #expect(lost.velocity == nil)
        #expect(!lost.grabbing)
        #expect(held.grabbing)
        #expect(held.velocity == Vector3(1, 2, 3))
        hand.gripValid = true
        hand.reset = true
        let changed = OpenXRController(hand, origin: .identity, latch: &left)
        #expect(changed.velocity == nil)
        #expect(!changed.grabbing)
        #expect(changed.trigger == nil)
    }

    @Test func profileChangeDuringTrackedGripDiscardsReleaseVelocity() {
        var latch = GripLatch()
        var hand = AXHand()
        hand.grip.w = 1
        hand.gripValid = true
        hand.active = 8
        hand.velocity = AXVector(x: 0, y: 1, z: -5)
        hand.velocityValid = true
        _ = OpenXRController(hand, origin: .identity, latch: &latch)
        hand.squeeze = 1
        let held = OpenXRController(hand, origin: .identity, latch: &latch)
        #expect(held.grabbing && held.velocity != nil)
        hand.reset = true
        hand.squeeze = 0
        let release = OpenXRController(hand, origin: .identity, latch: &latch)
        #expect(release.grip != nil)
        #expect(!release.grabbing)
        #expect(release.velocity == nil)
    }
}

@MainActor
struct XRPanelTests {
    @Test func nearPinchRespectsOpaqueDepthAndCancellation() async throws {
        if unsafe RenderEngine.shared == nil {
            unsafe RenderEngine.configurations.preferredBackend = .headless
            try RenderEngine.setupRenderEngine()
        }
        let world = World()
        world.insertResource(SpatialTrackingFrame())
        var clicks = 0
        let view = SpatialView { _ in } attachments: {
            Attachment(id: "test") {
                Button("Test") { clicks += 1 }.frame(width: 100, height: 100)
            }
            .frame(width: 0.1, height: 0.1)
            .position(x: 0, y: 0, z: 1)
        }
        let session = SpatialSession(view, in: world, rendersThroughCamera: true)
        defer { session.stop() }
        try await session.start()
        let finger = SpatialGrip(interactor: .leftHand, pose: Transform3D(translation: [0, 0, 1]))
        func step(_ phase: SpatialPhase) {
            var input = SpatialInput()
            if phase == .began { input.grips.append(finger) }
            else { input.transitions.append((finger, phase)) }
            world.insertResource(input)
            session.tick(delta: 0.01)
        }
        session.tick(delta: 0)
        step(.began)
        step(.ended)
        #expect(clicks == 1)
        step(.began)
        session.interrupt()
        step(.ended)
        #expect(clicks == 1)
        let device = try #require(unsafe RenderEngine.shared?.renderDevice)
        let mesh = Mesh.generateCube(size: [0.2, 0.2, 0.1], renderDevice: device)
        world.spawn("Cover") {
            Mesh3DComponent(mesh: mesh, materials: [PBRMaterial()])
            Transform(position: [0, 0, 0.5])
        }
        step(.began)
        step(.ended)
        #expect(clicks == 1, "A pinch behind an opaque cover must not click")
    }
}
