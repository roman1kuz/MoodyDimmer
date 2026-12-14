[English](performance.md) | [Русский](performance.ru.md) | [Español](performance.es.md)

# Performance and energy

Moody Dimmer is meant to cost close to nothing while it runs.

## What it costs

Measured on macOS 27.2 on Apple silicon:

- **Idle, with the effect on or off:** ~0 % CPU and no idle wakeups.
- **Memory:** ~15 MB after launch. After long use it can stay higher, up to about 30 MB: the memory allocator keeps
  memory the app has freed, for reuse. It isn't a leak.

Switching windows or moving the pointer costs a little while it happens, a couple of percent of one core at most even
when it never stops, and nothing once it's over. The numbers vary between Macs, macOS versions and settings, so
they're approximate.

## Why it's cheap

- No timers and no polling: the app reacts to events (app and window changes reported by macOS, mouse clicks, the
  keyboard shortcut) and does nothing in between. Bursts of events, such as dragging a window, are merged into one
  update. The one exception is a fallback: if a macOS version stops delivering WindowServer's window notifications
  (private, but present in macOS 26 and 27), the app checks the window list 5 times a second while the effect is on,
  to notice Mission Control, Show Desktop and the screenshot interface.
- Pointer moves are received only while *Shake Pointer to Toggle* or *Highlight Window Under Pointer* is on, and each
  costs a few comparisons. With both off, the app gets no pointer moves at all. With only the highlight on, the
  pointer is read 20 times a second while it moves instead of at every move (up to 120 a second), which costs less
  than half as much.
- The effect is made of static Core Animation layers that WindowServer composites. Nothing animates while idle, and
  the grain texture is generated once.

## What costs the most

Blur. WindowServer computes it on the GPU and recomputes it when the content underneath changes. Dim and grain cost
almost nothing.

## Checking it yourself

```sh
P=$(pgrep -x MoodyDimmer)
top -l 6 -s 5 -c d -pid $P -stats pid,command,cpu,idlew,power   # CPU, idle wakeups and energy, per 5 s
footprint $P | grep phys_footprint                               # memory
leaks $P | grep "leaks for"                                      # memory leaks
```

With `-c d`, `top` shows idle wakeups per sample; without it, the column is a running total since launch. Leave the
mouse alone while measuring idle: with one of the features above on, the app receives every pointer move.
