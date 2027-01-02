import AdaApp
import AdaECS
@_spi(Internal) import AdaRender
import AdaScene
import AdaTransform
import Math
import Testing

extension Camera3DFrameTests {
    @Test("The final frustum follows the 3D rig without overwriting the 2D view")
    func preservesOrthographicView() async throws {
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
        let overlay = world.spawn("Overlay", bundle: Camera2D(camera: Camera(renderTarget: texture)))
        await world.runScheduler(.postUpdate)
        await world.runScheduler(.preUpdate)

        let before = try #require(overlay.components[GlobalViewUniform.self]).viewMatrix
        let move = Transform(position: [5, 1, 0])
        eye.components[Transform.self] = move
        overlay.components[Transform.self] = move
        await world.runScheduler(.postUpdate)

        let pose = try #require(eye.components[GlobalTransform.self]).matrix
        let overlayPose = try #require(overlay.components[GlobalTransform.self]).matrix
        let camera = try #require(eye.components[Camera.self])
        #expect(pose.origin == Vector3(5, 1, 0))
        #expect(overlayPose == pose)
        #expect(before != overlayPose.inverse)
        #expect(overlay.components[CameraRenderGraph.self] != nil)
        #expect(overlay.components[GlobalViewUniform.self]?.viewMatrix == before)
        #expect(camera.computedData.frustum == camera.projection.makeFrustum(from: pose.inverse))
    }
}
