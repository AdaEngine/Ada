import AdaUI

extension NativeViewSession {
    @MainActor
    final class Subviews {
        var views: [AnyView]
        init(_ views: [AnyView] = []) { self.views = views }
    }

    /// State storage is owned by AdaUI at this particular structural placement.
    struct StatefulChild: View {
        let frame: Frame
        let slots: Set<Int>
        let render: Render
        @State private var values: [UIValue]

        init(frame: Frame, slots: Set<Int>, render: @escaping Render) {
            self.frame = frame
            self.slots = slots
            self.render = render
            _values = State(initialValue: frame.values)
        }

        var body: some View { content() }

        private func content() -> AnyView {
            var local = frame
            for slot in slots {
                guard values.indices.contains(slot) else {
                    return AnyView(EmptyView())
                }
                local.values[slot] = values[slot]
                local.bindings[slot] = WritableValue(Binding(
                    get: { values[slot] },
                    set: { values[slot] = $0 }
                ))
            }
            return renderChild(local, render: render)
        }
    }

    /// Resolves an immutable item snapshot when the native lazy layout requests a row.
    struct DetachedRow: View {
        let frame: Frame
        let value: UIValue
        let render: Render

        var body: some View { content() }

        private func content() -> AnyView {
            var local = frame
            local.values.append(value)
            return renderChild(local, render: render)
        }
    }

    private static func renderChild(_ frame: Frame, render: Render) -> AnyView {
        do {
            return try render(frame, Budget())
        } catch {
            let diagnostic = error as? UIDiagnostic ?? UIDiagnostic(String(describing: error))
            frame.snapshot?.report(diagnostic)
            return AnyView(Text(diagnostic.message))
        }
    }
}
