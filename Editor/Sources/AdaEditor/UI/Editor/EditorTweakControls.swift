@_spi(AdaEngine) import AdaEngine
import Foundation

/// One control of a tweak group, bound to the open scene.
struct EditorTweakControlRow: View {
    let model: EditorTweaksViewModel
    let group: EditorTweakGroup
    let control: EditorTweakControl
    let binding: EditorTweakBinding
    let identifier: String
    let isNarrow: Bool
    /// Keeps number fields aligned when another control of the group names a unit.
    let reservesUnit: Bool

    @Environment(\.theme) private var theme

    private var value: String? {
        if case let .ready(value) = binding.state {
            return value
        }
        return nil
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if case let .broken(problem) = binding.state {
                label
                Text(verbatim: L10n.text(problem.reason))
                    .font(.system(size: 11))
                    .foregroundColor(theme.editorColors.danger)
            } else if isNarrow {
                label
                editor.frame(maxWidth: .infinity, alignment: .leading)
            } else {
                HStack(spacing: 8) {
                    label.frame(width: 92, alignment: .leading)
                    // A nested row only fills the panel when asked to.
                    editor.frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityIdentifier(identifier)
    }

    private var label: some View {
        Text(verbatim: control.label)
            .font(.system(size: 11))
            .foregroundColor(theme.editorColors.text)
    }

    @ViewBuilder
    private var editor: some View {
        switch control.kind {
        case .number: number
        case .toggle: toggle
        case .color: EditorTweakColorField(model: model, group: group, control: control, value: value, identifier: identifier)
        case .choice: choice
        }
    }

    private var number: some View {
        let minimum = control.min ?? 0
        let maximum = control.max ?? 1
        let isInteger = binding.field?.kind == .int
        let committed = model.committedValue(of: control, in: group)
        return HStack(spacing: 6) {
            EditorTweakSlider(
                value: value.flatMap(Double.init),
                range: minimum...maximum,
                step: control.step ?? (isInteger ? 1 : nil),
                onChange: { model.preview(String($0), control: control, in: group) },
                onEnd: { model.commit(String($0), control: control, in: group) },
                onCancel: { model.cancelInteraction() }
            )
            .frame(maxWidth: .infinity)
            .accessibilityLabel(control.label)
            .accessibilityIdentifier("\(identifier).Slider")
            EditorNumericField(
                title: control.label,
                value: value ?? "",
                displayOverride: value == nil ? L10n.tr("Mixed tweak value") : nil,
                rule: .init(
                    kind: isInteger ? .integer : .decimal,
                    minimum: minimum,
                    maximum: maximum,
                    step: control.step ?? (maximum - minimum) / 200,
                    adjustmentSeed: EditorTweakValue.number(minimum),
                    clampsTypedValue: true
                ),
                // An Undo or another edit ends typing, so an old draft never overwrites the newer value.
                revision: "\(identifier)|\(committed ?? "")",
                identity: identifier,
                isCurrent: { model.committedValue(of: control, in: group) == committed },
                preview: { raw in
                    if let raw {
                        model.preview(raw, control: control, in: group)
                    } else {
                        model.cancelInteraction()
                    }
                    return raw
                },
                preferredHeight: 24,
                commit: { model.commit($0, control: control, in: group) }
            )
            .frame(width: 64)
            .accessibilityIdentifier("\(identifier).Field")
            if reservesUnit {
                Text(verbatim: control.unit ?? "")
                    .font(.system(size: 11))
                    .foregroundColor(theme.editorColors.muted)
                    .frame(minWidth: 24, alignment: .leading)
            }
        }
    }

    private var toggle: some View {
        Toggle(
            value.map { L10n.tr($0 == "true" ? "On" : "Off") } ?? L10n.tr("Mixed tweak value"),
            isOn: Binding(
                get: { value == "true" },
                set: { model.commit(String($0), control: control, in: group) }
            )
        )
        .toggleStyle(.editorSettings(colors: theme.editorColors))
        .frame(maxWidth: .infinity)
        .accessibilityLabel(control.label)
        .accessibilityIdentifier("\(identifier).Toggle")
    }

    private var choice: some View {
        let options = control.options ?? []
        var labels = Dictionary(options.map { ($0.value, $0.label) }) { first, _ in first }
        labels[""] = L10n.tr("Mixed tweak value")
        return EditorEnumField(
            cases: options.map(\.value),
            selection: Binding(
                get: { value ?? "" },
                set: { model.commit($0, control: control, in: group) }
            ),
            accessibilityID: "\(identifier).Choice",
            labels: labels,
            localizesValues: false
        )
        .frame(maxWidth: .infinity)
        .accessibilityLabel(control.label)
    }
}

/// A colour swatch that opens the system picker, with a hex entry committed by Return.
struct EditorTweakColorField: View {
    let model: EditorTweaksViewModel
    let group: EditorTweakGroup
    let control: EditorTweakControl
    let value: String?
    let identifier: String

    @Environment(\.theme) private var theme
    @State private var draft: String?
    @State private var isInvalid = false

    /// The picked colour without alpha, or nil when the dialog was confirmed unchanged.
    static func pickedValue(_ picked: EditorInspectorColorValue, seed: EditorInspectorColorValue) -> String? {
        // The system dialog answers in 8-bit steps, so an untouched colour comes back slightly different.
        func steps(_ color: EditorInspectorColorValue) -> [Float] {
            [color.red, color.green, color.blue].map { ($0 * 255).rounded() }
        }
        guard steps(picked) != steps(seed) else {
            return nil
        }
        return text([picked.red, picked.green, picked.blue])
    }

    private static func text(_ components: [Float]) -> String {
        components.map { EditorTweakValue.number(Double($0)) }.joined(separator: ", ")
    }

    private var color: EditorInspectorColorValue {
        let components = value.map(EditorTweakValue.components) ?? []
        guard components.count == 4 else {
            return EditorInspectorColorValue(red: 0, green: 0, blue: 0, alpha: 0)
        }
        return EditorInspectorColorValue(red: Float(components[0]), green: Float(components[1]), blue: Float(components[2]), alpha: Float(components[3]))
    }

    private var hex: String {
        guard value != nil else {
            return ""
        }
        let text = color.hexString
        return color.alpha >= 1 ? String(text.dropLast(2)) : text
    }

    var body: some View {
        let colors = theme.editorColors
        let shown = color
        return HStack(spacing: 6) {
            #if os(macOS) || os(Windows)
                Button {
                    present(seed: value == nil ? EditorInspectorColorValue(red: 1, green: 1, blue: 1, alpha: 1) : shown)
                } label: {
                    swatch
                }
                .buttonStyle(EditorChromeHoverButtonStyle(theme: theme))
                .accessibilityLabel(L10n.text("Choose a colour for \(control.label)"))
                .accessibilityIdentifier("\(identifier).Picker")
            #else
                swatch
            #endif
            TextField(value == nil ? L10n.tr("Mixed tweak value") : "#RRGGBB", text: hexBinding, onSubmit: submit)
                .textFieldStyle(PlainTextFieldStyle())
                .font(.system(size: 11))
                .foregroundColor(colors.text)
                .padding(.horizontal, 7)
                .frame(maxWidth: .infinity, minHeight: 24, maxHeight: 24)
                .background(RoundedRectangleShape(cornerRadius: 5).fill(colors.surface))
                .overlay { RoundedRectangleShape(cornerRadius: 5).stroke(isInvalid ? colors.danger : colors.border, lineWidth: 1).allowsHitTesting(false) }
                .overlay(anchor: .bottomLeading) {
                    if isInvalid {
                        Text(L10n.text("Enter a colour like #FFCC00."))
                            .font(.system(size: 10))
                            .foregroundColor(colors.danger)
                            .offset(y: 13)
                            .allowsHitTesting(false)
                    }
                }
                .onChange(of: value) { _, _ in
                    draft = nil
                    isInvalid = false
                }
                .accessibilityLabel(control.label)
                .accessibilityIdentifier("\(identifier).Hex")
        }
        .frame(maxWidth: .infinity)
    }

    private var swatch: some View {
        let colors = theme.editorColors
        let shown = color
        // A mixed value has no single colour, and black would read as one.
        return RoundedRectangleShape(cornerRadius: 4)
            .fill(value == nil ? colors.surface : Color(red: shown.red, green: shown.green, blue: shown.blue))
            .overlay { RoundedRectangleShape(cornerRadius: 4).stroke(colors.border, lineWidth: 1) }
            .overlay {
                if value == nil {
                    Text("—")
                        .font(.system(size: 11))
                        .foregroundColor(colors.text)
                        .allowsHitTesting(false)
                }
            }
            .frame(width: 28, height: 22)
    }

    private var hexBinding: Binding<String> {
        Binding(
            get: { draft ?? hex },
            set: {
                draft = $0
                isInvalid = false
            }
        )
    }

    #if os(macOS) || os(Windows)
        private func present(seed: EditorInspectorColorValue) {
            EditorPlatformColorPicker.present(value: seed, supportsAlpha: false) { picked in
                #if os(Windows)
                    // The dialog also reports when it is confirmed without a choice.
                    guard let text = Self.pickedValue(picked, seed: seed) else {
                        return
                    }
                #else
                    let text = Self.text([picked.red, picked.green, picked.blue])
                #endif
                model.pick(text, control: control, in: group)
            }
        }
    #endif

    private func submit() {
        guard let draft else {
            return
        }
        guard let picked = EditorInspectorColorValue(hexText: draft) else {
            isInvalid = true
            return
        }
        // Six digits name a hue only; eight also set the alpha.
        let hasAlpha = draft.trimmingCharacters(in: .whitespacesAndNewlines).drop { $0 == "#" }.count == 8
        model.commit(Self.text(hasAlpha ? picked.components : Array(picked.components.prefix(3))), control: control, in: group)
        self.draft = nil
    }
}
