import AppKit

/// Small panel that records a new keyboard shortcut. Esc cancels, Delete removes the shortcut.
/// It's a non-activating panel (like Spotlight): it takes keyboard input without activating the app,
/// which macOS may refuse for a menu bar app.
final class ShortcutRecorder: NSObject, NSWindowDelegate {
    /// Called with the new shortcut, or nil when it was removed. Not called on cancel. Returns why the shortcut can't
    /// be used (the panel shows it and waits for another one), or nil when it was taken.
    var onRecord: ((Shortcut?) -> String?)?
    /// The panel opened / closed (saved, cancelled or removed). The current shortcut is unregistered meanwhile:
    /// a registered hotkey never reaches the panel, so pressing it again would toggle the effect instead.
    var onOpen: (() -> Void)?
    var onClose: (() -> Void)?

    /// The panel is on screen: the current shortcut stays unregistered until it closes.
    var isOpen: Bool { panel != nil }

    private var panel: NSPanel?
    private var monitor: Any?
    private var hint: NSTextField!

    func show() {
        if let panel { panel.makeKeyAndOrderFront(nil); return }
        let p = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 400, height: 130),
                        styleMask: [.titled, .closable, .fullSizeContentView, .nonactivatingPanel],
                        backing: .buffered, defer: false)
        p.becomesKeyOnlyIfNeeded = false
        p.title = L("Keyboard Shortcut")
        p.isReleasedWhenClosed = false
        p.level = .floating
        p.delegate = self

        let title = NSTextField(labelWithString: L("Press the new shortcut"))
        title.font = .systemFont(ofSize: NSFont.systemFontSize + 2, weight: .semibold)
        title.alignment = .center
        hint = NSTextField(labelWithString: L("Esc to cancel, Delete to remove"))
        hint.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        hint.textColor = .secondaryLabelColor
        hint.alignment = .center
        // Another app's hotkey catches the keys before this panel sees them: nothing happens then.
        let taken = NSTextField(labelWithString: L("Nothing happens? Another app uses those keys."))
        taken.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        taken.textColor = .tertiaryLabelColor
        taken.alignment = .center
        let stack = NSStackView(views: [title, hint, taken])
        stack.orientation = .vertical
        stack.spacing = 6
        stack.translatesAutoresizingMaskIntoConstraints = false
        p.contentView!.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.centerXAnchor.constraint(equalTo: p.contentView!.centerXAnchor),
            stack.centerYAnchor.constraint(equalTo: p.contentView!.centerYAnchor, constant: -4),
        ])

        // Only keys typed into the panel: another window of the app (an alert) keeps its own.
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] e in
            guard let self, let panel = self.panel, panel.isKeyWindow else { return e }
            self.handle(e)
            return nil
        }
        panel = p
        onOpen?()
        p.center()
        p.makeKeyAndOrderFront(nil)
    }

    private func handle(_ event: NSEvent) {
        // Delete removes the shortcut only on its own: with ⌘, ⌥ or ⌃ it's a shortcut to record (⌃⌥⌫).
        let plain = event.modifierFlags.intersection([.command, .option, .control]).isEmpty
        switch Int(event.keyCode) {
        case 53:                                    // Esc
            close()
        case 51 where plain, 117 where plain:       // Delete, Forward Delete
            _ = onRecord?(nil)
            close()
        default:
            if let shortcut = Shortcut(event: event) {
                if let problem = onRecord?(shortcut) {
                    hint.stringValue = "\(shortcut.display): \(problem)"
                    NSSound.beep()
                } else {
                    close()
                }
            } else {
                hint.stringValue = L("Use two of ⌘, ⌥ and ⌃ (one with F1–F12)")
                NSSound.beep()
            }
        }
    }

    private func close() { panel?.close() }

    func windowWillClose(_ notification: Notification) {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        panel = nil
        onClose?()
    }
}
