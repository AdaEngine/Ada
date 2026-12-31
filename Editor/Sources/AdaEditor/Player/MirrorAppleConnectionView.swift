#if os(tvOS) || os(visionOS)
import CoreText
import Foundation
import SwiftUI

@MainActor
struct MirrorAppleConnectionView: View {
    let controller: AdaPlayerController
    static let titleFont: Font = {
        guard let url = Bundle.editor.url(forResource: "CalSans-Regular", withExtension: "ttf", subdirectory: "Assets/Fonts") else {
            return .title2.bold()
        }
        CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
        return .custom("CalSans-Regular", size: 28, relativeTo: .title2)
    }()

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                HStack {
                    Text("Ada Mirror").font(Self.titleFont)
                    Spacer()
                    Text(controller.deviceName).foregroundStyle(.secondary)
                }
                VStack(spacing: 16) {
                    if failed {
                        Text(L10n.tr(controller.offline ? "No local network connection" : "Could not start Ada Mirror."))
                            .font(.title3.bold())
                        Text(L10n.tr(recoveryMessage)).foregroundStyle(.secondary)
                    } else if controller.host.phase == .ready, let port = controller.host.port {
                        Text(L10n.text("Pairing code")).font(.title3.bold())
                        Text(L10n.text("In Ada Studio, choose Ada Mirror and press Run."))
                        Text("\(controller.host.code.prefix(3)) \(controller.host.code.suffix(3))")
                            .font(.system(size: 60, weight: .semibold, design: .monospaced))
                            .foregroundStyle(Color(red: 141 / 255, green: 180 / 255, blue: 1))
                            .padding(.horizontal, 38).padding(.vertical, 12)
                            .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 16))
                            .accessibilityLabel(Text(controller.host.code.map(String.init).joined(separator: " ")))
                            .accessibilityIdentifier("AdaPlayer.PairingCode")
                        if let address = controller.address {
                            Text(verbatim: "\(address):\(port)").monospaced().foregroundStyle(.secondary)
                                .accessibilityIdentifier("AdaPlayer.ListeningAddress")
                        } else {
                            Text(L10n.text("Port \(port)")).monospaced().foregroundStyle(.secondary)
                        }
                    } else {
                        if [.starting, .pairing, .loading].contains(controller.host.phase) { ProgressView() }
                        Text(L10n.tr(controller.host.status)).font(.title3.bold())
                    }
                    actions
                }
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
            }
            .padding(32)
            .frame(maxWidth: 1050)
            .frame(maxWidth: .infinity)
        }
        .defaultScrollAnchor(.center)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var failed: Bool {
        controller.startupFailed || controller.offline || controller.host.phase == .failed
    }

    private var recoveryMessage: String {
        #if os(visionOS)
        "Check your connection and allow local network access in Settings."
        #else
        "Check that this device and your computer are on the same local network."
        #endif
    }

    @ViewBuilder private var actions: some View {
        if failed {
            Button(L10n.text("Try again"), action: controller.restart)
                .accessibilityIdentifier("AdaMirror.Retry")
        } else if controller.host.phase == .ready {
            Button(L10n.text("Refresh code"), action: controller.host.disconnect)
                .accessibilityIdentifier("AdaMirror.RefreshCode")
        } else if controller.host.isPaired {
            Button(L10n.text("Disconnect"), action: controller.host.disconnect)
                .accessibilityIdentifier("AdaPlayer.Disconnect")
        }
    }
}
#endif
