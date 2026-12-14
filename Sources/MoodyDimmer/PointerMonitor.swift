import AppKit

/// Pointer moves and mouse button presses, shared by the features that follow the pointer (shake to toggle,
/// highlighting the window under the pointer), so turning on both doesn't double the cost.
///
/// They come from listen-only CGEventTaps: they get them straight from WindowServer, about three times cheaper
/// than an NSEvent global monitor (no NSEvent wrapping or AppKit dispatch). A listen-only tap for mouse events
/// needs no permission. Only plain moves are reported (not drags), so moving windows or files never counts.
///
/// Nearly all the cost of following the pointer is waking up for each move, up to 120 a second on a ProMotion
/// display. Highlight Window Under Pointer needs far fewer: with `sampled` on, the first move is passed on at once
/// and the tap stops delivering moves; while the pointer keeps moving, its position is read every `sampleInterval`,
/// and once it stops (or a button goes down: a drag) the tap takes over again. Idle still costs nothing. Shake to
/// Toggle needs every move, so it turns `sampled` off.
final class PointerMonitor {
    /// Pointer position in global Quartz coordinates (origin at the top left of the main screen), and the time.
    var onMove: ((CGPoint, TimeInterval) -> Void)?
    /// Any mouse button went down.
    var onButton: (() -> Void)?
    /// The last pointer move came from a trackpad rather than a mouse (for haptic feedback).
    private(set) var lastMoveFromTrackpad = false

    /// Moves are read every `sampleInterval` rather than each one delivered (see above).
    var sampled = false {
        didSet { if !sampled { stopSampling() } }
    }
    private let sampleInterval: TimeInterval = 0.05
    private var sampleTimer: Timer?
    private var lastSample = CGPoint.zero

    /// Moves and buttons have taps of their own: while the moves tap is off for sampling, clicks still arrive.
    private var moveTap: CFMachPort?
    private var buttonTap: CFMachPort?
    private var sources: [CFRunLoopSource] = []

    var isRunning: Bool { moveTap != nil }

    func start() {
        guard moveTap == nil else { return }
        let callback: CGEventTapCallBack = { _, type, event, context in
            guard let context else { return Unmanaged.passUnretained(event) }
            let me = Unmanaged<PointerMonitor>.fromOpaque(context).takeUnretainedValue()
            switch type {
            case .mouseMoved:
                me.lastMoveFromTrackpad = Haptics.isFromTrackpad(event)
                me.onMove?(event.location, ProcessInfo.processInfo.systemUptime)
                if me.sampled { me.startSampling(from: event.location) }
            case .leftMouseDown, .rightMouseDown, .otherMouseDown:
                me.onButton?()
            case .tapDisabledByTimeout, .tapDisabledByUserInput:
                // macOS turns a tap off if it's ever too slow; turn it back on (the moves tap only if it isn't off
                // for sampling).
                if let tap = me.buttonTap { CGEvent.tapEnable(tap: tap, enable: true) }
                if let tap = me.moveTap, me.sampleTimer == nil { CGEvent.tapEnable(tap: tap, enable: true) }
            default:
                break
            }
            return Unmanaged.passUnretained(event)
        }
        func makeTap(_ events: [CGEventType]) -> CFMachPort? {
            let mask = events.reduce(CGEventMask(0)) { $0 | CGEventMask(1 << $1.rawValue) }
            guard let tap = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .tailAppendEventTap,
                                              options: .listenOnly, eventsOfInterest: mask, callback: callback,
                                              userInfo: Unmanaged.passUnretained(self).toOpaque())
            else { return nil }
            let source = CFMachPortCreateRunLoopSource(nil, tap, 0)!
            CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
            CGEvent.tapEnable(tap: tap, enable: true)
            sources.append(source)
            return tap
        }
        moveTap = makeTap([.mouseMoved])
        buttonTap = makeTap([.leftMouseDown, .rightMouseDown, .otherMouseDown])
        if moveTap == nil || buttonTap == nil {
            log.error("couldn't create the event taps for pointer moves")
            stop()
        }
    }

    func stop() {
        stopSampling()
        for tap in [moveTap, buttonTap].compactMap({ $0 }) {
            CGEvent.tapEnable(tap: tap, enable: false)
            CFMachPortInvalidate(tap)
        }
        sources.forEach { CFRunLoopRemoveSource(CFRunLoopGetMain(), $0, .commonModes) }
        sources = []
        moveTap = nil
        buttonTap = nil
    }

    // MARK: Sampling

    private func startSampling(from p: CGPoint) {
        guard sampleTimer == nil, let moveTap else { return }
        CGEvent.tapEnable(tap: moveTap, enable: false)
        lastSample = p
        let t = Timer(timeInterval: sampleInterval, repeats: true) { [weak self] _ in self?.sample() }
        t.tolerance = sampleInterval / 5
        RunLoop.main.add(t, forMode: .common)
        sampleTimer = t
    }

    private func sample() {
        // A button down: a drag, which isn't followed (as with the tap); the pointer stopped: the tap's next move
        // starts over.
        guard NSEvent.pressedMouseButtons == 0, let p = CGEvent(source: nil)?.location, p != lastSample else {
            stopSampling()
            return
        }
        lastSample = p
        onMove?(p, ProcessInfo.processInfo.systemUptime)
    }

    private func stopSampling() {
        guard let t = sampleTimer else { return }
        t.invalidate()
        sampleTimer = nil
        if let moveTap { CGEvent.tapEnable(tap: moveTap, enable: true) }
    }
}
