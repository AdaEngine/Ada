#if os(macOS) || os(Windows) || os(Linux)
import AdaEngine
import Foundation

@MainActor
enum EditorCLIInstallationPresentation {
    private static var isInstalling = false
    private static let guide = "https://docs.adaengine.org/adaengine/studiocli/#Install-a-Studio-release"

    static func install(openGuideIfMissing: Bool = false) {
        guard !isInstalling else {
            return
        }
        isInstalling = true
        Task {
            await installCommand(openGuideIfMissing: openGuideIfMissing)
            isInstalling = false
            await EditorCLISetup.shared.refresh()
        }
    }

    private static func installCommand(openGuideIfMissing: Bool) async {
        do {
            let directory = try await installForCurrentUser()
            present(
                title: L10n.text("Command Installed"),
                message: L10n.text("The adastudio command is installed in \(directory.path). Restart your terminal, then run adastudio . in your project folder."),
                importance: .success,
                inStudio: openGuideIfMissing
            )
        } catch {
            let message: String
            if let installationError = error as? EditorCLIInstallation.InstallationError {
                switch installationError {
                case .launcherUnavailable:
                    if openGuideIfMissing {
                        openInstallationGuide()
                        return
                    }
                    message = L10n.text("The command-line launcher is missing. Install the complete standalone version of Ada Studio first.")
                case let .existingCommand(path):
                    message = L10n.text("A different command already exists at \(path). Move or rename it, then try again.")
                case let .damagedProfile(path):
                    message = L10n.text("The Ada Studio PATH entry in \(path) is incomplete. Remove that entry, then try again.")
                case let .registry(code):
                    message = L10n.text("Could not update your PATH (Windows error \(code)).")
                }
            } else {
                message = L10n.text("Could not install the adastudio command: \(error.localizedDescription)")
            }
            present(title: L10n.text("Command Installation Failed"), message: message, importance: .error, inStudio: openGuideIfMissing)
        }
    }

    @concurrent
    nonisolated private static func installForCurrentUser() async throws -> URL {
        try EditorCLIInstallation.install()
    }

    private static func openInstallationGuide() {
        #if os(Linux)
        Task {
            let result = await EditorProcessRunner().run(.init(
                executablePath: "/usr/bin/xdg-open",
                arguments: [guide],
                workingDirectory: FileManager.default.homeDirectoryForCurrentUser,
                captureLimit: 4096
            ))
            if !result.succeeded { presentGuideFailure() }
        }
        #else
        if let url = URL(string: guide), Application.shared?.openURL(url) == true {
            return
        }
        presentGuideFailure()
        #endif
    }

    private static func presentGuideFailure() {
        present(
            title: L10n.text("Command Installation Failed"),
            message: L10n.text("Could not open the installation guide. Visit \(guide)"),
            importance: .error,
            inStudio: true
        )
    }

    private static func present(title: String, message: String, importance: EditorNotificationImportance, inStudio: Bool) {
        if inStudio {
            EditorNotificationCenter.shared.post(.init(
                source: .studio,
                importance: importance,
                title: title,
                detail: message,
                actions: importance == .error ? EditorCLISetup.recoveryActions : [],
                requestsSystemDelivery: false
            ))
        } else {
            show(title: title, message: message)
        }
    }

    private static func show(title: String, message: String) {
        #if os(Linux)
        Task {
            _ = await EditorProcessRunner().run(EditorProcessCommand(
                executablePath: "/usr/bin/zenity",
                arguments: ["--info", "--title", title, "--text", message, "--no-markup"],
                workingDirectory: FileManager.default.homeDirectoryForCurrentUser
            ))
        }
        #else
        Application.shared.showAlert(Alert(title: title, message: message, buttons: [.button(L10n.text("Done"))]))
        #endif
    }
}
#endif
