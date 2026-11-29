import AppKit

/// Watches drag and drop (files, clips, text) between apps: when the dragged item leaves
/// the source app's windows, the effect is removed from the display under it so you can see where to drop it.
/// The other displays keep it; moving the item to another display moves the gap there.
///
/// No timers: global mouse monitors. A real drag and drop differs from moving a window or
/// selecting because the source writes to the system drag pasteboard, which bumps its changeCount.
final class DragWatcher {
    /// The display (its frame) under the dragged item while it's outside the source windows: the effect goes
    /// from there. nil: no such drag.
    var onScreenChanged: ((CGRect?) -> Void)?

    private var monitors: [Any] = []
    private let dragPasteboard = NSPasteboard(name: .drag)
    private var countAtMouseDown = 0
    private var downPoint: NSPoint = .zero
    private var lastCheck: TimeInterval = 0
    /// Once the drag has started: the app it started from and the windows on screen, front to back (Cocoa
    /// coordinates). The item is inside the source when the top window under it is one of that app's: a window of
    /// another app lying over a source window counts as outside. The source is nil for a drag from the desktop (no
    /// window under the press): everywhere is outside then.
    private var layout: (source: pid_t?, windows: [(pid: pid_t, rect: CGRect)])?
    private var screen: CGRect?
    private let ownPID = ProcessInfo.processInfo.processIdentifier
    private var spaceToken: NSObjectProtocol?

    var isRunning: Bool { !monitors.isEmpty }

    func start() {
        guard monitors.isEmpty else { return }
        let add: (NSEvent.EventTypeMask, @escaping (NSEvent) -> Void) -> Void = { mask, handler in
            if let m = NSEvent.addGlobalMonitorForEvents(matching: mask, handler: handler) { self.monitors.append(m) }
        }
        add(.leftMouseDown) { [weak self] e in self?.mouseDown(e) }
        add(.leftMouseDragged) { [weak self] e in self?.mouseDragged(e) }
        add(.leftMouseUp) { [weak self] _ in self?.mouseUp() }
        // A Space change during a drag (a swipe, or holding the item at the screen edge) brings other windows:
        // read them again, keeping the app the drag started from.
        spaceToken = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            guard let self, let layout = self.layout else { return }
            self.layout = (layout.source, Self.windows(excluding: self.ownPID))
        }
    }

    func stop() {
        monitors.forEach(NSEvent.removeMonitor)
        if let spaceToken { NSWorkspace.shared.notificationCenter.removeObserver(spaceToken) }
        spaceToken = nil
        monitors = []
        mouseUp()
    }

    private func mouseDown(_ e: NSEvent) {
        countAtMouseDown = dragPasteboard.changeCount
        downPoint = NSEvent.mouseLocation
        lastCheck = 0
        layout = nil
        setScreen(nil)
    }

    private func mouseDragged(_ e: NSEvent) {
        let p = NSEvent.mouseLocation
        if layout == nil {
            // Not yet known whether this is a drag: check the pasteboard at most every 50 ms and only after
            // a noticeable move, so window moves and selections don't cost extra calls.
            guard hypot(p.x - downPoint.x, p.y - downPoint.y) > 4, e.timestamp - lastCheck > 0.05 else { return }
            lastCheck = e.timestamp
            guard dragPasteboard.changeCount != countAtMouseDown else { return }
            let windows = Self.windows(excluding: ownPID)
            // The list goes front to back: the first window under the point is the drag source.
            layout = (windows.first(where: { $0.rect.contains(downPoint) })?.pid, windows)
        }
        guard let layout else { return }
        let top = layout.windows.first { $0.rect.contains(p) }
        let inside = layout.source != nil && top?.pid == layout.source
        guard !inside else { setScreen(nil); return }
        // Off every display for a moment (a corner between displays): keep the one it was on.
        setScreen(NSScreen.screens.first { NSMouseInRect(p, $0.frame, false) }?.frame ?? screen)
    }

    private func mouseUp() {
        layout = nil
        setScreen(nil)
    }

    private func setScreen(_ value: CGRect?) {
        guard value != screen else { return }
        screen = value
        onScreenChanged?(value)
    }

    /// The visible normal windows on screen, front to back.
    private static func windows(excluding ownPID: pid_t) -> [(pid: pid_t, rect: CGRect)] {
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
                as? [[String: Any]] else { return [] }
        let primaryHeight = NSScreen.screens.first?.frame.height ?? 0
        var windows: [(pid: pid_t, rect: CGRect)] = []
        for w in list {
            guard (w[kCGWindowLayer as String] as? Int) == 0,
                  let pid = w[kCGWindowOwnerPID as String] as? pid_t, pid != ownPID,
                  (w[kCGWindowAlpha as String] as? Double ?? 1) > 0.01,
                  let bd = w[kCGWindowBounds as String] as? NSDictionary,
                  let r = CGRect(dictionaryRepresentation: bd as CFDictionary),
                  r.width > 8, r.height > 8   // invisible helper windows (Electron, Zoom…) don't count
            else { continue }
            windows.append((pid, CGRect(x: r.minX, y: primaryHeight - r.maxY, width: r.width, height: r.height)))
        }
        return windows
    }
}
