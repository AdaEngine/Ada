import AdaApp
import AdaECS
@_spi(Internal) import AdaRender
import AdaScene
import AdaTransform
import Math
import Testing

@MainActor
@Suite("3D camera frame consistency", .serialized)
struct Camera3DFrameTests {
    @Test("The rendered view follows same-frame camera and parent movement", arguments: [false, true])
    func publishesFinalView(parented: Bool) async throws {
        if unsafe RenderEngine.shared == nil {
            unsafe RenderEngine.configurations.preferredBackend = .headless
            try RenderEngine.setupRenderEngine()
        }
        let world = World()
        let app = AppWorlds(main: world)
        app.addPlugin(TransformPlugin()).addPlugin(CameraPlugin()).addPlugin(Model3DPlugin())
        try await app.build()
        let texture = RenderTexture(size: SizeInt(width: 320, height: 180), scaleFactor: 1, format: .bgra8)
        let eye = world.spawn("Eye", bundle: Camera3D(camera: Camera(renderTarget: texture)))
        let mount = world.spawn("Mount") { Transform() }
        if parented { mount.addChild(eye) }
        let overlay = world.spawn("Overlay") {
            Camera(renderTarget: texture)
            Transform()
        }
        await world.runScheduler(.postUpdate)
        await world.runScheduler(.preUpdate)

        // Gameplay moves the rig and changes the lens after the early viewport update.
        let mover = parented ? mount : eye
        mover.components[Transform.self] = Transform(
            rotation: Quat(axis: .up, angle: 0.41), position: [1.25, 0.37, -2.04]
        )
        let lens = PerspectiveProjection(near: 0.018, far: 240, fieldOfView: .degrees(77))
        eye.components[Camera.self]?.projection = .perspective(lens)
        let earlyOverlay = try #require(overlay.components[GlobalViewUniform.self])
        overlay.components[Transform.self] = Transform(position: [5, 1, 0])
        await world.runScheduler(.postUpdate)

        let pose = try #require(eye.components[GlobalTransform.self]).matrix
        let view = try #require(eye.components[GlobalViewUniform.self])
        let camera = try #require(eye.components[Camera.self])
        #expect(pose.origin == Vector3(1.25, 0.37, -2.04))
        #expect(view.viewMatrix == pose.inverse)
        #expect(camera.viewMatrix == view.viewMatrix)
        #expect(view.projectionMatrix == lens.makeClipView())
        #expect(view.viewProjectionMatrix == lens.makeClipView() * pose.inverse)
        #expect(overlay.components[GlobalViewUniform.self]?.viewMatrix == earlyOverlay.viewMatrix)
    }
}
