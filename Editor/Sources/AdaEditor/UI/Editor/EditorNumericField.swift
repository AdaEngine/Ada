@_spi(AdaEngine) import AdaEngine
import Foundation
import Math

enum EditorMonospaceFont {
    private static let resource: FontResource? = Bundle.editor.url(
        forResource: "JetBrainsMono-Regular",
        withExtension: "ttf",
        subdirectory: "Assets/Fonts"
    ).flatMap { FontResource.custom(fontPath: $0) }

    static func font(size: Double) -> Font {
        guard let resource else {
            return .system(size: size)
        }
        return Font(fontResource: resource, pointSize: size)
    }
}

struct EditorNumericField: View {
    enum Kind: Equatable { case decimal, integer, unsigned }

    enum Appearance: Equatable {
        case standard
        case mobileInspector
        case desktopTransform

        var valueFont: Font {
            switch self {
            case .standard: .system(size: 11)
            case .mobileInspector: EditorMonospaceFont.font(size: 14)
            case .desktopTransform: EditorMonospaceFont.font(size: 12)
            }
        }

        var cornerRadius: Float {
            switch self {
            case .standard: AdaEngineStyleLayoutSpec.workspaceControlRadius
            case .mobileInspector: 12
            case .desktopTransform: 8
            }
        }

        var axisInset: Float {
            switch self {
            case .standard: AdaEngineStyleLayoutSpec.usesCompactWorkspace ? 18 : 24
            case .mobileInspector: 29
            case .desktopTransform: 23
            }
        }

        func restingFill(in colors: EditorThemeColors) -> Color {
            switch self {
            case .standard:
                colors.surface
            case .mobileInspector:
                colors.background.opacity(0.65)
            case .desktopTransform:
                Color(red: colors.surfaceElevated.red * 0.7, green: colors.surfaceElevated.green * 0.7, blue: colors.surfaceElevated.blue * 0.7)
            }
        }
    }

    struct Rejection: LocalizedError {
        let errorDescription: String?

        init(_ message: String) { errorDescription = message }
    }

    struct Rule {
        var kind = Kind.decimal
        var minimum: Double?
        var maximum: Double?
        var step: Double = 0.01
        var specialText: String?
        var acceptsEmpty = false
        var adjustmentSeed: String?
        var clampsTypedValue = false

        func number(_ text: String) -> EditorNumericValue? {
            switch kind {
            case .decimal: Double(text).flatMap { $0.isFinite ? .decimal($0) : nil }
            case .integer: Int64(text).map(EditorNumericValue.integer)
            case .unsigned: UInt64(text).map(EditorNumericValue.unsigned)
            }
        }

        func contains(_ number: EditorNumericValue) -> Bool {
            (minimum.map { number.approximate >= $0 } ?? true) && (maximum.map { number.approximate <= $0 } ?? true)
        }
    }

    private struct Adjustment {
        let initial: EditorNumericValue
        let preview: ((String?) throws -> String?)?
        let commit: (String) throws -> Void
        var anchor: EditorNumericValue
        var raw: EditorNumericValue
        var lastValidSource: EditorNumericValue
        var displayed: String
        var pixels: Float = 0
        var ticks: Float = 0
        var steps = 0
    }

    let title: String
    let value: String
    var readValue: (() -> String)?
    /// Sampled values can change between view updates. Freeze the edit target
    /// on press and cancel an active gesture when its source moves on.
    var liveRevision: (() -> String)?
    var axis: String?
    var displayOverride: String?
    var rule = Rule()
    var revision = ""
    var identity = ""
    var isCurrent: () -> Bool = { true }
    var activate: () -> Bool = { false }
    var preview: ((String?) throws -> String?)?
    var preferredHeight: Float?
    var appearance = Appearance.standard
    var onBegin: (() -> Void)?
    var onSubmit: (() -> Void)?
    let commit: (String) throws -> Void

    @Environment(\.theme) private var theme
    @Environment(\.isEnabled) private var isEnabled
    @State private var state = TextFieldHorizontalAdjustment.State.idle
    @State private var draft = ""
    @State private var activeRevision: String?
    @State private var adjustment: Adjustment?
    @State private var error: String?

    static var height: Float {
        #if os(iOS)
            44
        #else
            32
        #endif
    }

    private var axisWidth: Float { appearance.axisInset }
    private var fieldHeight: Float {
        #if os(iOS)
            Self.height
        #else
            preferredHeight ?? Self.height
        #endif
    }

