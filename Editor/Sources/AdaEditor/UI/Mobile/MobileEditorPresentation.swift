#if os(iOS)
    @_spi(AdaEngine) import AdaEngine
    import Foundation
    import Observation

    @Observable
    @MainActor
    final class MobileEditorPresentation {
        static let shared = MobileEditorPresentation()

        var isPresented = false
        private(set) var pendingProject: MobileEditorProject?

        static func open() {
            shared.isPresented = true
        }

        func openProject(for action: EditorNotificationAction) -> Bool {
            guard let id = action.projectID.flatMap(UUID.init(uuidString:)),
                let project = MobileAdaScriptProjectService.loadProjects().first(where: { $0.id == id })
            else {
                return false
            }
            pendingProject = project
            isPresented = true
            return true
        }

        func takeProject(id: UUID) -> MobileEditorProject? {
            guard let project = pendingProject, project.id == id else {
                return nil
            }
            pendingProject = nil
            return project
        }
    }

    struct MobileEditorPadShell: View {
        private let presentation = MobileEditorPresentation.shared
        @State private var communityGame: EditorCommunityGame?

        var body: some View {
            let isPresented = presentation.isPresented
            ZStack {
                MobileEditorHomeTabs(studio: ProjectOpeningView(), playingGame: $communityGame)
                    .modifier(MobileEditorChatTextScalingModifier())
                    .opacity(isPresented ? 0 : 1)
                    .allowsHitTesting(!isPresented)
                    .disabled(isPresented)

                if isPresented {
                    MobileEditorRootView(notificationProjectID: presentation.pendingProject?.id) {
                        presentation.isPresented = false
                    }
                    .theme(.adaEditor)
                }
            }
        }
    }
#endif
