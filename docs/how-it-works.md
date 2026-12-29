[English](how-it-works.md) | [Русский](how-it-works.ru.md) | [Español](how-it-works.es.md)

# How it works

## The overlay

- Each screen gets one transparent overlay window that lets clicks through. It's placed directly below the window
  that stays bright (`NSWindow.order(.below, relativeTo:)`), so everything above it is bright and everything below
  it gets the effect.
- With several displays each one has its own bright window: the active window on its display, and on every other
  display the top window mostly on it. Each overlay goes below its own display's window, and the window list is read
  once for all of them.
- In *All App Windows* mode the app's other windows stay bright too, and so does another app's window lying over one of
  them (between the app's windows), so it doesn't sit like a dark patch on them. The overlay goes below the lowest of
  the bright windows that follow each other. Windows tiled with the active one are handled the same way.
- A hole in the overlay (a `CAShapeLayer` mask) is cut only for a bright window with a dimmed one above it, for example
  when another app's window stands aside without covering it: macOS doesn't let an app reorder other apps' windows
  without raising them. Holes follow the real corner radius of each window (SkyLight, `SLSWindowIteratorGetCornerRadii`).
- On a focus change the overlay isn't swapped or faded as a whole: only its mask animates, in the areas of the
  windows that brighten or dim. The rest of the screen keeps exactly the same dimming and blur throughout.
- Before the overlay is moved below a window, the app checks that the window is still on screen. Ordering below a
  window that's gone would put the overlay below every window.
- *Highlight Window Under Pointer* moves the overlay below the window under the pointer, so it and every window above
  it are bright; the reveal and the return use the same mask animation as a focus change. The 1.5 seconds count while
  the pointer stays over windows of the same app, since many apps draw one window as several. Once the effect is
  lowered, moving to another window applies after 0.3 s, so passing over gaps and background windows on the way
  doesn't count. When finding the window under the pointer, floating windows of other apps on other levels (such as a
  notch utility's mostly transparent panel) are ignored; only macOS's own UI, like the Dock and the menu bar, blocks
  it. The pointer is checked against the bright area and a cached list of window frames; the window list itself is
  read only when the pointer enters a dimmed area, a few times a second at most while it moves there, and when a delay
  ends.

## Tracking focus

- Everything is event-driven: `NSWorkspace` notifications, an `AXObserver` on the active app, and WindowServer's
  window notifications. No polling timers (only as a fallback if those notifications are missing). What it costs:
  [performance.md](performance.md).
- A window being closed is noticed through Accessibility right away, so the effect moves on during the window's
  close animation rather than after it.
- When the active app has no windows, the top window on screen stays bright; when a just-launched app shows its first
  window before it answers Accessibility, WindowServer's window events pick it up.

## Where the effect steps aside

- Full screen Spaces (video, players, apps in full screen): the overlay uses the `.fullScreenNone` collection
  behavior, so WindowServer itself keeps it out of full screen Spaces, even during the transition animation. On a
  Space change the app also checks each display's Space type once, so it doesn't reorder the overlay there. This uses
  private SkyLight functions loaded with `dlsym`, with an `AXFullScreen` fallback. Borderless windows covering the
  whole display (games) are detected by their size.
- Mission Control, App Exposé and Show Desktop: detected from the WindowManager window shown over the screen in these
  modes (see [macOS internals](#macos-internals-it-relies-on)).
- Dragging: when a drag leaves the source app's windows (*Hide While Dragging*).
- Screenshots (*Hide in Screenshots*): the overlay windows have `sharingType = .none`, so WindowServer leaves them out
  of captured images while they stay on screen. While the screenshot interface is up (⌘⇧4, ⌘⇧5), the `screencapture`
  process shows a `touchshield` window (layer 1498) over the screen, and the effect steps aside while it's there (see
  [macOS internals](#macos-internals-it-relies-on)). A display that a program streams to another device gets its picture through
  capture too, so its overlay stays capturable: such a display has no graphics output of its own, which is how it's
  told apart (`Displays.swift`: macOS names the graphics output each display is attached to, see
  [macOS internals](#macos-internals-it-relies-on)).

## Effects

- Blur is an `NSVisualEffectView`; its radius is set on the internal `CABackdropLayer`, and the material's tint and
  saturation boost are turned off, so the blur is neutral. It's fully hidden when unused.
- Dim is a black layer; grain is a noise tile generated once and tiled.

## Haptic feedback

The taps drive the trackpad's Force Touch actuator directly, through private MultitouchSupport functions loaded
with `dlsym` (the way HapticKey does): unlike `NSHapticFeedbackManager`, they can vary in strength and work while
the system haptic feedback is off. The actuator is opened on the first tap and closed after 3 seconds without
taps. If the functions are ever missing, the app falls back to `NSHapticFeedbackManager`. Whether input comes from
a trackpad is read from the event itself (its touch subtype; for scrolling, its gesture phase).

## macOS internals it relies on

macOS has no public API for several things the app needs, so it uses private functions and observed behavior. Each
is loaded with `dlsym` or checked defensively: if a future macOS changes it, the app keeps working with a fallback.

- **WindowServer's window events** (SkyLight `SLSRegisterNotifyProc`): `1325` when a window becomes visible and
  `1326` when it's destroyed, with the window number; `1327` / `1328` when a process opens or closes its WindowServer
  connection. The numbers were found by registering for every event type and watching what each action posts;
  WindowServer is silent at idle. They notice windows of apps that aren't observed through Accessibility (the top
  window when no app is active, other displays), Mission Control and the screenshot interface. Without them the app
  checks the on-screen window numbers 5 times a second instead.
- **Mission Control, App Exposé and Show Desktop**: macOS 27 posts nothing for them (the Dock's Exposé notifications
  no longer arrive, and WindowManager, which draws these modes now, rejects Accessibility notifications). What can be
  seen is a WindowManager window over the whole screen: `ExposeShieldWindow` (layer 19) or `ShowDesktopOverlay`
  (layer 18), matched by owner, layer and size, since other apps' window titles need Screen Recording access.
- **The screenshot interface** (⌘⇧4, ⌘⇧5): a `touchshield` window of the `screencapture` process (layer 1498). It
  shows without a `1325`, but `screencapture` connects to WindowServer right before (`1327`), so the window list is
  checked then.
- **The Space type of each display** (`CGSCopyManagedDisplaySpaces`), for full screen Spaces, with an `AXFullScreen`
  check as the fallback.
- **The window number of an Accessibility element** (`_AXUIElementGetWindow`).
- **The graphics output of each display** (CoreDisplay `CoreDisplay_DisplayCreateInfoDictionary`, its
  `IODisplayLocation`), to keep the overlay capturable on displays that a program streams to another device: they
  have none. The fallback compares vendor numbers with the displays on IOKit's framebuffers, which a virtual display
  carrying a real monitor's vendor number gets past.
- **The blur radius**, set on the internal `CABackdropLayer` of `NSVisualEffectView`; the fallback sets blur strength
  through opacity.
- **The trackpad's actuator** (MultitouchSupport), for haptic feedback; the fallback is `NSHapticFeedbackManager`.

## Troubleshooting

If the effect sometimes doesn't work, check the log:

```sh
log stream --debug --style compact --predicate 'subsystem == "io.github.roman1kuz.moodydimmer"'
```

The line `accessibility not trusted` means Accessibility access was reset (usually after a rebuild without the
signing certificate, see [building.md](building.md)).

## Limitations

- If macOS doesn't tell the corner radius of a window, its hole uses a typical one
  (`FocusTracker.defaultCornerRadius`).
- The blur radius is set through the internal `CABackdropLayer` of `NSVisualEffectView` (the `gaussianBlur` filter).
  This structure is undocumented. If a future macOS changes it, the app falls back on its own to setting blur
  strength through layer opacity.
- In *Active Window Only* mode, floating panels and menus on non-standard window levels may end up under the effect.
- Running alongside Monocle or HazeOver conflicts: both apps place their overlays under the same window.
- *All App Windows* keeps up to 33 windows of the active app bright (the top one and 32 more below it): further down,
  a visible part of a window may stay dimmed. The limit keeps the mask cheap to build.