    static func bound(
        _ title: String,
        text: Binding<String>,
        axis: String? = nil,
        rule: Rule = .init(),
        context: @escaping () -> String = { "" },
        height: Float? = nil,
        appearance: Appearance = .standard,
        preview: ((String?) throws -> String?)? = nil,
        activate: @escaping () -> Bool = { false },
        onSubmit: (() -> Void)? = nil
    ) -> Self {
        let value = text.wrappedValue
        let owner = context()
        return Self(
            title: title,
            value: value,
            readValue: { text.wrappedValue },
            axis: axis,
            rule: rule,
            revision: "\(owner)|\(value)",
            identity: owner,
            isCurrent: { context() == owner && text.wrappedValue == value },
            activate: activate,
            preview: preview,
            preferredHeight: height,
            appearance: appearance,
            onSubmit: onSubmit,
            commit: { text.wrappedValue = $0 }
        )
    }

    var body: some View {
        if appearance == .desktopTransform {
            VStack(alignment: .leading, spacing: 3) {
                input
                if let error {
                    Text(verbatim: error)
                        .font(.system(size: 10))
                        .foregroundColor(theme.editorColors.controlDestructive)
                        .lineLimit(nil)
                        .fixedSize(horizontal: false, vertical: true)
                        .allowsHitTesting(false)
                }
            }
        } else {
            input
        }
    }

    private var input: some View {
        let colors = theme.editorColors
        let active = state == .editing || state == .adjusting || state == .focused
        let radius = appearance.cornerRadius
        let field = RoundedRectangleShape(cornerRadius: radius)
        let restingFill = appearance.restingFill(in: colors)
        let label = axis.map { L10n.text("\(L10n.tr(title)), \($0) axis") } ?? L10n.tr(title)
        return TextField(label, text: .init(get: displayText, set: { draft = $0; error = nil }))
            .horizontalAdjustment(TextFieldHorizontalAdjustment(
                revision: revision,
                identity: identity,
                leadingInset: axis == nil ? 0 : axisWidth,
                isCurrent: {
                    guard isCurrent() else {
                        return false
                    }
                    guard let activeRevision else {
                        return true
                    }
                    return liveRevision?() == activeRevision
                },
                activate: activate,
                beginEditing: {
                    error = nil
                    draft = localized(inputValue)
                    return draft
                },
                endEditing: submit,
                onAdjustment: adjust,
                onStateChange: { next in
                    if let liveRevision {
                        if next == .pressed || next == .editing || next == .adjusting {
                            if activeRevision == nil { activeRevision = liveRevision() }
                        } else if activeRevision != nil {
                            activeRevision = nil
                        }
                    }
                    if next != state && (next == .editing || next == .adjusting) { onBegin?() }
                    state = next
                }
            ))
            .textFieldStyle(PlainTextFieldStyle())
            .font(appearance.valueFont)
            .foregroundColor(isEnabled ? colors.text : colors.muted)
            .frame(minWidth: 0, maxWidth: .infinity, minHeight: fieldHeight, maxHeight: fieldHeight)
            .background(field.fill(state == .adjusting ? colors.blue.opacity(0.18) : state == .pressed ? colors.border : restingFill))
            .overlay(anchor: .leading) {
                if let axis {
                    axisBadge(axis, colors: colors, radius: radius)
                }
            }
            .overlay(anchor: .bottomLeading) {
                if state == .adjusting, let adjustment {
                    scale(adjustment)
                }
            }
            .overlay {
                if state == .hover, inputValue.count <= 8 {
                    GeometryReader { geometry in
                        if geometry.size.width >= (axis == nil ? 96 : 120) {
                            HStack {
                                Spacer()
                                Text("\u{EA18}").font(AdaEditorMaterialSymbolFont.font(size: 13))
                                    .foregroundColor(colors.muted)
                                    .padding(.trailing, 7)
                            }
                            .frame(height: fieldHeight)
                        }
                    }
                    .allowsHitTesting(false)
                }
            }
            .overlay {
                field.stroke(error != nil ? .red : active ? colors.blue : state == .hover ? colors.muted : colors.border, lineWidth: 1)
                    .allowsHitTesting(false)
            }
            .overlay(anchor: .bottomLeading) {
                if appearance != .desktopTransform, let error {
                    Text(verbatim: error).font(.system(size: 10)).foregroundColor(.red)
                        .padding(.horizontal, 4)
                        .background(field.fill(colors.surfaceElevated))
                        .offset(y: 13)
                        .allowsHitTesting(false)
                }
            }
    }

