import Foundation

#if os(macOS)
    import AppKit
    import ImageIO
#endif

@MainActor
enum EditorAgentClipboardAttachment {
    static func paste(into model: EditorAgentViewModel) -> Bool {
        #if os(macOS)
            let pasteboard = NSPasteboard.general
            guard let root = model.projectURL,
                  let data = pasteboard.data(forType: .png) ?? pasteboard.data(forType: .tiff)
            else { return false }
            do {
                let url = try storeImage(data, at: root)
                var file = EditorAgentAttachmentContext.attachment(forFileAt: url, projectURL: root)
                file.name = L10n.text("Pasted image.png")
                model.insertInline(.attachment(file))
            } catch {
                model.statusMessage = error.localizedDescription
            }
            return true
        #else
            return false
        #endif
    }

    #if os(macOS)
        private static func storeImage(_ data: Data, at root: URL) throws -> URL {
            let maximumBytes = 16 * 1024 * 1024
            guard data.count <= maximumBytes else { throw CocoaError(.fileReadTooLarge) }
            guard let source = CGImageSourceCreateWithData(data as CFData, nil),
                  let image = CGImageSourceCreateThumbnailAtIndex(
                      source,
                      0,
                      [
                          kCGImageSourceCreateThumbnailFromImageAlways: true,
                          kCGImageSourceThumbnailMaxPixelSize: 2048,
                          kCGImageSourceCreateThumbnailWithTransform: true
                      ] as CFDictionary
                  ),
                  let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])
            else { throw CocoaError(.fileReadCorruptFile) }
            guard png.count <= maximumBytes else { throw CocoaError(.fileReadTooLarge) }
            let directory = root
                .appendingPathComponent(ProjectSystem.metadataDirectoryName, isDirectory: true)
                .appendingPathComponent("workspace/agent/attachments", isDirectory: true)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let destination = directory.appendingPathComponent("\(UUID()).png")
            try png.write(to: destination, options: .atomic)
            return destination
        }
    #endif
}
