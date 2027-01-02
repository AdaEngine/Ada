import AdaRender
import AdaUI
import Foundation

struct MobileEditorProjectPreviewImage: View {
    let directory: URL?
    let height: Float
    @State private var image: Image?

    var body: some View {
        Group {
            if let image {
                image
                    .resizable()
                    .scaledToFill()
                    .frame(height: height)
                    .frame(maxWidth: .infinity)
                    .mask(RoundedRectangleShape(cornerRadius: 18))
            } else {
                MobileEditorProjectPlaceholderImage(height: height)
            }
        }
        .onAppear { reload() }
        .onChange(of: directory) { _, _ in reload() }
    }

    private func reload() {
        image = directory.flatMap { EditorProjectPreviewStore(projectURL: $0).load() }
    }
}