    @ViewBuilder
    private func axisBadge(_ axis: String, colors: EditorThemeColors, radius: Float) -> some View {
        if appearance != .standard {
            let mobile = appearance == .mobileInspector
            let tint = switch axis {
            case "X": colors.controlDestructive
            case "Y": colors.controlPositive
            case "Z": colors.controlInfo
            case "W": colors.controlInspect
            default: colors.muted
            }
            Text(axis)
                .font(.system(size: mobile ? 12 : 10, weight: .semibold))
                .foregroundColor(isEnabled || mobile ? tint : tint.opacity(0.78))
                .frame(width: mobile ? 20 : 18, height: mobile ? 24 : 19)
                .background(RoundedRectangleShape(cornerRadius: mobile ? 6 : 4).fill(tint.opacity(0.16)))
                .padding(.leading, mobile ? 7 : 5)
                .allowsHitTesting(false)
        } else {
            Text(axis)
                .font(.system(size: 10, weight: .bold))
                .foregroundColor(.white)
                .frame(width: axisWidth, height: fieldHeight)
                .background(RoundedRectangleShape(cornerRadius: radius).fill(Self.axisColor(axis, fallback: colors.muted)))
                .allowsHitTesting(false)
        }
    }

    private var inputValue: String {
        liveRevision == nil ? value : (readValue?() ?? value)
    }

    private func displayText() -> String {
        if state == .editing {
            return draft
        }
        // A live scene drag updates the binding without invalidating the Inspector subtree.
        let text = adjustment?.displayed ?? displayOverride ?? readValue?() ?? value
        return localized(rule.number(text)?.displayText ?? text)
    }

    private func localized(_ text: String) -> String {
        guard rule.kind == .decimal, rule.number(text) != nil, EditorLocalization.shared.language == .russian else {
            return text
        }
        return text.replacingOccurrences(of: ".", with: ",")
    }

