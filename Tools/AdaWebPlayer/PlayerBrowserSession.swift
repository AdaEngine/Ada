import AdaMultiplayer
import AdaScriptCompilerCore
import Foundation

#if os(WASI)
    import JavaScriptKit
#endif

/// Ephemeral relay credentials supplied by the browser lobby after create/join.
/// They are never included in the exported game files or URL.
struct PlayerBrowserSession: Decodable {
    #if os(WASI)
    static var isStudioPlay: Bool {
        JSObject.global["__adaStudioPreview"].boolean == true && !editMode
    }

    /// Tells the editor overlay which scene frame is on screen, so selection
    /// bounds and gizmos do not run ahead of the rendered camera.
    @MainActor
    static func prepareFramePresentation() -> @MainActor () -> Void {
        guard editMode, let prepared = JSObject.global["__adaStudioFramePrepared"].function else {
            return {}
        }
        let frame = prepared()
        return {
            if let presented = JSObject.global["__adaStudioFramePresented"].function {
                _ = presented(frame)
            }
        }
    }
    #endif

    static var editMode: Bool {
        #if os(WASI)
        JSObject.global["__adaStudioEditMode"].boolean == true
        #else
        false
        #endif
    }

    static var fixedTicks: Bool {
        #if os(WASI)
        JSObject.global["__adaStudioFixedTicks"].boolean == true
        #else
        false
        #endif
    }

    static var testSession: Bool {
        #if os(WASI)
        JSObject.global["__adaStudioTestSession"].boolean == true
        #else
        false
        #endif
    }
    let sessionID: UUID
    let peerID: UUID
    let role: NetworkRole
    let relayURL: URL
    let connectionTicket: String

    static var soloMode: Bool {
        #if os(WASI)
            JSObject.global["__adaSoloMode"].boolean == true
        #else
            true
        #endif
    }

    static func current() throws -> Self? {
        #if os(WASI)
            guard let json = JSObject.global["__adaMultiplayerSession"].string else {
                return nil
            }
            let value = try JSONDecoder().decode(Self.self, from: Data(json.utf8))
            guard ["wss", "ws"].contains(value.relayURL.scheme), !value.connectionTicket.isEmpty else {
                throw AdaWebPlayerProjectError.invalid("Invalid multiplayer relay session.")
            }
            return value
        #else
            return nil
        #endif
    }
}
