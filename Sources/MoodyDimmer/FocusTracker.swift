import AppKit
import ApplicationServices
import os

let log = Logger(subsystem: "io.github.roman1kuz.moodydimmer", category: "focus")

/// What has to stay bright on one display.
///
/// With several displays each one keeps its own top window bright: the target of the display holding the active
/// window (activeScreen) carries the targets of the others in `others`, each built the same way around the top
/// window on that display. With Dim Active Display Only there are no others, and the other displays get no effect.
struct FocusTarget: Equatable {
    /// Top window of the active app (on another display: that display's top window).
    let topID: CGWindowID
    /// The window the overlay goes right below: the lowest of the bright windows that follow the top window without
    /// a dimmed one between them (often the top window itself), or the window under the pointer while the effect is
    /// moved below it (Highlight Window Under Pointer).
    let orderBelowID: CGWindowID
    /// Extra holes: the bright windows that stay below the overlay, because a dimmed window lies above them. Global
    /// Cocoa coordinates.
    let holes: CGPath?
    /// Every window that's bright with the top one (brightIDs), above the overlay or in a hole, global Cocoa
    /// coordinates.
    let otherBright: CGPath?
    /// The windows besides the top one that are bright with it: the app's other windows and other apps' windows
    /// lying between them (All App Windows), windows tiled with it (Keep Tiled Windows Bright). Highlight Window
    /// Under Pointer treats them as bright, and one that's destroyed refreshes the target (it may belong to an app
    /// that isn't observed: the top window's app on another display).
    let brightIDs: [CGWindowID]
    /// Screens fully covered by the active window (full screen video, app in full screen).
    /// No effect there: nothing to dim, and in a full screen Space the overlay would end up above the window.
    let fullscreenScreens: [CGRect]
    /// The display this target is for: the one holding most of the top window, global Cocoa coordinates.
    let activeScreen: CGRect?
    /// The overlay already sits right below orderBelowID. If not, reorder even if everything else matches.
    let orderOK: Bool
    /// orderBelowID is under our overlay (the active window went away and the one left below it takes over, only the
    /// top one of the app's windows rose above the overlay, or the effect moves below the window under the pointer), so it has to be uncovered smoothly rather than just rise
    /// above the overlay.
    let coveredByOverlay: Bool
    /// What stays bright: the top window plus otherBright, plus what's revealed under the pointer, global Cocoa
    /// coordinates.
    let brightRegion: CGPath
    /// The active part alone: the top window plus otherBright, without what's revealed under the pointer.
    let activeRegion: CGPath
    /// Windows currently above our overlay, so bright whatever we thought (e.g. a just-launched app's window that
    /// appeared before we knew about it). nil when the overlay isn't on screen. Global Cocoa coordinates.
    let aboveOverlay: CGPath?
    /// The windows between the top window and our overlay that this target doesn't keep bright (the window that was
    /// active before, or one that appeared without its app becoming active): putting the overlay below the top window
    /// will dim them. nil when there are none. Global Cocoa coordinates. Told by window numbers: comparing aboveOverlay with brightRegion would see one where rounded corners of the bright
    /// windows cross, as the path operations leave slivers there (up to about 12×12 pt).
    let dimming: CGPath?
    /// The dimmed window the pointer rests on (Highlight Window Under Pointer): the effect moves below it, so it and
    /// every window above it are bright. peekRegion is its visible part (minus windows on top of it), global Cocoa
    /// coordinates: the pointer has to stay there.
    let peekID: CGWindowID?
    let peekRegion: CGPath?
    /// Raw inputs for a cheap comparison.
    fileprivate let signature: [CGRect]
    /// The targets of the other displays (only on the active display's target).
    fileprivate(set) var others: [FocusTarget] = []

    /// This target and the other displays' ones.
    var all: [FocusTarget] { [self] + others }

    /// The target for a display, or nil when it gets no effect (no window on it, or Dim Active Display Only).
    func target(on screen: CGRect) -> FocusTarget? {
        all.first { $0.activeScreen == screen }
    }

    /// The target for the display under a point, or nil when that display gets no effect.
    func target(at p: CGPoint) -> FocusTarget? {
        all.first { $0.activeScreen?.contains(p) == true }
    }

    static func == (a: FocusTarget, b: FocusTarget) -> Bool {
        a.topID == b.topID && a.orderBelowID == b.orderBelowID && a.peekID == b.peekID && a.signature == b.signature && a.fullscreenScreens == b.fullscreenScreens
            && a.activeScreen == b.activeScreen && a.brightIDs == b.brightIDs && a.others == b.others
    }
}

/// Tracks the active window from events only: NSWorkspace + AXObserver. No polling timers.
final class FocusTracker {
    /// Called when the target changes (nil: no windows on screen, or the desktop is active).
    var onTarget: ((FocusTarget?) -> Void)?

    var mode: FocusMode = .app {
        didSet {
            guard mode != oldValue, running else { return }
            if let pid = observedPID { attach(pid: pid) }
            refresh(force: true)
        }
    }

    /// With several displays, whether the displays without the active window get the effect too, each around its
    /// own top window (off: Dim Active Display Only).
    var dimOtherScreens = true {
        didSet {
            guard dimOtherScreens != oldValue, running else { return }
            refresh(force: true)
        }
    }

    /// Windows laid out side by side with the top window stay bright with it (Keep Tiled Windows Bright).
    var keepTiledBright = true {
        didSet {
            guard keepTiledBright != oldValue, running else { return }
            refresh(force: true)
        }
    }

    /// Corner radius for windows whose real one is unknown (see WindowCorners).
    private static let defaultCornerRadius: CGFloat = 16

    private(set) var lastTarget: FocusTarget?

    /// A dimmed window to show bright while the pointer rests on it (set by PeekWatcher through `highlight`); nil =
    /// none. It's dropped when it's no longer on screen, no longer dimmed, or the top window of its display changes.
    var peekWindowID: CGWindowID? {
        didSet {
            guard peekWindowID != oldValue else { return }
            if peekWindowID == nil { peekForTopID = nil }
            scheduleUpdate()
        }
    }
    /// The top window of the highlighted window's display when the highlight started.
    private var peekForTopID: CGWindowID?

    /// Shows a dimmed window bright: `top` is the top window of its display now.
    func highlight(_ id: CGWindowID, over top: CGWindowID) {
        peekForTopID = top
        if peekWindowID == id { scheduleUpdate() } else { peekWindowID = id }
    }
    private var delivered = false
    private var running = false
    private var updatePending = false

