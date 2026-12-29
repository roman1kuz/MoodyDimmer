import AppKit

/// One overlay per screen and what it currently keeps bright.
private final class ScreenOverlay {
    let screenFrame: CGRect
    let window: OverlayWindow
    /// The window the overlay sits right below (nil while hidden).
    var topID: CGWindowID?
    /// What's bright now (top window + holes) and the holes alone, global Cocoa coordinates.
    var bright: CGPath?
    var holes: CGPath?
    /// The window highlighted under the pointer, if any.
    var peekID: CGWindowID?
    /// A focus change is animating; the final reorder and mask come when it ends.
    var transitioning = false
    /// A newer target for the same window that came in while the change was animating (a window of the app moved
    /// or resized meanwhile): applied when the animation ends instead of the one it started with.
    var latest: FocusTarget?

    /// A display a program streams to another device through screen capture (see Displays): its overlay is never
    /// left out of capture, or the device would show no effect.
    var streamed: Bool

    init(screen: NSScreen, coverMenuBar: Bool, hideInScreenshots: Bool, streamed: Bool) {
        screenFrame = screen.frame
        self.streamed = streamed
        window = OverlayWindow(screen: screen, coverMenuBar: coverMenuBar,
                               hiddenFromCapture: hideInScreenshots && !streamed)
    }
}

final class OverlayController {
    private let settings: Settings
    private var screens: [ScreenOverlay] = []
    private var target: FocusTarget?
    private var effects: EffectParams
    /// Why the effect is temporarily removed from every display. The target keeps updating meanwhile.
    enum SuspendReason { case systemMode, screenshot }
    private var suspendReasons: Set<SuspendReason> = []
    private var suspended: Bool { !suspendReasons.isEmpty }
    /// The display under a dragged item outside its source app (Hide While Dragging): no effect there meanwhile.
    private var dragScreen: CGRect?
    /// The target is out of date (its window is gone): ask the tracker for a fresh one.
    var onStale: (() -> Void)?
    private var staleRecheckPending = false

    init(settings: Settings) {
        self.settings = settings
        effects = EffectParams.from(settings)
        rebuildScreens()
    }

    // MARK: - Public

    func rebuildScreens() {
        // close(), not orderOut: otherwise old windows stay in NSApp.windows and are never released.
        screens.forEach { $0.window.close() }
        let cover = settings.dimMenuBar, hidden = settings.hideInScreenshots
        let all = NSScreen.screens
        let displays = Displays.Snapshot(screens: all)
        screens = all.map { screen in
            let streamed = displays.isStreamed(screen)
            if streamed { log.debug("\(screen.localizedName, privacy: .public) is streamed: its overlay stays capturable") }
            return ScreenOverlay(screen: screen, coverMenuBar: cover, hideInScreenshots: hidden, streamed: streamed)
        }
        for s in screens { s.window.effectView.apply(effects, duration: 0) }
        apply(duration: 0)
    }

    /// New target from the tracker.
    func update(target newTarget: FocusTarget?) {
        target = newTarget
        apply(duration: settings.animationDuration)
    }

    /// Shows the current target, or nothing while the effect is off or suspended. Everything that shows the
    /// overlays goes through here, so a rebuild (Dim Menu Bar, a display change) can't bring back an effect
    /// that's turned off. `replay`: the target was shown before and only the displays that get it changed (see show).
    private func apply(duration d: TimeInterval, replay: Bool = false) {
        guard settings.enabled, !suspended, let target else {
            hideAll(duration: d)  // off, suspended, no windows on screen, or the desktop is active
            return
        }
        show(target, duration: d, replay: replay)
    }

    /// Effect strength or kind changed.
    func applyEffects(animated: Bool) {
        let p = EffectParams.from(settings)
        effects = p
        let d = animated ? settings.animationDuration : 0
        for s in screens { s.window.effectView.apply(p, duration: d) }
    }

    func setSuspended(_ on: Bool, reason: SuspendReason) {
        let was = suspended
        if on { suspendReasons.insert(reason) } else { suspendReasons.remove(reason) }
        guard suspended != was else { return }
        update(target: target)
    }

    /// The display types again, a moment after a display change: a just-connected monitor's graphics output may be
    /// described only after the change is announced (IOKit's framebuffer attributes were seen to lag), which would
    /// have made it look streamed.
    func recheckStreamedDisplays() {
        let all = NSScreen.screens
        let displays = Displays.Snapshot(screens: all)
        for s in screens {
            guard let screen = all.first(where: { $0.frame == s.screenFrame }) else { continue }
            let streamed = displays.isStreamed(screen)
            guard streamed != s.streamed else { continue }
            log.debug("\(screen.localizedName, privacy: .public) is \(streamed ? "streamed" : "a hardware display", privacy: .public) after all")
            s.streamed = streamed
            s.window.setHiddenFromCapture(settings.hideInScreenshots && !streamed)
        }
    }

