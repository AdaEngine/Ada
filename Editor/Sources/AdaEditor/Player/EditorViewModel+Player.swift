@_spi(AdaEngine) import AdaEngine
import Foundation

extension EditorViewModel {
    var isAdaPlayerActive: Bool {
        #if canImport(Network) || os(Windows)
        playerSession.isRunning || playerSession.isBusy
        #else
        false
        #endif
    }

    var isAdaPlayerBusy: Bool {
        #if canImport(Network) || os(Windows)
        playerSession.isBusy
        #else
        false
        #endif
    }

    func stopAdaPlayer() {
        #if canImport(Network) || os(Windows)
        playerSession.stop()
        #endif
    }

    func disconnectAdaPlayer() {
        #if canImport(Network) || os(Windows)
        playerSession.disconnect()
        #endif
    }

    func runOnAdaPlayer() {
        #if canImport(Network) || os(Windows)
        guard let projectURL else {
            return
        }
        playerSession.onOutput = { [weak self] message in self?.appendOutput("[Ada Mirror] \(message)") }
        playerSession.onState = { [weak self] running in
            guard let self else {
                return
            }
            self.workspaceStatus = running ? .running("Ada Mirror") : .ready
            self.footer.setWorkspaceFooterTitle(self.workspaceStatus.title)
        }
        if playerSession.connected {
            playerSession.deploy(projectURL)
            return
        }
        do {
            let manager = try requireWindowManager()
            playerPairingWindow?.close()
            let window = manager.spawnWindow(
                configuration: .init(
                    title: L10n.text("Connect Ada Mirror"),
                    frame: Rect(x: 0, y: 0, width: 520, height: 560),
                    minimumSize: Size(width: 360, height: 400),
                    mode: .windowed,
                    showsImmediately: false,
                    makeKey: true,
                    isResizable: true,
                    scenePresentation: .new
                )
            ) {
                EditorPlayerPairingView(session: self.playerSession, project: projectURL)
            }
            playerSession.onConnected = { [weak self] in
                self?.playerPairingWindow?.close()
                self?.playerPairingWindow = nil
            }
            window.onDidDisappear = { [weak self] in
                guard let self else {
                    return
                }
                if !self.playerSession.connected {
                    self.playerSession.disconnect()
                }
                self.playerPairingWindow = nil
            }
            playerPairingWindow = window
            window.showWindow(makeFocused: true)
        } catch { appendOutput("Ada Mirror: \(error.localizedDescription)") }
        #else
        appendOutput(L10n.text("Ada Mirror pairing is unavailable here. Use embedded Play."))
        #endif
    }
}
