#if os(Linux)
    import Math
    import X11

    @MainActor
    final class LinuxRelativePointer {
        private let display: LinuxDisplay
        private let opcode: Int32?
        private var entry: (root: X11.Window, x: Int32, y: Int32)?
        private var axesByDevice: [Int32: (x: Int32, y: Int32)] = [:]

        init(display: LinuxDisplay) {
            self.display = display
            var opcode: Int32 = 0
            var event: Int32 = 0
            var error: Int32 = 0
            var major: Int32 = 2
            var minor: Int32 = 1
            if unsafe XQueryExtension(display.pointer, "XInputExtension", &opcode, &event, &error) != 0,
               unsafe XIQueryVersion(display.pointer, &major, &minor) == Success,
               major > 2 || (major == 2 && minor >= 1) {
                self.opcode = opcode
            } else {
                self.opcode = nil
            }
        }

        func begin(in window: X11.Window, cursor: X11.Cursor) -> Bool {
            guard opcode != nil else {
                return false
            }
            var root: X11.Window = 0
            var child: X11.Window = 0
            var x: Int32 = 0
            var y: Int32 = 0
            var windowX: Int32 = 0
            var windowY: Int32 = 0
            var state: UInt32 = 0
            guard unsafe XQueryPointer(display.pointer, window, &root, &child, &x, &y, &windowX, &windowY, &state) != 0,
                  unsafe ada_x11_select_raw_motion(display.pointer, root, 1) == Success else {
                return false
            }
            // A hidden, confined grab requests relative pointer input under XWayland as well as Xorg.
            guard unsafe XGrabPointer(
                display.pointer,
                window,
                0,
                UInt32(ButtonPressMask | ButtonReleaseMask),
                GrabModeAsync,
                GrabModeAsync,
                window,
                cursor,
                UInt(CurrentTime)
            ) == GrabSuccess else {
                unsafe ada_x11_select_raw_motion(display.pointer, root, 0)
                unsafe XFlush(display.pointer)
                return false
            }
            entry = (root, x, y)
            return true
        }

        func end() {
            guard let entry else {
                return
            }
            self.entry = nil
            axesByDevice.removeAll(keepingCapacity: true)
            unsafe ada_x11_select_raw_motion(display.pointer, entry.root, 0)
            unsafe XUngrabPointer(display.pointer, UInt(CurrentTime))
            unsafe XWarpPointer(display.pointer, 0, entry.root, 0, 0, 0, 0, entry.x, entry.y)
            unsafe XFlush(display.pointer)
        }

        func motion(from cookie: inout XGenericEventCookie) -> Vector2? {
            guard entry != nil, let opcode, unsafe cookie.extension == opcode, unsafe cookie.evtype == XI_RawMotion,
                  unsafe XGetEventData(display.pointer, &cookie) != 0 else {
                return nil
            }
            defer { unsafe XFreeEventData(display.pointer, &cookie) }
            guard let data = unsafe cookie.data else {
                return nil
            }
            let raw = unsafe data.assumingMemoryBound(to: XIRawEvent.self)
            let source = unsafe raw.pointee.sourceid
            var axes = axesByDevice[source] ?? (-1, -1)
            if axesByDevice[source] == nil {
                unsafe ada_x11_relative_axes(display.pointer, source, &axes.x, &axes.y)
                axesByDevice[source] = axes
            }
            var x: Double = 0
            var y: Double = 0
            unsafe ada_x11_read_motion(raw, axes.x, axes.y, &x, &y)
            guard x != 0 || y != 0 else {
                return nil
            }
            return Vector2(x: Float(x), y: Float(y))
        }
    }
#endif
