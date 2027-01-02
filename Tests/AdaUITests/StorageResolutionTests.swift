@testable import AdaPlatform
@testable import AdaUI
import AdaUtils
import Math
import Testing

@MainActor
@Suite(.serialized)
struct StorageResolutionTests {
    init() async throws { try Application.prepareForTest() }

    @Test
    func mountedBodyDiscoversPropertiesOnceAndRetainsIndependentState() throws {
        let capture = StorageResolutionCapture()
        let tester = ViewTester { StorageResolutionProbe(capture: capture) }
        #expect(capture.firstBuildScans == 1)
        capture.width.wrappedValue = 91
        capture.height.wrappedValue = 43
        tester.containerView.updateRootView(StorageResolutionProbe(capture: capture))
        tester.performLayout()
        let node = try #require(tester.findNodeByAccessibilityIdentifier("sized"))
        #expect(node.frame.size == Size(width: 91, height: 43))
        #expect(capture.width.wrappedValue == 91)
        #expect(capture.height.wrappedValue == 43)
    }

    @Test
    func listBindsStateAndProvidesEnvironmentInOnePass() throws {
        var environment = EnvironmentValues()
        environment.scaleFactor = 3
        let inputs = _ViewInputs(environment: environment)
        let capture = StorageResolutionCapture()
        let probe = StorageResolutionProbe(capture: capture)
        let result = StorageResolutionProbe._makeListView(
            _ViewGraphNode(value: probe), inputs: _ViewListInputs(input: inputs)
        )
        #expect(capture.firstBuildScans == 1)
        #expect(capture.scale == 3)
        #expect(result.outputs.first?.node.stateContainer != nil)
        #expect(inputs.propertyStorages.isEmpty)
    }

    @Test
    func directWrapperInAnOptionalViewStillRegistersItsStorage() {
        let inputs = _ViewInputs(environment: EnvironmentValues())
        let view = DirectPropertyView()
        let wrapped: DirectPropertyView? = view
        let child = inputs.resolveStorages(in: wrapped)
        #expect(child.propertyStorages.count == 1)
        #expect(child.propertyStorages.first?.storage === view.storage)
        #expect(view.storage.propertyName == "some")
        let empty: DirectPropertyView? = nil
        #expect(inputs.resolveStorages(in: empty).propertyStorages.isEmpty)
        let tuple = ViewTuple(value: view)
        #expect(inputs.resolveStorages(in: tuple).propertyStorages.first?.storage === view.storage)
        let keyed = IDView(id: 1, content: view)
        #expect(inputs.resolveStorages(in: keyed).propertyStorages.first?.storage === view.storage)
    }

    @Test
    func unownedDiscoverySkipsUnboundStateAndRetainsContextProperties() {
        let inputs = _ViewInputs(environment: EnvironmentValues())
        let probe = StorageResolutionProbe(capture: StorageResolutionCapture())
        let resolved = inputs.resolveStorages(in: probe)
        #expect(resolved.propertyStorages.map { $0.storage.propertyName } == ["_scale"])
    }
}

@MainActor
private final class StorageResolutionCapture {
    var scans = 0
    var firstBuildScans: Int?
    var width: Binding<Float> = .constant(0)
    var height: Binding<Float> = .constant(0)
    var scale: Float = 0
}

private struct StorageResolutionProbe: View, @preconcurrency CustomReflectable {
    let capture: StorageResolutionCapture
    @State private var width: Float = 20
    @State private var height: Float = 30
    @Environment(\.scaleFactor) private var scale

    var customMirror: Mirror {
        capture.scans += 1
        return Mirror(self, children: ["width": __width, "_scale": _scale, "height": __height], displayStyle: .struct)
    }

    var body: some View {
        if capture.firstBuildScans == nil { capture.firstBuildScans = capture.scans }
        capture.width = $width
        capture.height = $height
        capture.scale = scale
        return Color.red.frame(width: width, height: height).accessibilityIdentifier("sized")
    }
}

private struct DirectPropertyView: View, PropertyStoragable {
    let storage = UpdatablePropertyStorage()
    var body: some View { EmptyView() }
}
