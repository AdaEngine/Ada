#if canImport(Network) || os(Windows) || ADA_MIRROR
@_spi(AdaEngine) import AdaEngine
import AdaPlayerConnect

struct MirrorConnectionView: View {
    @Environment(\.theme) private var theme
    let controller: AdaPlayerController

    private var scale: Double { controller.textScale }
    private var colors: EditorThemeColors { theme.editorColors }
    private var host: PlayerHost { controller.host }
    private var failed: Bool { controller.startupFailed || controller.offline || host.phase == .failed }

    var body: some View {
        GeometryReader { area in
            ScrollView(.vertical, showsIndicators: false) {
                VStack(spacing: 20) {
                    header
                    Spacer(minLength: 8)
                    content
                    Spacer(minLength: 8)
                    actions
                }
                .padding(.horizontal, 22)
                .padding(.bottom, 24)
                .frame(maxWidth: 480, minHeight: area.size.height)
                .frame(maxWidth: .infinity)
            }
        }
        .multilineTextAlignment(.center)
        .foregroundColor(colors.text)
        .background(colors.background.ignoresSafeArea())
    }

    private var header: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                symbol("\u{E1B1}", size: 29, color: colors.controlInfo).frame(width: 34)
                Text("Ada Mirror").font(AdaEditorTitleFont.font(size: 25))
                    .fixedSize(horizontal: true, vertical: false)
                Spacer()
                if controller.deviceName.count <= 12 {
                    Text(controller.deviceName).font(mono(13)).lineLimit(1)
                }
            }
            .frame(minHeight: controller.deviceName.count > 12 ? 54 : 76)
            if controller.deviceName.count > 12 {
                Text(controller.deviceName).font(mono(13))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.bottom, 12)
            }
            colors.border.frame(height: 1)
        }
    }

    @ViewBuilder private var content: some View {
        if failed {
            message(
                icon: "\u{E002}", color: colors.controlWarning,
                title: controller.offline ? L10n.text("No network connection") : L10n.text("Could not start Ada Mirror."),
                detail: L10n.text("Check Wi-Fi on both devices, then try again.")
            )
        } else if host.phase == .ready, let port = host.port {
            pairing(port: port)
        } else if host.phase == .connected {
            message(
                icon: "\u{E86C}", color: colors.controlPositive,
                title: L10n.text("Connected to Ada Studio"),
                detail: L10n.text("Press Run on your computer. The game will open here.")
            )
        } else if host.phase == .deploymentFailed {
            message(
                icon: "\u{E002}", color: colors.controlWarning,
                title: L10n.text("Could not start the game."),
                detail: L10n.text("Check Output in Ada Studio, then press Run again.")
            )
        } else {
            Text(L10n.tr(host.status)).font(.system(size: 20 * scale, weight: .semibold))
        }
    }

    private func pairing(port: UInt16) -> some View {
        VStack(spacing: 18) {
            HStack(spacing: 10) {
                symbol("\u{E30A}", size: 62, color: colors.controlInfo)
                ForEach(1..<4) { index in
                    RoundedRectangleShape(cornerRadius: 3)
                        .fill(colors.controlInfo.opacity(Float(index) / 3))
                        .frame(width: 6, height: 6)
                }
                symbol("\u{E324}", size: 52, color: colors.controlInfo)
            }
            .padding(.bottom, 10)
            Text(L10n.text("Pairing code")).font(.system(size: 23 * scale, weight: .semibold))
            Text(L10n.text("In Ada Studio, choose Ada Mirror and press Run."))
                .font(.system(size: 16 * scale))
            VStack(spacing: 5) {
                Text(L10n.text("Enter this code on your computer")).font(.system(size: 14 * scale))
                Text("\(host.code.prefix(3)) \(host.code.suffix(3))")
                    .font(mono(min(54, 50 * scale)))
                    .foregroundColor(colors.controlInfo)
                    .accessibilityIdentifier("AdaPlayer.PairingCode")
            }
            .padding(.vertical, 18)
            .frame(maxWidth: .infinity)
            .background(RoundedRectangleShape(cornerRadius: 16).fill(colors.surface))
            .overlay {
                RoundedRectangleShape(cornerRadius: 16).stroke(colors.border, lineWidth: 1)
            }
            HStack(spacing: 7) {
                symbol("\u{E894}", size: 18, color: colors.controlInfo)
                Text(controller.address.map { "\($0):\(port)" } ?? L10n.text("Port \(port)"))
                    .font(mono(min(17, 14 * scale)))
                    .accessibilityIdentifier("AdaPlayer.ListeningAddress")
            }
        }
    }

    private func message(icon: String, color: Color, title: String, detail: String) -> some View {
        VStack(spacing: 14) {
            symbol(icon, size: 54, color: color)
                .frame(width: 94, height: 94)
                .background(RoundedRectangleShape(cornerRadius: 47).fill(color.opacity(0.12)))
                .padding(.bottom, 16)
            Text(title).font(.system(size: 23 * scale, weight: .semibold))
            Text(detail).font(.system(size: 16 * scale))
        }
    }

    @ViewBuilder private var actions: some View {
        if failed {
            action(L10n.text("Try again"), symbol: "\u{E5D5}", tint: colors.controlInfo, perform: controller.restart)
                .accessibilityIdentifier("AdaMirror.Retry")
        } else if host.isPaired {
            action(L10n.text("Disconnect"), symbol: "\u{E5CD}", tint: colors.controlDestructive, perform: host.disconnect)
                .accessibilityIdentifier("AdaPlayer.Disconnect")
        } else if host.phase == .ready {
            VStack(spacing: 16) {
                Text(L10n.text("Connect both devices to the same Wi-Fi network.")).font(.system(size: 14 * scale))
                action(L10n.text("Refresh code"), symbol: "\u{E5D5}", tint: colors.text, perform: host.disconnect)
                    .accessibilityIdentifier("AdaMirror.Refresh")
            }
        }
    }

    private func action(_ title: String, symbol glyph: String, tint: Color, perform: @escaping @MainActor () -> Void) -> some View {
        Button(action: perform) {
            HStack(spacing: 10) {
                symbol(glyph, size: 21, color: tint)
                Text(title).font(.system(size: 16 * scale, weight: .semibold)).foregroundColor(tint)
            }
            .frame(maxWidth: .infinity, minHeight: 52)
        }
        .buttonStyle(MirrorButtonStyle())
    }

    private func symbol(_ glyph: String, size: Double, color: Color) -> some View {
        Text(glyph).font(AdaEditorMaterialSymbolFont.font(size: size)).foregroundColor(color)
    }

    private func mono(_ size: Double) -> Font {
        #if os(iOS) || os(Android)
        MobileEditorFont.font(size: size)
        #else
        AdaEditorCodeFont.font(size: size)
        #endif
    }
}

struct MirrorButtonStyle: ButtonStyle {
    @Environment(\.theme) private var theme

    func makeBody(configuration: Configuration) -> some View {
        let colors = theme.editorColors
        let highlighted = configuration.isHighlighted || configuration.state.contains(.focused)
        return configuration.label
            .foregroundColor(colors.text)
            .background(CapsuleShape().fill(configuration.isPressed ? colors.blue : colors.surface))
            .overlay {
                CapsuleShape().stroke(highlighted ? colors.controlInfo : colors.border, lineWidth: 1)
                    .allowsHitTesting(false)
            }
    }
}
#endif