    private var observer: AXObserver?
    private var appElement: AXUIElement?
    private var observedPID: pid_t?
    private var attachRetries = 0
    /// Attach attempts in a row that found the app hung (see retryAttach).
    private var attachTimeouts = 0
    /// The next try, if one is due. Attaching (to any app) or detaching drops it.
    private var attachRetry: DispatchWorkItem?
    /// The requests still to make to the observed app (see runAXSteps).
    private var axSteps: [AXStep] = []
    /// The next go at `axSteps`, if one is due. Detaching drops it.
    private var axStepsWork: DispatchWorkItem?
    /// Every request of attaching to the observed app went through: the ones made since are for single windows.
    private var attached = false
    /// The app wasn't ready to take one of its subscriptions: attach again once the steps are done.
    private var attachFailed = false
    private var workspaceTokens: [NSObjectProtocol] = []
    private var distributedTokens: [NSObjectProtocol] = []
    private var mouseMonitor: Any?
    private var mouseDownMonitor: Any?
    /// A Finder window was closed or minimized while Finder was active. macOS keeps Finder active after its last
    /// window goes, which looks just like the user going to the desktop, but they're still working with the
    /// windows left: those keep the effect (the top one bright). Cleared when an app is activated (Finder too,
    /// e.g. by clicking a desktop item while another app is active), also while the effect is off, or a desktop
    /// item is clicked. A click on the bare desktop doesn't count: on macOS 27 it doesn't activate Finder either, so
    /// it changes nothing elsewhere. Turning the effect off and on again keeps it: that doesn't send the user to the
    /// desktop.
    private var finderWindowClosed = false
    /// Clears `finderWindowClosed` on activations while the effect is off (registered once, for the app's lifetime).
    private var offActivationToken: NSObjectProtocol?
    private let ownPID = ProcessInfo.processInfo.processIdentifier
    /// Screens currently showing a full screen Space. The Space type changes only on a Space change,
    /// so it is computed once per event, not on every refresh.
    private var fullscreenSpaceScreens: [CGRect] = []
    /// The active app has no windows, so the target is the top window on screen, whoever owns it. Other apps'
    /// windows can come and go without any activation or AX event then, so WindowServer's window events trigger
    /// a refresh while this is set (and are ignored otherwise).
    private var followingTopWindow = false
    /// The active app is launching and has no window yet (or its first one hasn't settled: see launchWindowSettle).
    /// Its first window may show up before the app answers AX (so no WindowCreated arrives): WindowServer's window
    /// events trigger a refresh meanwhile.
    private var waitingForLaunchWindow = false
    /// Windows AX reported closed or minimized that WindowServer still lists while their close animation runs
    /// (about 0.2–0.3 s). Skipping them lets the effect move on right away, alongside the animation, instead of
    /// waiting until the window leaves the list.
    private var leavingWindows: Set<CGWindowID> = []
    /// Window numbers of the observed AX windows: a destroyed element no longer tells its number.
    private var windowIDs: [AXUIElement: CGWindowID] = [:]
    private var subscribedToWindowEvents = false

    // MARK: - Lifecycle

