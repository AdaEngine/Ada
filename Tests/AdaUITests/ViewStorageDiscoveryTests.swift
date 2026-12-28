@testable import AdaUI
import AdaUtils
import Testing

@MainActor
struct ViewStorageDiscoveryTests {
    @Test
    func constructingAViewDiscoversStateOnce() throws {
        let probe = StorageProbe()
        let inputs = _ViewInputs(parentNode: nil, environment: EnvironmentValues())
        let view = CountingView(probe: probe)
        let node = CountingView._makeView(_ViewGraphNode(value: view), inputs: inputs).node

        #expect(probe.reads == 1)
        #expect(node.stateContainer != nil)
        view.value.wrappedValue = 42
        #expect(probe.lastValue == 42)
        let replacement = CountingView(probe: probe)
        node.update(from: CountingView._makeView(_ViewGraphNode(value: replacement), inputs: inputs).node)
        #expect(replacement.value.wrappedValue == 42)
    }

    @Test
    func reconciliationReusesTheDiscoveryMadeForTheReplacementValue() throws {
        let inputs = _ViewInputs(parentNode: nil)
        let original = StorageProbe()
        let replacement = StorageProbe()
        let node = inputs.makeNode(from: StatelessView(probe: original))
        let newNode = inputs.makeNode(from: StatelessView(probe: replacement))
        try #require(node.content is StatelessView)
        try #require(newNode.content is StatelessView)
        node.update(from: newNode)
        #expect(original.reads == 1)
        #expect(replacement.reads == 1)
        #expect(node.stateContainer == nil)
    }

    @Test
    func listAndTupleChildrenEachDiscoverStateOnce() throws {
        let first = StorageProbe()
        let second = StorageProbe()
        let inputs = _ViewListInputs(input: _ViewInputs(parentNode: nil, environment: EnvironmentValues()))
        let child = CountingView(probe: first)
        let list = CountingView._makeListView(_ViewGraphNode(value: child), inputs: inputs)
        #expect(first.reads == 1)
        #expect(list.outputs.first?.node.stateContainer != nil)

        let other = CountingView(probe: second)
        let tuple = ViewTuple(value: (EmptyView(), other))
        let children = ViewTuple._makeListView(_ViewGraphNode(value: tuple), inputs: inputs)
        #expect(second.reads == 1)
        #expect(children.outputs.count == 2)
        let node = try #require(children.outputs.last?.node)
        #expect(node.stateContainer != nil)
        other.value.wrappedValue = 8
        #expect(second.lastValue == 8)
        #expect(first.lastValue == 0)
    }

    @Test
    func forwardedNativeControlIsATerminalListChild() throws {
        let control = NativeControl(view: UIView())
        // The native adapter is a primitive. Its body has no value, so the
        // forwarding path must stop at its builder without reading the body.
        let terminalBody = \UIViewRepresentableView<NativeControl>.body
        #expect(type(of: terminalBody).valueType == Never.self)
        let inputs = _ViewListInputs(input: _ViewInputs(parentNode: nil))
        let list = NativeControl._makeListView(_ViewGraphNode(value: control), inputs: inputs)
        #expect(list.outputs.count == 1)
        let node = try #require(list.outputs.first?.node as? UIViewRepresentableNode<NativeControl>)
        #expect(node.stateContainer == nil)
        node.performLayout()
        #expect(node.view === control.view)
    }

    @Test
    func groupAndForwardingBodyDelegateDiscoveryToTheChild() throws {
        let grouped = StorageProbe()
        let forwarded = StorageProbe()
        let inputs = _ViewListInputs(input: _ViewInputs(parentNode: nil, environment: EnvironmentValues()))
        let groupedChild = CountingView(probe: grouped)
        let forwardedChild = CountingView(probe: forwarded)
        let group = Group { groupedChild }
        let first = Group._makeListView(_ViewGraphNode(value: group), inputs: inputs)
        let second = ForwardingView._makeListView(
            _ViewGraphNode(value: ForwardingView(child: forwardedChild)),
            inputs: inputs
        )

        #expect(grouped.reads == 1)
        #expect(forwarded.reads == 1)
        let firstNode = try #require(first.outputs.first?.node)
        let secondNode = try #require(second.outputs.first?.node)
        #expect(firstNode.stateContainer != nil)
        #expect(secondNode.stateContainer != nil)
        groupedChild.value.wrappedValue = 15
        forwardedChild.value.wrappedValue = 23
        #expect(grouped.lastValue == 15)
        #expect(forwarded.lastValue == 23)
    }
}

private struct NativeControl: UIViewRepresentable {
    let view: UIView
    func makeUIView(in _: Context) -> UIView { view }
    func updateUIView(_: UIView, in _: Context) {}
}

private struct ForwardingView: View {
    let child: CountingView
    var body: some View { child }
}

private struct StatelessView: View, @preconcurrency CustomReflectable {
    let probe: StorageProbe

    var customMirror: Mirror {
        probe.reads += 1
        return Mirror(self, children: ["probe": probe])
    }

    var body: some View { EmptyView().frame(width: 10, height: 10) }
}

@MainActor
private final class StorageProbe {
    var reads = 0
    var lastValue: Int?
}

private struct CountingView: View, @preconcurrency CustomReflectable {
    let probe: StorageProbe
    let value = State(wrappedValue: 0)

    var customMirror: Mirror {
        probe.reads += 1
        return Mirror(self, children: ["value": value])
    }

    var body: some View {
        probe.lastValue = value.wrappedValue
        return EmptyView()
    }
}