    /// Hide in Screenshots changed.
    func updateCaptureVisibility() {
        for s in screens { s.window.setHiddenFromCapture(settings.hideInScreenshots && !s.streamed) }
    }

    func setDragScreen(_ screen: CGRect?) {
        guard screen != dragScreen else { return }
        dragScreen = screen
        apply(duration: settings.animationDuration, replay: true)
    }

    func setEnabled(_ on: Bool) {
        apply(duration: settings.animationDuration)
    }

    // MARK: - Ordering

    /// Each display has its own target (its own top window), and its overlay sits right below that window.
    /// With `replay`, overlays that already show the target are left alone: what it says about the windows above
    /// them (dimming) was true when it was built, and acting on it again would replay the change to its
    /// top window, flashing the window that was active before.
    private func show(_ target: FocusTarget, duration d: TimeInterval, replay: Bool = false) {
        for s in screens {
            let w = s.window
            // No effect on this display: no window on it, Dim Active Display Only, or a drag over it.
            guard let t = target.target(on: s.screenFrame), s.screenFrame != dragScreen else {
                hide(s, duration: d)
                continue
            }
            // The top window covers the whole screen (full screen video or app): no effect needed.
            if t.fullscreenScreens.contains(s.screenFrame) {
                hide(s, duration: 0)
                continue
            }
            if replay, w.wantVisible, w.isVisible, s.topID == t.topID, s.peekID == t.peekID { continue }
            if !w.wantVisible || s.topID == nil {
                // Appearing: the whole overlay fades in.
                log.debug("overlay: appear below \(t.orderBelowID)")
                place(s, target: t)
                fade(w, to: 1, duration: d)
            } else if d > 0, s.topID != t.topID || hasOtherWindowsAbove(t) || s.peekID != t.peekID {
                // Another window, or the same one with other windows above the overlay that we didn't know were
                // bright (e.g. a just-launched app's window): they dim smoothly instead of at once. The window under
                // the pointer brightens and dims the same way.
                log.debug("overlay: switch \(s.topID ?? 0) → \(t.topID) covered \(t.coveredByOverlay) above \(self.hasOtherWindowsAbove(t)) transitioning \(s.transitioning)")
                switchWindows(s, to: t, duration: d)
            } else if s.transitioning, s.topID == t.topID {
                // A recheck while the change to this window is still animating: it ends in the same place, with
                // the newest holes (a window of the app may have moved or resized meanwhile).
                log.debug("overlay: newer target during the change to \(t.topID)")
                s.latest = t
                continue
            } else {
                // Same top window (holes changed) or instant mode.
                log.debug("overlay: place below \(t.orderBelowID)")
                place(s, target: t)
                if w.alphaValue < 1 { fade(w, to: 1, duration: d) }
            }
            s.topID = t.topID
            s.bright = t.brightRegion
            s.holes = t.holes
            s.peekID = t.peekID
        }
    }

    /// Puts the overlay right below the top window with the final mask, at once. The reorder comes first: while the
    /// overlay is still above the window (it was uncovering it), the final mask would dim the window for a moment.
    /// An overlay that's already right below it isn't reordered: while a window is dragged this runs at every frame.
    /// One that isn't on screen is always ordered in, whatever orderOK says: that was judged when the target was
    /// built, and the overlay may have been hidden or replaced since (or its closed predecessor was still listed).
    private func place(_ s: ScreenOverlay, target t: FocusTarget) {
        let w = s.window
        s.transitioning = false
        s.latest = nil
        w.wantVisible = true
        if !t.orderOK || !w.isVisible { orderBelow(w, t.orderBelowID) }
        w.effectView.setMask(maskPath(holes: t.holes, frame: w.frame))
        w.effectView.windowDidOrderIn()
    }

