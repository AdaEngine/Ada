#if canImport(AppKit) && os(macOS)
    @_spi(AdaEngine) import AdaEngine
    import AppKit
    import Math

    struct EditorNativeFileDropTarget: AppKitViewRepresentable {
        let isEnabled: Bool
        let onDrop: (Int, [URL]) -> Bool
        var onHover: ((Int, [URL], Bool) -> Bool)?
        var onExit: (() -> Void)?

        func makeNSView(context _: Context) -> FileDropView {
            let view = FileDropView(isEnabled: isEnabled, onDrop: onDrop)
            view.onHover = onHover
            view.onExit = onExit
            return view
        }

        func updateNSView(_ view: FileDropView, context _: Context) {
            view.isEnabled = isEnabled
            view.onDrop = onDrop
            view.onHover = onHover
            view.onExit = onExit
        }

        func sizeThatFits(_ proposal: ProposedViewSize, nsView _: FileDropView, context _: Context) -> Size {
            proposal.replacingUnspecifiedDimensions()
        }

        final class FileDropView: NSView {
            var isEnabled: Bool
            var onDrop: (Int, [URL]) -> Bool
            var onHover: ((Int, [URL], Bool) -> Bool)?
            var onExit: (() -> Void)?
            private var preview: (sequence: Int, files: [URL])?
            private var isForwardingEvent = false

            init(isEnabled: Bool, onDrop: @escaping (Int, [URL]) -> Bool) {
                self.isEnabled = isEnabled
                self.onDrop = onDrop
                super.init(frame: .zero)
                registerForDraggedTypes([.fileURL])
                wantsLayer = true
                layer?.cornerRadius = 8
            }

            @available(*, unavailable)
            required init?(coder _: NSCoder) { nil }

            override func draggingEntered(_ sender: any NSDraggingInfo) -> NSDragOperation {
                draggingUpdated(sender)
            }

            override func draggingUpdated(_ sender: any NSDraggingInfo) -> NSDragOperation {
                guard isEnabled else {
                    clearFeedback()
                    return []
                }
                let sequence = sender.draggingSequenceNumber
                if preview?.sequence != sequence {
                    preview = (sequence, Self.fileURLs(from: sender.draggingPasteboard))
                }
                guard let files = preview?.files, !files.isEmpty else {
                    clearFeedback()
                    return []
                }
                // Capture the draft identity even when the modifier keys temporarily disallow copying.
                let canCopy = sender.draggingSourceOperationMask.contains(.copy)
                let accepts = onHover?(sequence, files, canCopy) ?? canCopy
                if !accepts {
                    clearFeedback()
                } else if onHover == nil {
                    layer?.borderColor = NSColor.controlAccentColor.cgColor
                    layer?.borderWidth = 2
                }
                return accepts ? .copy : []
            }

            override func draggingExited(_: (any NSDraggingInfo)?) {
                clearFeedback()
                preview = nil
            }

            override func draggingEnded(_: any NSDraggingInfo) {
                clearFeedback()
                preview = nil
            }

            override func prepareForDragOperation(_ sender: any NSDraggingInfo) -> Bool {
                draggingUpdated(sender) == .copy
            }

            override func performDragOperation(_ sender: any NSDraggingInfo) -> Bool {
                defer {
                    clearFeedback()
                    preview = nil
                }
                guard isEnabled, sender.draggingSourceOperationMask.contains(.copy) else {
                    return false
                }
                let urls = Self.fileURLs(from: sender.draggingPasteboard)
                return !urls.isEmpty && onDrop(sender.draggingSequenceNumber, urls)
            }

            private func clearFeedback() {
                layer?.borderWidth = 0
                onExit?()
            }

            static func fileURLs(from pasteboard: NSPasteboard) -> [URL] {
                let objects =
                    pasteboard.readObjects(
                        // AppKit's pasteboard API requires the Objective-C class.
                        // swiftlint:disable:next legacy_objc_type
                        forClasses: [NSURL.self],
                        options: [.urlReadingFileURLsOnly: true]
                    ) ?? []
                return objects.compactMap { ($0 as? URL).flatMap { $0.isFileURL ? $0 : nil } }
            }

            // Native overlays sit above the Metal view. Keep the drop surface native,
            // but route ordinary input to the original view beneath it.
            override func hitTest(_ point: NSPoint) -> NSView? {
                isForwardingEvent ? nil : super.hitTest(point)
            }

            private func forward(_ event: NSEvent, action: (NSView, NSEvent) -> Void) {
                guard let contentView = window?.contentView else {
                    return
                }
                isForwardingEvent = true
                defer { isForwardingEvent = false }
                let point = contentView.convert(event.locationInWindow, from: nil)
                if let target = contentView.hitTest(point), target !== self {
                    action(target, event)
                }
            }

            override func cursorUpdate(with event: NSEvent) { forward(event) { $0.cursorUpdate(with: $1) } }
            override func mouseMoved(with event: NSEvent) { forward(event) { $0.mouseMoved(with: $1) } }
            override func mouseDown(with event: NSEvent) { forward(event) { $0.mouseDown(with: $1) } }
            override func mouseUp(with event: NSEvent) { forward(event) { $0.mouseUp(with: $1) } }
            override func mouseDragged(with event: NSEvent) { forward(event) { $0.mouseDragged(with: $1) } }
            override func rightMouseDown(with event: NSEvent) { forward(event) { $0.rightMouseDown(with: $1) } }
            override func rightMouseUp(with event: NSEvent) { forward(event) { $0.rightMouseUp(with: $1) } }
            override func rightMouseDragged(with event: NSEvent) { forward(event) { $0.rightMouseDragged(with: $1) } }
            override func otherMouseDown(with event: NSEvent) { forward(event) { $0.otherMouseDown(with: $1) } }
            override func otherMouseUp(with event: NSEvent) { forward(event) { $0.otherMouseUp(with: $1) } }
            override func otherMouseDragged(with event: NSEvent) { forward(event) { $0.otherMouseDragged(with: $1) } }
            override func scrollWheel(with event: NSEvent) { forward(event) { $0.scrollWheel(with: $1) } }
        }
    }
#endif
