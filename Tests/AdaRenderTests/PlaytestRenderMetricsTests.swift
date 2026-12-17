import AdaECS
@_spi(AdaEngine) @testable import AdaRender
import Testing

@Suite
struct PlaytestRenderMetricsTests {
    @Test
    func submittedGeometryCountsInstancesAndMarksUnknownArguments() {
        var counts = PlaytestRenderMetrics.Snapshot()
        counts.recordDirect(.triangle, elements: 6, instances: 2, isIndexed: true)
        counts.recordDirect(.triangleStrip, elements: 5, instances: 1, isIndexed: false)
        counts.recordDirect(.line, elements: 4, instances: 3, isIndexed: false)

        #expect(counts.drawCommands == 3)
        #expect(counts.submittedTriangles == 7)
        #expect(counts.submittedVertexReferences == 29)
        #expect(!counts.hasPartialGeometry)

        counts.recordIndirect()

        #expect(counts.drawCommands == 4)
        #expect(counts.submittedTriangles == 7)
        #expect(counts.submittedVertexReferences == 29)
        #expect(counts.hasPartialGeometry)
    }

    @Test
    func cameraOnlySamplingKeepsSubgraphOrderAndFiltersOtherOutputs() throws {
        let metrics = PlaytestRenderMetrics()
        let output = makeTexture()
        let otherOutput = makeTexture()
        let world = World()
        let first = world.spawn("First extracted camera") {
            Camera(renderTarget: output)
            ExtractedCameraSource(entityId: 1)
        }
        let other = world.spawn("Other extracted camera") {
            Camera(renderTarget: otherOutput)
            ExtractedCameraSource(entityId: 2)
        }
        let last = world.spawn("Last extracted camera") {
            Camera(renderTarget: output)
            ExtractedCameraSource(entityId: 3)
        }

        metrics.recordsCameraOrder = true
        let frame = try #require(metrics.beginFrame(for: output))
        #expect(!frame.recordsCounts)
        frame.recordCameras([last, other, first])
        #expect(metrics.renderedCameraOrder(for: output) == [3, 1])
        #expect(metrics.renderedCameraOrder(for: otherOutput) == nil)
        #expect(metrics.snapshot(for: output) == nil)

        metrics.isEnabled = true
        metrics.recordsCameraOrder = false
        metrics.recordsCameraOrder = true
        frame.recordCameras([first, last])
        #expect(metrics.renderedCameraOrder(for: output) == nil)
    }

    @Test
    func snapshotsBelongToOneOutputAndOneReservation() throws {
        let metrics = PlaytestRenderMetrics()
        let output = makeTexture()
        let otherOutput = makeTexture()
        #expect(metrics.beginFrame(for: output) == nil)

        metrics.isEnabled = true
        let first = try #require(metrics.beginFrame(for: output))
        let next = try #require(metrics.beginFrame(for: output))
        let recorder = PlaytestRenderMetrics.Recorder()
        var submitted = PlaytestRenderMetrics.Snapshot()
        submitted.recordDirect(.triangle, elements: 9, instances: 1, isIndexed: true)
        recorder.merge(submitted)
        first.finish(recorder.snapshot)
        #expect(metrics.snapshot(for: output) == nil)

        next.finish(recorder.snapshot)
        #expect(metrics.snapshot(for: output)?.drawCommands == 1)
        #expect(metrics.snapshot(for: output)?.submittedTriangles == 3)
        #expect(metrics.snapshot(for: otherOutput) == nil)

        let inFlight = try #require(metrics.beginFrame(for: output))
        #expect(metrics.snapshot(for: output) == nil)
        metrics.isEnabled = false
        metrics.isEnabled = true
        inFlight.finish(recorder.snapshot)
        #expect(metrics.snapshot(for: output) == nil)

        let empty = try #require(metrics.beginFrame(for: output))
        empty.finish(.init())
        #expect(metrics.snapshot(for: output)?.drawCommands == 0)
    }

    private func makeTexture() -> RenderTexture {
        let device = HeadlessRenderBackend().renderDevice
        let descriptor = TextureDescriptor(width: 8, height: 8, pixelFormat: .bgra8, textureUsage: [.renderTarget], textureType: .texture2D)
        return RenderTexture(
            gpuTexture: device.createTexture(from: descriptor),
            sampler: device.createSampler(from: descriptor.samplerDescription),
            format: descriptor.pixelFormat,
            scaleFactor: 1
        )
    }
}