    /// Focus moved to another window. The overlay stays put and only the mask changes, smoothly, in the areas of
    /// the windows that brighten or dim. The background never changes: no second overlay crossfading over the
    /// whole screen (which dims the background twice halfway through and visibly weakens the blur).
    private func switchWindows(_ s: ScreenOverlay, to t: FocusTarget, duration d: TimeInterval) {
        // The mask is in the window's own coordinates: computed from where the window actually is.
        let w = s.window, f = w.frame
        let full = CGPath(rect: f, transform: nil)
        let none = CGMutablePath()
        let oldHoles = s.holes ?? none
        // What's bright right now: the holes plus whatever lies above the overlay. That's more than what we last
        // set when a window appeared above the overlay before we heard of it.
        let oldBright = t.aboveOverlay.map { oldHoles.union($0) } ?? s.bright ?? none
        let newHoles = t.holes ?? none
        let fixed: CGPath, fadeIn: CGPath, fadeOut: CGPath
        let before: () -> Void, after: () -> Void
        let final = maskPath(holes: t.holes, frame: f)

        if !t.coveredByOverlay {
            // The new window rose above the overlay (a click, ⌘Tab) and is bright at once. The overlay moves
            // below it; the old windows dim and the new app's other windows brighten. The old windows dim under the
            // new one too, and the background there stays dimmed: a window that's opening is drawn a little smaller
            // than its frame for a moment, and whatever is bright below it would show around its edges.
            let dimming = t.aboveOverlay == nil ? oldBright : t.dimming.map { oldHoles.union($0) } ?? oldHoles
            fadeIn = dimming.subtracting(newHoles)
            fadeOut = newHoles.subtracting(oldBright)
            fixed = full.subtracting(dimming).subtracting(newHoles)
            before = { [weak self] in self?.orderBelow(w, t.orderBelowID) }
            after = { w.effectView.setMask(final) }
        } else {
            // The active window went away and a window under the overlay takes over (or the effect moves below the
            // window under the pointer): it brightens in place, and the overlay moves below it once it's fully
            // uncovered.
            fadeOut = t.brightRegion.subtracting(oldHoles)
            fadeIn = oldHoles.subtracting(t.brightRegion)
            fixed = full.subtracting(t.brightRegion).subtracting(oldHoles)
            before = {}
            after = { [weak self] in
                self?.orderBelow(w, t.orderBelowID)
                w.effectView.setMask(final)
            }
        }

        s.transitioning = true
        s.latest = nil
        w.effectView.transitionMask(
            fixed: localPath(fixed, frame: f),
            fadeIn: localPath(fadeIn, frame: f),
            fadeOut: localPath(fadeOut, frame: f),
            duration: d, before: before
        ) { [weak self, weak s] in
            guard let self, let s, s.transitioning, s.window.wantVisible else { return }
            if let latest = s.latest {
                // Changed while animating: end with the newest target rather than the one the change started with.
                self.place(s, target: latest)
                s.bright = latest.brightRegion
                s.holes = latest.holes
                return
            }
            s.transitioning = false
            after()
        }
    }

    /// Puts the overlay right below a window, if that window is still on screen. Ordering below a window that's
    /// gone puts the overlay below every window, which shows as the effect vanishing (apps often replace a
    /// launch window right away). Then the overlay stays put and the tracker rechecks.
    private func orderBelow(_ w: OverlayWindow, _ id: CGWindowID) {
        let info = (CGWindowListCopyWindowInfo(.optionIncludingWindow, id) as? [[String: Any]])?.first
        guard (info?[kCGWindowIsOnscreen as String] as? Bool) == true else {
            log.debug("window \(id) is gone: overlay left in place")
            // A recheck shortly (not at once: a window list that hasn't caught up mustn't make a tight loop).
            if !staleRecheckPending {
                staleRecheckPending = true
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak self] in
                    self?.staleRecheckPending = false
                    self?.onStale?()
                }
            }
            return
        }
        w.order(.below, relativeTo: Int(id))
    }

    /// Windows other than the target's bright ones lie above the overlay.
    private func hasOtherWindowsAbove(_ t: FocusTarget) -> Bool { t.dimming != nil }

    private func hideAll(duration d: TimeInterval) {
        for s in screens { hide(s, duration: d) }
    }

    private func hide(_ s: ScreenOverlay, duration d: TimeInterval) {
        let w = s.window
        s.topID = nil
        s.peekID = nil
        s.transitioning = false
        s.latest = nil
        w.wantVisible = false
        guard w.isVisible else { return }
        fade(w, to: 0, duration: d) { [weak w] in
            guard let w, !w.wantVisible else { return }
            w.orderOut(nil)
        }
    }

    private func fade(_ w: OverlayWindow, to alpha: CGFloat, duration d: TimeInterval, completion: (() -> Void)? = nil) {
        if d > 0 {
            NSAnimationContext.runAnimationGroup({ ctx in
                ctx.duration = d
                ctx.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
                w.animator().alphaValue = alpha
            }, completionHandler: completion)
        } else {
            w.alphaValue = alpha
            completion?()
        }
    }

    /// A global path in an overlay's window-local coordinates (f: the window's frame).
    private func localPath(_ path: CGPath, frame f: CGRect) -> CGPath {
        var toLocal = CGAffineTransform(translationX: -f.minX, y: -f.minY)
        return path.copy(using: &toLocal) ?? path
    }

    /// Where the effect is visible: the whole screen minus holes, in window-local coordinates.
    private func maskPath(holes: CGPath?, frame f: CGRect) -> CGPath? {
        guard let holes, holes.boundingBoxOfPath.intersects(f) else { return nil }
        let full = CGPath(rect: f, transform: nil)
        var toLocal = CGAffineTransform(translationX: -f.minX, y: -f.minY)
        let visible = full.subtracting(holes)
        return visible.copy(using: &toLocal)
    }
}