    private func submit(_ text: String, _ reason: TextFieldHorizontalAdjustment.EditingEnd) -> Bool {
        error = nil
        guard reason != .cancelled else {
            return true
        }
        if text == localized(inputValue) {
            if reason == .submit { onSubmit?() }
            return true
        }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "−", with: "-")
        let normalized = EditorLocalization.shared.language == .russian ? trimmed.replacingOccurrences(of: ",", with: ".") : trimmed
        do {
            if trimmed.isEmpty, rule.acceptsEmpty {
                try commit("")
            } else if let specialText = rule.specialText, trimmed.localizedCaseInsensitiveCompare(specialText) == .orderedSame {
                try commit(specialText)
            } else if let parsed = rule.number(normalized), rule.contains(parsed) || rule.clampsTypedValue {
                let accepted = rule.clampsTypedValue ? parsed.clamped(to: rule) : parsed
                if accepted != rule.number(inputValue) { try commit(accepted.text) }
            } else if reason == .submit {
                if let minimum = rule.minimum, let maximum = rule.maximum, rule.number(normalized) != nil {
                    error = L10n.text("Enter a number from \(minimum) to \(maximum).")
                } else {
                    error = rule.kind == .decimal ? L10n.tr("Enter a number.") : L10n.tr("Enter a whole number.")
                }
                return false
            }
            if reason == .submit { onSubmit?() }
        } catch {
            if reason == .submit {
                self.error = error.localizedDescription
                return false
            }
        }
        return true
    }

    private func adjust(_ event: TextFieldHorizontalAdjustment.Event) {
        switch event {
        case .moved(let delta): move(delta)
        case .cancelled: clearAdjustment()
        case .committed:
            let completed = adjustment
            clearAdjustment()
            if let completed, completed.lastValidSource != completed.initial {
                commitAdjustment(completed.lastValidSource, using: completed.commit)
            }
        case .step(let direction):
            guard let initial = adjustmentStart() else {
                return
            }
            let next = initial.advanced(by: direction, rule: rule)
            if next != initial { commitAdjustment(next, using: commit) }
        }
    }

    private func move(_ delta: Float) {
        guard delta.isFinite, let initial = adjustment?.initial ?? adjustmentStart() else {
            return
        }
        var drag = adjustment ?? Adjustment(
            initial: initial,
            preview: preview,
            commit: commit,
            anchor: initial,
            raw: initial,
            lastValidSource: initial,
            displayed: inputValue
        )
        drag.pixels += delta
        drag.ticks = (drag.ticks + delta).truncatingRemainder(dividingBy: 8)
        guard let steps = Int(exactly: (drag.pixels / 3).rounded(.towardZero)) else {
            return
        }
        drag.pixels -= Float(steps) * 3
        let previous = drag.raw
        let (totalSteps, overflow) = drag.steps.addingReportingOverflow(steps)
        guard !overflow else {
            return
        }
        drag.steps = totalSteps
        drag.raw = drag.anchor.advanced(by: drag.steps, rule: rule)
        if delta < 0 && (rule.minimum.map { drag.raw.approximate <= $0 } ?? false) ||
            delta > 0 && (rule.maximum.map { drag.raw.approximate >= $0 } ?? false) {
            drag.pixels = 0
            drag.anchor = drag.raw
            drag.steps = 0
        }
        if drag.raw != previous {
            do {
                drag.displayed = try drag.preview?(drag.raw.text) ?? drag.raw.text
                drag.lastValidSource = drag.raw
            } catch {
                // A coupled value may be invalid at a single step. Keep the last valid preview.
            }
        }
        adjustment = drag
    }

    private func adjustmentStart() -> EditorNumericValue? {
        rule.number(inputValue) ?? rule.adjustmentSeed.flatMap(rule.number)
    }

    private func clearAdjustment() {
        let preview = adjustment?.preview
        adjustment = nil
        _ = try? preview?(nil)
    }

    private func commitAdjustment(_ number: EditorNumericValue, using commit: (String) throws -> Void) {
        do {
            try commit(number.text)
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func scale(_ drag: Adjustment) -> some View {
        let colors = theme.editorColors
        return Canvas { context, size in
            if let minimum = rule.minimum, let maximum = rule.maximum, minimum < maximum,
               let value = rule.number(drag.displayed)?.approximate {
                let fraction = Float(max(0, min(1, (value - minimum) / (maximum - minimum))))
                context.drawRect(Rect(x: 0, y: -3, width: size.width, height: 2), color: colors.border)
                context.drawRect(Rect(x: 0, y: -3, width: size.width * fraction, height: 2), color: colors.blue)
            } else {
                let firstTick = drag.ticks < 0 ? drag.ticks + 8 : drag.ticks
                for x in stride(from: firstTick, to: size.width, by: 8) {
                    context.drawRect(Rect(x: x, y: -3, width: 1, height: 3), color: colors.muted)
                }
                context.drawRect(Rect(x: size.width * 0.5, y: -4, width: 2, height: 4), color: colors.blue)
            }
        }
        .frame(height: 4)
        .padding(.leading, axis == nil ? 8 : axisWidth + 8)
        .padding(.trailing, 8)
        .padding(.bottom, 3)
    }

    static func axisColor(_ axis: String, fallback: Color) -> Color {
        switch axis {
        case "X", "R": Color(red: 0.78, green: 0.24, blue: 0.28)
        case "Y", "G": Color(red: 0.24, green: 0.60, blue: 0.31)
        case "Z", "B": Color(red: 0.22, green: 0.43, blue: 0.82)
        case "W": Color(red: 0.57, green: 0.32, blue: 0.76)
        default: fallback
        }
    }
}

enum EditorNumericValue: Equatable {
    case decimal(Double)
    case integer(Int64)
    case unsigned(UInt64)

    var text: String {
        switch self {
        case .decimal(let value): value == 0 ? "0" : String(value)
        case .integer(let value): String(value)
        case .unsigned(let value): String(value)
        }
    }

    var displayText: String {
        if case .decimal(let value) = self {
            return value == 0 ? "0" : String(format: "%.6g", value)
        }
        return text
    }

    var approximate: Double {
        switch self {
        case .decimal(let value): value
        case .integer(let value): Double(value)
        case .unsigned(let value): Double(value)
        }
    }

    func advanced(by steps: Int, rule: EditorNumericField.Rule) -> Self {
        guard steps != 0 else {
            return self
        }
        let candidate: Self
        switch self {
        case .decimal(let value):
            let difference = Double(steps) * rule.step
            let next = value + difference
            guard next.isFinite else {
                return self
            }
            candidate = .decimal(next)
        case .integer(let value):
            let (next, overflow) = value.addingReportingOverflow(Int64(steps))
            candidate = .integer(overflow ? steps > 0 ? .max : .min : next)
        case .unsigned(let value):
            let magnitude = UInt64(steps.magnitude)
            let (next, overflow) = steps > 0 ? value.addingReportingOverflow(magnitude) : value.subtractingReportingOverflow(magnitude)
            candidate = .unsigned(overflow ? steps > 0 ? .max : .min : next)
        }
        return candidate.clamped(to: rule)
    }

    func clamped(to rule: EditorNumericField.Rule) -> Self {
        if let minimum = rule.minimum, approximate < minimum {
            return bound(minimum) ?? self
        }
        if let maximum = rule.maximum, approximate > maximum {
            return bound(maximum) ?? self
        }
        return self
    }

    private func bound(_ value: Double) -> Self? {
        switch self {
        case .decimal: .decimal(value)
        case .integer: Int64(exactly: value).map(Self.integer)
        case .unsigned: UInt64(exactly: value).map(Self.unsigned)
        }
    }
}