    func start() {
        guard !running else { return }
        running = true
        if !subscribedToWindowEvents {
            subscribedToWindowEvents = true
            WindowEvents.subscribe { [weak self] type, window in
                guard let self, self.running else { return }
                // A bright window was destroyed (on any display), or the one an overlay sits below: react at once
                // instead of waiting for a delayed recheck. A close in the active app is usually caught earlier
                // through AX, but the top windows of the other displays and the other apps' windows bright with the
                // top window (tiled, between) belong to apps that aren't observed, and one that closes by itself
                // posts nothing else: its hole would stay bright. With several displays a window shown anywhere
                // counts too: a background app's window can appear on another display (maybe an empty one) without
                // any activation. The event comes as the window starts to show, before the window list has it, so
                // that one is checked again shortly too. While following the top window, any change counts.
                let otherDisplays = self.dimOtherScreens && NSScreen.screens.count > 1
                if self.followingTopWindow || ((self.waitingForLaunchWindow || otherDisplays) && type == WindowEvents.shown)
                    || (type == WindowEvents.destroyed && self.isTargetWindow(window)) {
                    self.scheduleUpdate()
                }
                if otherDisplays, type == WindowEvents.shown { self.refreshSoon() }
            }
        }
        let nc = NSWorkspace.shared.notificationCenter
        if offActivationToken == nil {
            offActivationToken = nc.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil,
                                                queue: .main) { [weak self] note in
                let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
                guard let self, !self.running, app?.processIdentifier != self.ownPID else { return }
                self.finderWindowClosed = false
            }
        }
        workspaceTokens = [
            nc.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] note in
                let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
                if app?.processIdentifier != self?.ownPID { self?.finderWindowClosed = false }
                self?.frontAppChanged(app?.processIdentifier)
            },
            // After an app quits, macOS activates the next one with a delay, or none at all.
            nc.addObserver(forName: NSWorkspace.didTerminateApplicationNotification, object: nil, queue: .main) { [weak self] note in
                if let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication {
                    self?.appsWithWindow.remove(app.processIdentifier)
                }
                self?.scheduleUpdate()
                self?.refreshSoon()
            },
            nc.addObserver(forName: NSWorkspace.didHideApplicationNotification, object: nil, queue: .main) { [weak self] _ in
                self?.scheduleUpdate()
                self?.refreshSoon()
            },
        ]
        // After a Space change, wake, unlock or user switch the active app may stay the same,
        // so no activation notification arrives: recompute explicitly.
        for name in [NSWorkspace.activeSpaceDidChangeNotification,
                     NSWorkspace.didWakeNotification,
                     NSWorkspace.screensDidWakeNotification,
                     NSWorkspace.sessionDidBecomeActiveNotification] {
            workspaceTokens.append(nc.addObserver(forName: name, object: nil, queue: .main) { [weak self] note in
                log.debug("system event: \(note.name.rawValue, privacy: .public)")
                self?.resync()
            })
        }
        distributedTokens = [
            DistributedNotificationCenter.default().addObserver(
                forName: .init("com.apple.screenIsUnlocked"), object: nil, queue: .main
            ) { [weak self] _ in
                log.debug("screen unlocked")
                self?.resync()
            },
        ]
        // Safety net for missed AX events (or a reset Accessibility permission): recheck after
        // a mouse click. Fires on clicks only; monitoring the mouse needs no permission.
        // The monitor sees the event before the app handles it (e.g. closes a window via the
        // close button), so delayed rechecks are needed too.
        // A click on a desktop item after Finder's last window closed: the user is working with the desktop now, and
        // the items mustn't sit under the effect. The press comes before the release that closes a window, so it
        // can't clear the mark the close sets.
        mouseDownMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown]) { [weak self] _ in
            guard let self, self.finderWindowClosed else { return }
            let p = NSEvent.mouseLocation
            guard Self.isOnDesktop(p), self.isOnDesktopItem(p) else { return }
            self.finderWindowClosed = false
            self.scheduleUpdate()
        }
        mouseMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseUp]) { [weak self] _ in
            self?.scheduleUpdate()
            self?.refreshSoon()
        }
        frontAppChanged(NSWorkspace.shared.frontmostApplication?.processIdentifier)
    }

    /// The window is one a target keeps bright (the top window, or another window cut out with it) or puts its
    /// overlay below, on any display.
    private func isTargetWindow(_ window: CGWindowID) -> Bool {
        lastTarget?.all.contains { $0.topID == window || $0.orderBelowID == window || $0.brightIDs.contains(window) }
            == true
    }

    func stop() {
        guard running else { return }
        running = false
        workspaceTokens.forEach { NSWorkspace.shared.notificationCenter.removeObserver($0) }
        distributedTokens.forEach { DistributedNotificationCenter.default().removeObserver($0) }
        workspaceTokens = []
        distributedTokens = []
        if let m = mouseMonitor { NSEvent.removeMonitor(m) }
        if let m = mouseDownMonitor { NSEvent.removeMonitor(m) }
        mouseMonitor = nil
        mouseDownMonitor = nil
        // finderWindowClosed is kept (see there).
        detach()
        lastTarget = nil
        delivered = false
    }

    /// Retry attaching AX (e.g. after the permission is granted).
    func ensureAttached() {
        guard running, observer == nil, AXIsProcessTrusted(),
              let pid = NSWorkspace.shared.frontmostApplication?.processIdentifier, pid != ownPID else { return }
        attach(pid: pid)
        refresh(force: false)
    }

    // MARK: - Events

    private func frontAppChanged(_ pid: pid_t?) {
        guard let pid, pid != ownPID else { return }
        log.debug("activated pid \(pid)")
        // AX is attached before the refresh, on purpose. WindowServer raises the activated app's window a little after
        // the activation is announced; attaching takes some tens of milliseconds, by which time the window is usually
        // above the overlay, so the overlay moves below it at once and the old window dims smoothly. A refresh right
        // away would find the window still under the overlay and uncover it with a slower animation instead, with
        // the old window dimming in a jump at the end (measured: 40–100 ms vs 170–220 ms to the reorder).
        if pid != observedPID || observer == nil {
            attachRetries = 0
            attachTimeouts = 0
            attach(pid: pid)
        }
        refresh(force: false)
        refreshSoon()
    }

    /// Full resync: reattach AX to the current app and reorder the overlay.
    private func resync() {
        guard running else { return }
        if let pid = NSWorkspace.shared.frontmostApplication?.processIdentifier, pid != ownPID {
            attachRetries = 0
            attachTimeouts = 0
            attach(pid: pid)
        }
        refresh(force: true)
        refreshSoon()
    }

    /// WindowServer raises an activated app's window with a delay (sometimes hundreds of ms for
    /// heavy apps), so recheck twice. This isn't polling: it runs only after an event. A burst of events
    /// moves the two rechecks after the last one instead of adding two per event.
    private func refreshSoon() {
        pendingRechecks.forEach { $0.cancel() }
        pendingRechecks = [0.12, 0.4].map { delay in
            let work = DispatchWorkItem { [weak self] in self?.scheduleUpdate() }
            DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
            return work
        }
    }
    private var pendingRechecks: [DispatchWorkItem] = []

    /// Coalesces a burst of events (e.g. a window drag) into one refresh per runloop pass.
    func scheduleUpdate() {
        guard running, !updatePending else { return }
        updatePending = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.updatePending = false
            self.refresh(force: false)
        }
    }

    func refresh(force: Bool) {
        guard running else { return }
        if force { fullscreenSpaceScreens = Spaces.fullscreenScreens() }
        var front = NSWorkspace.shared.frontmostApplication
        // Our own app is in front (an alert, the shortcut recorder, or our menu while no other app was active):
        // keep things as they are. A pending highlight under the pointer can't be applied now, so it's dropped
        // rather than left hanging. With nothing shown yet (the effect was just turned on) or a forced refresh,
        // there's nothing to keep: go by the top window on screen, as when no app is active.
        if front?.processIdentifier == ownPID {
            peekWindowID = nil
            if delivered && !force { return }
            front = nil
        }
        // There may be no active app at all (an app quit and focus went nowhere),
        // or it is already terminating: that means "no active window".
        var target: FocusTarget?
        // Read once: without an active window the target is looked for twice.
        let screens = NSScreen.screens.map(\.frame)
        let windows = normalWindows(screens: screens)
        if let front, !front.isTerminated, !front.isHidden {
            target = buildTargets(pid: front.processIdentifier, windows: windows, screens: screens)
            // A just-launched app's first window counts only once it has stayed a normal window for a moment (see
            // launchWindowSettle). Meanwhile it lies above the overlay anyway, so it's bright already.
            if let t = target, isLaunching(front), !launchWindowSettled(pid: front.processIdentifier, window: t.topID) {
                waitingForLaunchWindow = true
                peekWindowID = nil
                return
            }
            if target != nil { appsWithWindow.insert(front.processIdentifier) }
        }
        // The app was just launched and hasn't shown a window yet (heavy apps take seconds to open).
        // That isn't "no active window": keep the effect as is, without flicker. The window arrives via AX
        // (WindowCreated); if it never does, the normal rule applies once the launch grace period ends.
        if target == nil, let front, !front.isTerminated, !front.isHidden, isLaunching(front) {
            waitingForLaunchWindow = true
            peekWindowID = nil
            return
        }
        waitingForLaunchWindow = false
        // No active window (the last one was closed, or an app quit and focus went nowhere): the top window on
        // screen stays bright, with the same Keep Bright rule, so other windows still don't sit in the dimmed
        // background. Except on the desktop (Finder active without windows): the user is working with the
        // desktop's files then, so nothing is dimmed. Closing or minimizing Finder's last window leaves Finder
        // active too, but that isn't the desktop (finderWindowClosed).
        followingTopWindow = false
        if target == nil, !isDesktop(front) || finderWindowClosed {
            followingTopWindow = true
            if let pid = topWindowOwner(in: windows) { target = buildTargets(pid: pid, windows: windows, screens: screens) }
        }
        // orderOK == false: the window is there but the overlay isn't right below it (the window rose after
        // we placed the overlay, or something got in between): reorder even if the target "didn't change".
        let misplaced = target?.all.contains { !$0.orderOK } == true
        if force || !delivered || target != lastTarget || misplaced {
            if target == nil {
                log.debug("no window to keep bright (\(front?.localizedName ?? "no frontmost app", privacy: .public))")
            } else if followingTopWindow, target != lastTarget {
                log.debug("no active window: keeping the top window on screen bright")
            } else if misplaced && target == lastTarget {
                log.debug("reorder: overlay not directly under window")
            }
            lastTarget = target
            delivered = true
            onTarget?(target)
        }
    }

    /// How long to wait for the first window of a just-launched app.
    private let launchGrace: TimeInterval = 8
    private var launchCheckPID: pid_t?
    /// Apps that have already shown a window: they aren't waited for any more, even within the grace period. When
    /// such an app closes or minimizes its window right after launch (a welcome or splash window), the effect moves
    /// on at once; otherwise the overlay, left without the window it was below, would dim the whole screen.
    private var appsWithWindow: Set<pid_t> = []

    private func isLaunching(_ app: NSRunningApplication) -> Bool {
        guard !appsWithWindow.contains(app.processIdentifier),
              let launched = app.launchDate ?? Self.startDate(of: app.processIdentifier) else { return false }
        let remaining = launchGrace - Date().timeIntervalSince(launched)
        guard remaining > 0 else { return false }
        // One check at the end of the grace period, for an app that never opens a window.
        if launchCheckPID != app.processIdentifier {
            launchCheckPID = app.processIdentifier
            DispatchQueue.main.asyncAfter(deadline: .now() + remaining + 0.05) { [weak self] in
                self?.launchCheckPID = nil
                self?.scheduleUpdate()
            }
        }
        return true
    }

    /// When a process started. NSRunningApplication knows the launch date only of apps launched through
    /// LaunchServices; a process another app spawns (a browser extension's native helper) has none.
    private static func startDate(of pid: pid_t) -> Date? {
        var info = kinfo_proc()
        var size = MemoryLayout<kinfo_proc>.stride
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, pid]
        guard sysctl(&mib, 4, &info, &size, nil, 0) == 0, size > 0 else { return nil }
        let t = info.kp_proc.p_un.__p_starttime
        return Date(timeIntervalSince1970: Double(t.tv_sec) + Double(t.tv_usec) / 1_000_000)
    }

    /// How long a just-launched app's first window has to stay a normal window before it counts. Some helper apps
    /// show their window at the normal level and raise it to the modal panel level a few frames later (a browser
    /// extension's native dialogs, each one a new process: measured about 70 ms). Taken as the active window
    /// meanwhile, it would dim the window it belongs over, which comes back bright as soon as the dialog leaves the
    /// normal level.
    private static let launchWindowSettle: TimeInterval = 0.15
    /// The first window of a launching app, and when it was first seen.
    private var launchWindow: (pid: pid_t, id: CGWindowID, since: TimeInterval)?

    private func launchWindowSettled(pid: pid_t, window: CGWindowID) -> Bool {
        let now = ProcessInfo.processInfo.systemUptime
        if let w = launchWindow, w.pid == pid, w.id == window {
            guard now - w.since >= Self.launchWindowSettle else { return false }  // its recheck is already on the way
            launchWindow = nil
            return true
        }
        launchWindow = (pid, window, now)
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.launchWindowSettle + 0.01) { [weak self] in
            self?.scheduleUpdate()
        }
        return false
    }

    // MARK: - AX

    /// Moves and resizes are followed in both modes: the active window's frame tells Highlight Window Under Pointer
    /// where the active window is, and in All App Windows mode the holes follow the windows.
    private var windowNotifications: [String] {
        [kAXUIElementDestroyedNotification, kAXWindowMovedNotification, kAXWindowResizedNotification]
    }

    /// How long an AX request waits for the app to answer. AX calls block the calling (main) thread, and a hung app
    /// never answers: each request then waits this long (measured: every one of them, separately).
    private static let axTimeout: Float = 0.5
    /// How long the main thread makes AX requests in one go, and the pause before it goes on. Attaching to an ordinary
    /// app takes less than that (up to about 70 ms).
    private static let axBudget: TimeInterval = 0.2
    private static let axPause: TimeInterval = 0.1

    /// One request of observing an app.
    private enum AXStep {
        case subscribe(AXUIElement, String)
        /// Lists the app's windows and adds the steps to observe them.
        case listWindows(AXUIElement)
        /// Remembers a window's number (see windowIDs).
        case identify(AXUIElement)
    }

    /// A request that failed after `axTimeout` waited for an app that isn't answering (hung), unlike one that
    /// failed at once (an app still launching): further requests would wait just as long, so they're skipped.
    private static func timedOut(_ err: AXError, since start: TimeInterval) -> Bool {
        err == .cannotComplete && ProcessInfo.processInfo.systemUptime - start >= Double(axTimeout) / 2
    }

    private func attach(pid: pid_t) {
        detach()
        observedPID = pid
        guard AXIsProcessTrusted() else {
            log.debug("accessibility not trusted — AX tracking disabled")
            return
        }
        var obs: AXObserver?
        guard AXObserverCreate(pid, axCallback, &obs) == .success, let obs else {
            retryAttach(pid)
            return
        }
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, Self.axTimeout)
        appElement = app
        // Moves and resizes come from the windows' own subscriptions (observeWindow): with the app's as well, each one
        // would arrive, and refresh the target, twice.
        let appNotifications = [
            kAXFocusedWindowChangedNotification,
            kAXMainWindowChangedNotification,
            kAXWindowCreatedNotification,
            kAXWindowMiniaturizedNotification,
            kAXWindowDeminiaturizedNotification,
            kAXApplicationHiddenNotification,
            kAXApplicationShownNotification,
        ]

        CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(obs), .commonModes)
        observer = obs
        // Window close/move notifications arrive reliably only when subscribed on the window element itself.
        axSteps = appNotifications.map { .subscribe(app, $0) } + [.listWindows(app)]
        runAXSteps()
    }

    /// Makes the requests in `axSteps`, for at most `axBudget` in one go: the rest follows after a short pause for the
    /// events that came in meanwhile. An app that answers, but slowly, would otherwise hold the main thread for as
    /// long as all its answers take (measured: 1.6 s for an app with 5 windows that answers in 0.2 s).
    private func runAXSteps() {
        guard let obs = observer, let pid = observedPID else { return }
        let refcon = Unmanaged.passUnretained(self).toOpaque()
        let deadline = ProcessInfo.processInfo.systemUptime + Self.axBudget
        while !axSteps.isEmpty {
            let start = ProcessInfo.processInfo.systemUptime
            guard start < deadline else {
                if axStepsWork == nil { continueAXSteps(after: Self.axPause) }
                return
            }
            var err = AXError.success
            let step = axSteps.removeFirst()
            switch step {
            case .subscribe(let element, let n):
                err = AXObserverAddNotification(obs, element, n as CFString, refcon)
                if element == appElement,
                   err == .cannotComplete || err == .notImplemented && n == kAXFocusedWindowChangedNotification {
                    attachFailed = true
                }
            case .listWindows(let app):
                var windows: CFTypeRef?
                err = AXUIElementCopyAttributeValue(app, kAXWindowsAttribute as CFString, &windows)
                axSteps += Self.axElements(windows).flatMap(steps(observing:))
            case .identify(let window):
                if let id = Self.windowID(of: window) { windowIDs[window] = id }
            }
            // The app is hung: every further request would wait for the timeout too.
            if Self.timedOut(err, since: start) {
                // Only a window is missing: the subscriptions made so far still work, and attaching again would drop
                // them for as long as the app stays hung. Go on from here later (see retryAttach for the delays).
                if attached {
                    guard attachRetries < Self.maxRetries else {
                        axSteps = []
                        return
                    }
                    attachRetries += 1
                    attachTimeouts += 1
                    axSteps.insert(step, at: 0)
                    continueAXSteps(after: Self.hungDelay(timeouts: attachTimeouts))
                    return
                }
                axSteps = []
                retryAttach(pid, hung: true)
                return
            }
        }
        // A just-launched app isn't ready to answer AX yet: try again later.
        if attachFailed {
            attachFailed = false
            retryAttach(pid)
            return
        }
        attached = true
        attachRetries = 0
        attachTimeouts = 0
    }

    private func continueAXSteps(after delay: TimeInterval) {
        axStepsWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            self?.axStepsWork = nil
            self?.runAXSteps()
        }
        axStepsWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    /// Tries in a row before giving up on an app that isn't ready or is hung.
    private static let maxRetries = 32

    /// How long to leave a hung app alone after so many timeouts in a row.
    private static func hungDelay(timeouts: Int) -> TimeInterval { min(8, pow(2, Double(timeouts - 1))) }

    /// A launching app may start answering AX only after a few seconds: it's asked again soon. A hung app may stay
    /// hung for much longer, and each try costs one timeout on the main thread: it's asked again after 1 s, then
    /// 2, 4 and 8 s apart (up to about 4 minutes), so it can't keep the menu and the effect waiting.
    private func retryAttach(_ pid: pid_t, hung: Bool = false) {
        guard attachRetries < Self.maxRetries else { return }
        attachRetries += 1
        attachTimeouts = hung ? attachTimeouts + 1 : 0
        let delay = hung ? Self.hungDelay(timeouts: attachTimeouts) : 0.25
        log.debug("""
            AX attach failed for pid \(pid)\(hung ? " (not answering)" : "", privacy: .public), \
            retry \(self.attachRetries) in \(delay) s
            """)
        attachRetry?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.running,
                  NSWorkspace.shared.frontmostApplication?.processIdentifier == pid else { return }
            self.attach(pid: pid)
            self.scheduleUpdate()
        }
        attachRetry = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    /// Subscribes to a window's notifications.
    private func observeWindow(_ element: AXUIElement) {
        // Several events in a row can name a window whose steps are still waiting.
        let queued = axSteps.contains { if case .identify(let window) = $0 { window == element } else { false } }
        if !queued { axSteps += steps(observing: element) }
        // During the pause between two goes the steps wait for the next one. While a hung app is left alone, an event
        // from it means that it may be answering again.
        if axStepsWork == nil || attachTimeouts > 0 { runAXSteps() }
    }

    private func steps(observing window: AXUIElement) -> [AXStep] {
        // Children don't inherit the app element's timeout: a hung app mustn't block us here either.
        AXUIElementSetMessagingTimeout(window, Self.axTimeout)
        return [.identify(window)] + windowNotifications.map { .subscribe(window, $0) }
    }

    fileprivate func handle(notification: String, element: AXUIElement) {
        // The element comes with the system's own, longer timeout: an app that hangs right after an event mustn't
        // block us for that long when the element is asked for its window number.
        AXUIElementSetMessagingTimeout(element, Self.axTimeout)
        switch notification {
        case kAXWindowCreatedNotification:
            observeWindow(element)
            scheduleUpdate()
        case kAXUIElementDestroyedNotification, kAXWindowMiniaturizedNotification:
            if observedIsFinder { finderWindowClosed = true }
            let id = windowIDs[element] ?? Self.windowID(of: element)
            if notification == kAXUIElementDestroyedNotification { windowIDs[element] = nil }
            if let id { markLeaving(id) }
            scheduleUpdate()
            refreshSoon()
        case kAXWindowDeminiaturizedNotification:
            // Restored right after it was minimized: it isn't leaving any more, or the refresh would skip it.
            if let id = windowIDs[element] ?? Self.windowID(of: element) { leavingWindows.remove(id) }
            scheduleUpdate()
            refreshSoon()
        case kAXApplicationHiddenNotification, kAXFocusedWindowChangedNotification, kAXMainWindowChangedNotification:
            // AX reports a window close or switch (Cmd+`) before WindowServer updates the window order:
            // the list is still stale right away, so recheck later too.
            // A window that wasn't listed when AX was attached (e.g. it was on another Space) is observed from now on.
            // (An app that was hidden sends itself, not a window.)
            if notification != kAXApplicationHiddenNotification, windowIDs[element] == nil,
               Self.windowID(of: element) != nil { observeWindow(element) }
            scheduleUpdate()
            refreshSoon()
        default:
            scheduleUpdate()
        }
    }

    private func detach() {
        if let obs = observer {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(obs), .commonModes)
        }
        observer = nil
        observedPID = nil
        appElement = nil
        windowIDs.removeAll()
        axSteps = []
        axStepsWork?.cancel()
        axStepsWork = nil
        attached = false
        attachFailed = false
        attachRetry?.cancel()
        attachRetry = nil
    }

    /// The app's active window is in system full screen mode (its own Space).
    /// Geometry can't tell: on displays with a notch a full screen window is the same size
    /// as a zoomed one. So ask the focused and main windows for the AXFullScreen attribute.
    private func isFrontWindowFullScreen(pid: pid_t) -> Bool {
        guard let app = appElement, observedPID == pid else { return false }
        for attr in [kAXFocusedWindowAttribute, kAXMainWindowAttribute] {
            var value: CFTypeRef?
            guard AXUIElementCopyAttributeValue(app, attr as CFString, &value) == .success,
                  let win = Self.axElement(value) else { continue }
            AXUIElementSetMessagingTimeout(win, Self.axTimeout)
            if AXUIElementCopyAttributeValue(win, "AXFullScreen" as CFString, &value) == .success,
               (value as? Bool) == true {
                return true
            }
        }
        return false
    }

    // MARK: - Checked AX values

    /// An attribute's value as an element, if it is one. An app answers AX requests itself and may return any type
    /// for any attribute, and Swift's casts don't check CoreFoundation types (`as?` to them always succeeds), so
    /// the type ID is compared instead.
    private static func axElement(_ value: CFTypeRef?) -> AXUIElement? {
        guard let value, CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
        return unsafeDowncast(value, to: AXUIElement.self)
    }

    /// The elements of an array attribute; anything else in it is skipped.
    private static func axElements(_ value: CFTypeRef?) -> [AXUIElement] {
        guard let value, CFGetTypeID(value) == CFArrayGetTypeID() else { return [] }
        return (value as! [AnyObject]).compactMap(axElement)
    }

    private static func axValue(_ value: CFTypeRef?) -> AXValue? {
        guard let value, CFGetTypeID(value) == AXValueGetTypeID() else { return nil }
        return unsafeDowncast(value, to: AXValue.self)
    }

    // MARK: - Window list

    /// CGWindowID of an AX window element (private but long-standing `_AXUIElementGetWindow`). It no longer
    /// answers once the element is destroyed, so the numbers are kept from when the windows are first observed.
    private typealias GetWindow = @convention(c) (AXUIElement, UnsafeMutablePointer<CGWindowID>) -> AXError
    private static let getWindow: GetWindow? = dlsym(dlopen(nil, RTLD_NOW), "_AXUIElementGetWindow")
        .map { unsafeBitCast($0, to: GetWindow.self) }

    private static func windowID(of element: AXUIElement) -> CGWindowID? {
        var id: CGWindowID = 0
        guard let getWindow, getWindow(element, &id) == .success, id != 0 else { return nil }
        return id
    }

    private func markLeaving(_ id: CGWindowID) {
        leavingWindows.insert(id)
        // By then it's gone from the window list (or, if it was only hidden, it may be back): a refresh then, as a
        // window that was skipped meanwhile counts again.
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in
            guard let self, self.leavingWindows.remove(id) != nil else { return }
            self.scheduleUpdate()
        }
    }

    /// Nothing but the desktop under the point: no window of any level (the menu bar, the Dock, menus and other
    /// apps' panels are windows too), other than our overlays. Checked only on a click, while `finderWindowClosed`,
    /// so a desktop item covered by a window doesn't count.
    private static func isOnDesktop(_ cocoa: CGPoint) -> Bool {
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
                as? [[String: Any]] else { return true }
        let ownPID = ProcessInfo.processInfo.processIdentifier
        let p = CGPoint(x: cocoa.x, y: (NSScreen.screens.first?.frame.height ?? 0) - cocoa.y)  // Quartz
        return !list.contains { w in
            let layer = w[kCGWindowLayer as String] as? Int ?? 0
            guard layer >= 0, !((w[kCGWindowOwnerPID as String] as? pid_t) == ownPID && layer == 0),
                  (w[kCGWindowAlpha as String] as? Double ?? 1) > 0.01,
                  let bd = w[kCGWindowBounds as String] as? NSDictionary,
                  let r = CGRect(dictionaryRepresentation: bd as CFDictionary) else { return false }
            return r.contains(p)
        }
    }

    /// A desktop item (an icon or its name) is under the point. Finder exposes the desktop as a scroll area with the
    /// items inside; with desktop items turned off there's none. The items' frames are compared rather than their
    /// roles, so the exact AX structure doesn't matter. Only checked on a click, while `finderWindowClosed`.
    private func isOnDesktopItem(_ cocoa: CGPoint) -> Bool {
        guard observedIsFinder, let app = appElement else { return false }
        let p = CGPoint(x: cocoa.x, y: (NSScreen.screens.first?.frame.height ?? 0) - cocoa.y)  // AX: top-left origin
        // A hung Finder mustn't stall the click: every element gets a short timeout (children don't inherit the
        // app element's), and the whole walk gives up after a moment.
        let deadline = ProcessInfo.processInfo.systemUptime + 0.3
        func attribute(_ e: AXUIElement, _ name: String) -> CFTypeRef? {
            guard ProcessInfo.processInfo.systemUptime < deadline else { return nil }
            AXUIElementSetMessagingTimeout(e, 0.1)
            var value: CFTypeRef?
            return AXUIElementCopyAttributeValue(e, name as CFString, &value) == .success ? value : nil
        }
        func children(_ e: AXUIElement) -> [AXUIElement] { Self.axElements(attribute(e, kAXChildrenAttribute)) }
        func frame(_ e: AXUIElement) -> CGRect? {
            var pos = CGPoint.zero, size = CGSize.zero
            guard let p = Self.axValue(attribute(e, kAXPositionAttribute)),
                  let s = Self.axValue(attribute(e, kAXSizeAttribute)),
                  AXValueGetValue(p, .cgPoint, &pos), AXValueGetValue(s, .cgSize, &size)
            else { return nil }
            return CGRect(origin: pos, size: size)
        }
        // An item is far smaller than the screen; the desktop's own groups span all of it.
        let screenArea = NSScreen.screens.map { $0.frame.width * $0.frame.height }.max() ?? 0
        func containsItem(_ e: AXUIElement, depth: Int) -> Bool {
            children(e).contains { child in
                if let f = frame(child), f.contains(p), f.width * f.height < screenArea / 4 { return true }
                return depth < 3 && containsItem(child, depth: depth + 1)
            }
        }
        return children(app).contains { (attribute($0, kAXRoleAttribute) as? String) == kAXScrollAreaRole
            && containsItem($0, depth: 1) }
    }

    private var observedIsFinder: Bool {
        guard let pid = observedPID else { return false }
        return NSRunningApplication(processIdentifier: pid)?.bundleIdentifier == "com.apple.finder"
    }

    /// Finder is active without windows of its own: the user clicked the desktop (unless `finderWindowClosed`: its
    /// last window was just closed or minimized).
    private func isDesktop(_ front: NSRunningApplication?) -> Bool {
        guard let front, !front.isTerminated, !front.isHidden else { return false }
        return front.bundleIdentifier == "com.apple.finder"
    }

    /// Owner of the top normal window on screen.
    private func topWindowOwner(in windows: [ListedWindow]) -> pid_t? {
        windows.first { $0.owner != ownPID && $0.rect != nil }?.owner
    }

    /// A normal window (layer 0) from the window list.
    private struct ListedWindow {
        let id: CGWindowID
        let owner: pid_t
        /// Global Cocoa frame. For other apps' windows only when actually visible and not leaving (otherwise nil:
        /// they don't count); for our own windows (the overlays) always.
        let rect: CGRect?
        /// The radius of its rounded corners.
        var radius: CGFloat = FocusTracker.defaultCornerRadius
    }

    /// The normal windows on screen, front to back.
    private func normalWindows(screens: [CGRect]) -> [ListedWindow] {
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
                as? [[String: Any]] else { return [] }
        let primaryHeight = screens.first?.height ?? 0
        var windows: [ListedWindow] = list.compactMap { w in
            guard (w[kCGWindowLayer as String] as? Int) == 0, let owner = w[kCGWindowOwnerPID as String] as? pid_t
            else { return nil }
            let id = w[kCGWindowNumber as String] as? CGWindowID ?? 0
            let rect: CGRect?
            if owner == ownPID {
                rect = (w[kCGWindowBounds as String] as? NSDictionary)
                    .flatMap { CGRect(dictionaryRepresentation: $0 as CFDictionary) }
                    .map { CGRect(x: $0.minX, y: primaryHeight - $0.maxY, width: $0.width, height: $0.height) }
            } else {
                rect = leavingWindows.contains(id) ? nil : Self.visibleRect(w, screens: screens, primaryHeight: primaryHeight)
            }
            return ListedWindow(id: id, owner: owner, rect: rect)
        }
        let radii = WindowCorners.radii(of: windows.filter { $0.owner != ownPID && $0.rect != nil }.map(\.id))
        for i in windows.indices {
            if let radius = radii[windows[i].id] { windows[i].radius = radius }
        }
        return windows
    }

    /// The display holding most of a rect.
    private static func screen(holding rect: CGRect, in screens: [CGRect]) -> CGRect? {
        screens.max { area($0.intersection(rect)) < area($1.intersection(rect)) }
    }

    private static func area(_ r: CGRect) -> CGFloat { r.isNull ? 0 : r.width * r.height }

    /// A window's frame in global Cocoa coordinates if it's actually visible: not transparent, not tiny, on a
    /// screen. Filters out invisible helper windows (Electron, Telegram, Zoom…).
    private static func visibleRect(_ w: [String: Any], screens: [CGRect], primaryHeight: CGFloat) -> CGRect? {
        guard (w[kCGWindowAlpha as String] as? Double ?? 1) > 0.01,
              let bd = w[kCGWindowBounds as String] as? NSDictionary,
              let r = CGRect(dictionaryRepresentation: bd as CFDictionary),
              r.width > 8, r.height > 8
        else { return nil }
        // Global Quartz coordinates (top-left) → Cocoa (bottom-left).
        let rect = CGRect(x: r.minX, y: primaryHeight - r.maxY, width: r.width, height: r.height)
        return screens.contains(where: { $0.intersects(rect) }) ? rect : nil
    }

    /// The target for the app's top window and, with several displays, the targets of the other displays.
    private func buildTargets(pid: pid_t, windows: [ListedWindow], screens: [CGRect]) -> FocusTarget? {
        guard let top = windows.first(where: { $0.owner == pid && $0.owner != ownPID && $0.rect != nil })
        else { return nil }
        // With one display, everything is on it.
        let active = screens.count > 1 ? Self.screen(holding: top.rect!, in: screens) : nil
        guard var target = buildTarget(pid: pid, windows: windows, screens: screens, within: active) else { return nil }
        if let active, dimOtherScreens {
            // Each other display keeps its own top window bright: the top window mostly on it, whoever owns it.
            for s in screens where s != active {
                guard let w = windows.first(where: { w in
                          w.owner != ownPID && w.rect.map { Self.screen(holding: $0, in: screens) == s } == true
                      }),
                      let t = buildTarget(pid: w.owner, windows: windows, screens: screens, within: s, top: w.id)
                else { continue }
                target.others.append(t)
            }
        }
        if peekWindowID != nil, !target.all.contains(where: { $0.peekID != nil }) {
            peekWindowID = nil  // gone, or not dimmed any more
        }
        return target
    }

    /// What stays bright around the app's top window. With several displays it's built for one display (`within`)
    /// from the windows on it, and its overlay is the one on that display; `top` picks the top window there (by
    /// default the app's first window on it).
    private func buildTarget(pid: pid_t, windows all: [ListedWindow], screens allScreens: [CGRect],
                             within: CGRect?, top forcedTop: CGWindowID? = nil) -> FocusTarget? {
        let windows = within.map { s in all.filter { w in w.rect.map { Self.area($0.intersection(s)) > 0 } ?? false } } ?? all
        let screens = within.map { [$0] } ?? allScreens

        // Windows are told by their rounded shape: with square or differently rounded corners the background would
        // show undimmed in the gaps.
        let radii = Dictionary(windows.map { ($0.id, $0.radius) }, uniquingKeysWith: { a, _ in a })
        func rounded(_ rect: CGRect, _ id: CGWindowID) -> CGPath {
            let radius = min(radii[id] ?? Self.defaultCornerRadius, rect.width / 2, rect.height / 2)
            return CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)
        }

        // Windows above our overlay (everything before it in the front-to-back list).
        var above: CGMutablePath? = CGMutablePath()
        var aboveWindows: [(id: CGWindowID, path: CGPath)] = []
        for w in windows {
            if w.owner == ownPID { break }
            guard let rect = w.rect else { continue }
            let path = rounded(rect, w.id)
            aboveWindows.append((w.id, path))
            above?.addPath(path)
        }
        if !windows.contains(where: { $0.owner == ownPID }) {
            above = nil  // the overlay isn't on screen
        }

        var topID: CGWindowID?
        var topRect = CGRect.null
        var overlayAbove = false
        // Other apps' windows below the top window, front to back. One that lies over a window of the app further
        // down (between the app's windows) is shown bright as a whole: dimmed, it would sit like a dark patch
        // on the app's bright windows.
        var others: [(id: CGWindowID, rect: CGRect, between: Bool)] = []
        var appWindows: [CGRect] = []
        var appWindowIDs: [CGWindowID] = []
        // Highlight Window Under Pointer: the window, every window on top of it, and where the overlay is. A window
        // that's part of a layout (Keep Tiled Windows Bright) is highlighted with the whole layout: the overlay goes
        // below the lowest of its windows. Otherwise which neighbours brighten would depend on their order.
        var peekGroup: Set<CGWindowID> = []
        if let peek = peekWindowID, let r = windows.first(where: { $0.id == peek })?.rect {
            peekGroup = [peek]
            if keepTiledBright {
                for t in tiledWindows(top: peek, rect: r, windows: windows, screens: screens, coverCounts: false) {
                    peekGroup.insert(t.id)
                }
            }
        }
        var allAbove: [CGRect] = []
        var allAboveIDs: [CGWindowID] = []
        var overlaySeen = false
        var peekFound = false              // the highlighted window itself
        var peekLowest: CGWindowID?        // the lowest window of its group found so far: the overlay goes below it
        var peekParts: [(id: CGWindowID, rect: CGRect, occluders: [CGRect])] = []
        var revealed: [CGRect] = []        // the group and everything above it: bright while it's highlighted
        var revealedIDs: [CGWindowID] = []
        var peekCovered = false            // the overlay is still above the lowest one
        var peekOrderOK = false            // the overlay already sits right below the lowest one
        var peekOrderChecked = false
        // Only the target whose top window it was highlighted over looks for it.
        var peekPending: Bool { !peekGroup.isEmpty && topID != nil && topID == peekForTopID }
        // Windows above the top window (on another display: windows mostly elsewhere that reach onto this one).
        var aboveTop: [CGRect] = []
        var aboveTopIDs: [CGWindowID] = []

        for w in windows {
            let owner = w.owner

            if owner == ownPID {
                if topID == nil { overlayAbove = true }
                if peekLowest != nil, !peekOrderChecked { peekOrderOK = true; peekOrderChecked = true }
                overlaySeen = true
                continue
            }

            guard let rect = w.rect else { continue }
            if peekLowest != nil { peekOrderChecked = true }  // another window between it and the overlay

            // Only a dimmed window can be highlighted: below the app's top window, and not one of the app's
            // windows that All App Windows keeps bright anyway.
            if peekPending, peekGroup.contains(w.id), !(mode == .app && owner == pid) {
                peekGroup.remove(w.id)
                if w.id == peekWindowID { peekFound = true }
                peekParts.append((w.id, rect, allAbove.filter { $0.intersects(rect) }))
                revealed = allAbove + [rect]
                revealedIDs = allAboveIDs + [w.id]
                peekCovered = overlaySeen
                peekLowest = w.id
                peekOrderOK = false
                peekOrderChecked = false
            }
            allAbove.append(rect)
            allAboveIDs.append(w.id)

            guard topID != nil else {
                // Everything above the app's top window is above the overlay anyway.
                if owner == pid, forcedTop == nil || w.id == forcedTop {
                    topID = w.id
                    topRect = rect
                    aboveTop = allAbove.dropLast()
                    aboveTopIDs = allAboveIDs.dropLast()
                }
                continue
            }

            if mode == .window {
                if peekPending { continue } else { break }
            }

            if owner == pid {
                appWindows.append(rect)
                appWindowIDs.append(w.id)
                for i in others.indices where others[i].rect.intersects(rect) { others[i].between = true }
                if appWindows.count >= 32, !peekPending { break }
            } else {
                others.append((w.id, rect, false))
            }
        }

        guard let topID else { return nil }
        // Screens without the effect: a full screen Space (system full screen: video, players, apps)
        // or a borderless window covering the whole screen (games, players' legacy full screen).
        var fullscreen = fullscreenSpaceScreens
        for s in screens where topRect.insetBy(dx: -1, dy: -1).contains(s) && !fullscreen.contains(s) {
            fullscreen.append(s)
        }
        // Fallback when the Space type is unavailable (the active app's window only: it asks AX).
        if fullscreen.isEmpty, !Spaces.available, forcedTop == nil, isFrontWindowFullScreen(pid: pid) {
            let center = CGPoint(x: topRect.midX, y: topRect.midY)
            fullscreen = screens.filter { $0.contains(center) }
        }
        let activeScreen = Self.screen(holding: topRect, in: screens)
        let topPath = rounded(topRect, topID)
        func visiblePart(_ rect: CGRect, _ id: CGWindowID, minus occluders: [CGRect]) -> CGPath {
            let p = rounded(rect, id)
            guard !occluders.isEmpty else { return p }
            let occ = CGMutablePath()
            occ.addRects(occluders)
            return p.subtracting(occ)
        }

        // The top window's frame is part of the comparison, so a moved or resized active window updates the target
        // (the overlay doesn't need it, but the active region does).
        var signature: [CGRect] = [topRect, .null]
        // The bright windows besides the top one.
        var parts: [(id: CGWindowID, path: CGPath)] = []
        var betweenIDs: [CGWindowID] = []
        if mode == .app, !appWindows.isEmpty {
            // The app's windows are bright whole: every other window over them is between them, so bright too.
            for (id, rect) in zip(appWindowIDs, appWindows) {
                signature.append(rect)
                parts.append((id, rounded(rect, id)))
            }
            signature.append(.null)  // separator
            // Windows between the app's windows, minus the dimmed windows on top of them.
            for (i, other) in others.enumerated() where other.between {
                betweenIDs.append(other.id)
                let occ = others[..<i].filter { !$0.between && $0.rect.intersects(other.rect) }.map(\.rect)
                signature.append(other.rect)
                signature.append(contentsOf: occ)
                signature.append(.null)
                parts.append((other.id, visiblePart(other.rect, other.id, minus: occ)))
            }
        }
        let tiled = keepTiledBright ? tiledWindows(top: topID, rect: topRect, windows: windows, screens: screens) : []
        for (id, rect) in tiled {
            signature.append(rect)
            parts.append((id, rounded(rect, id)))
        }
        signature.append(.null)
        let brightIDs = (mode == .app ? appWindowIDs : []) + tiled.map(\.id) + betweenIDs

        // The overlay goes below the top window and the bright windows right behind it, down to the first dimmed one:
        // those need no holes. Only bright windows further down do, as the order of other apps' windows can't be
        // changed. orderOK: the first normal window below them is our overlay.
        var brightSet = Set(brightIDs)
        var lowestID = topID
        // Above the overlay once it's in place: whatever is above the top window, then the ones found here.
        var raised = Set(windows.prefix { $0.id != topID }.map(\.id))
        var overlayBetween = false  // the overlay is still above some of them
        var overlayPassed = false
        for w in windows.drop(while: { $0.id != topID }).dropFirst() {
            if w.owner == ownPID {
                overlayPassed = true
            } else if w.rect != nil {
                guard brightSet.contains(w.id) else { break }
                lowestID = w.id
                raised.insert(w.id)
                if overlayPassed { overlayBetween = true }
            }
        }
        let orderOK = overlayPassed && !overlayBetween
        func union(_ paths: [CGPath]) -> CGPath? {
            paths.dropFirst().reduce(paths.first) { $0?.union($1) }
        }
        let otherBright = union(parts.map(\.path))
        // Below the highlighted window too, unless it's above the lowest bright one anyway (it became one of them).
        let peekBelow = peekFound ? peekLowest.flatMap { raised.contains($0) ? nil : $0 } : nil
        if peekBelow != nil { raised.formUnion(revealedIDs) }
        let holes = union(parts.filter { !raised.contains($0.id) }.map(\.path))
        let active: CGPath = otherBright.map { topPath.union($0) } ?? topPath
        var bright = active
        if forcedTop != nil, !aboveTop.isEmpty {
            // On another display, windows reaching onto it from the active one (above its top window) are above
            // the overlay too.
            signature.append(contentsOf: aboveTop)
            signature.append(.null)
            for (id, rect) in zip(aboveTopIDs, aboveTop) {
                bright = bright.union(rounded(rect, id))
            }
        }
        var peekRegion: CGPath?
        var peekID: CGWindowID?
        if peekFound, let id = peekWindowID {
            // The effect moves below the window (its layout): it and every window above it are bright.
            signature.append(contentsOf: revealed)
            signature.append(.null)
            for part in peekParts {
                let p = visiblePart(part.rect, part.id, minus: part.occluders)
                peekRegion = peekRegion.map { $0.union(p) } ?? p
            }
            peekID = id
            for (id, rect) in zip(revealedIDs, revealed) {
                bright = bright.union(rounded(rect, id))
            }
        }
        // Windows between the top window and the overlay that aren't bright: moving the overlay below the top window
        // dims them. (Windows above the top window stay above the overlay whatever happens.)
        if peekID != nil { brightSet.formUnion(revealedIDs) }
        var dimming: CGPath?
        if above != nil {
            for w in aboveWindows.drop(while: { $0.id != topID }).dropFirst() where !brightSet.contains(w.id) {
                dimming = dimming.map { $0.union(w.path) } ?? w.path
            }
        }
        return FocusTarget(topID: topID, orderBelowID: peekBelow ?? lowestID, holes: holes,
                           otherBright: otherBright,
                           brightIDs: brightIDs,
                           fullscreenScreens: fullscreen,
                           activeScreen: activeScreen,
                           orderOK: (peekBelow != nil ? peekOrderOK : orderOK) || fullscreen.contains(where: screens.contains),
                           coveredByOverlay: peekBelow != nil ? peekCovered : overlayAbove || overlayBetween, brightRegion: bright, activeRegion: active,
                           aboveOverlay: above, dimming: dimming,
                           peekID: peekID, peekRegion: peekRegion, signature: signature)
    }

    // MARK: - Tiled windows

    /// How far tiled windows may be from each other and from the edges of the screen's usable area (macOS can leave
    /// margins around tiled windows).
    private static let tileGap: CGFloat = 20
    /// How much of the edge two neighbours have to share.
    private static let tileMinShared: CGFloat = 80
    /// Overlaps and overhangs this small (window borders) don't count.
    private static let tileSlack: CGFloat = 8

    /// The windows laid out side by side with the top window: snapped to halves, thirds or quarters of the screen,
    /// by macOS or a window manager. macOS doesn't tell, so it's judged by alignment, which windows placed by hand
    /// almost never have:
    /// - the windows don't overlap and none of them is covered by another window;
    /// - each lies within the screen's usable area (without the menu bar and the Dock) and is snapped to its edges:
    ///   in a corner, or across its whole height or width;
    /// - each touches another one of them along an edge, so they form one group with the top window.
    /// The layout doesn't have to fill the screen: three quarters with the fourth left empty count too. Windows that
    /// just happen to stand next to each other don't. The work is a few rectangle comparisons per window on the
    /// display, done only when the target is rebuilt anyway.
    ///
    /// `coverCounts` false: windows in front of the layout don't break it (for a layout that's dimmed and about to be
    /// highlighted: the overlay goes below it, so whatever covers it is bright anyway).
    private func tiledWindows(top: CGWindowID, rect topRect: CGRect, windows: [ListedWindow], screens: [CGRect],
                              coverCounts: Bool = true) -> [(id: CGWindowID, rect: CGRect)] {
        guard let display = Self.screen(holding: topRect, in: screens),
              let usable = NSScreen.screens.first(where: { $0.frame == display })?.visibleFrame else { return [] }
        let bounds = usable.insetBy(dx: -Self.tileSlack, dy: -Self.tileSlack)
        guard bounds.contains(topRect), Self.snapped(topRect, to: usable) else { return [] }
        // Windows on the display, front to back, that could be part of a layout: not overlapping a window in front
        // of them (with coverCounts false, only the candidates count, so windows hidden behind them still drop out).
        var inFront: [CGRect] = []
        var candidates: [(id: CGWindowID, rect: CGRect)] = []
        for w in windows where w.owner != ownPID {
            guard let r = w.rect, Self.screen(holding: r, in: screens) == display else { continue }
            let fits = w.id != top && bounds.contains(r) && Self.snapped(r, to: usable) && !Self.overlaps(r, topRect)
                && !inFront.contains(where: { Self.overlaps($0, r) })
            if fits { candidates.append((w.id, r)) }
            if fits || coverCounts { inFront.append(r) }
        }
        guard !candidates.isEmpty else { return [] }
        // The group around the top window: neighbours, their neighbours and so on.
        var group: [(id: CGWindowID, rect: CGRect)] = [(top, topRect)]
        while let i = candidates.firstIndex(where: { c in group.contains { Self.adjacent($0.rect, c.rect) } }) {
            group.append(candidates.remove(at: i))
        }
        return Array(group.dropFirst())
    }

    /// Snapped to the edges of the usable area the way tiling places windows: in a corner (two adjacent edges) or
    /// across it (two opposite edges).
    private static func snapped(_ r: CGRect, to usable: CGRect) -> Bool {
        let left = abs(r.minX - usable.minX) <= tileGap, right = abs(r.maxX - usable.maxX) <= tileGap
        let bottom = abs(r.minY - usable.minY) <= tileGap, top = abs(r.maxY - usable.maxY) <= tileGap
        return (left || right) && (top || bottom) || (left && right) || (top && bottom)
    }

    private static func overlaps(_ a: CGRect, _ b: CGRect) -> Bool {
        let i = a.intersection(b)
        return !i.isNull && i.width > tileSlack && i.height > tileSlack
    }

    /// Side by side or one above the other, sharing a good part of an edge.
    private static func adjacent(_ a: CGRect, _ b: CGRect) -> Bool {
        let sharedX = min(a.maxX, b.maxX) - max(a.minX, b.minX)
        let sharedY = min(a.maxY, b.maxY) - max(a.minY, b.minY)
        let sideBySide = (abs(a.maxX - b.minX) <= tileGap || abs(b.maxX - a.minX) <= tileGap) && sharedY >= tileMinShared
        let stacked = (abs(a.maxY - b.minY) <= tileGap || abs(b.maxY - a.minY) <= tileGap) && sharedX >= tileMinShared
        return sideBySide || stacked
    }
}

private let axCallback: AXObserverCallback = { _, element, notification, refcon in
    guard let refcon else { return }
    Unmanaged<FocusTracker>.fromOpaque(refcon).takeUnretainedValue()
        .handle(notification: notification as String, element: element)
}
