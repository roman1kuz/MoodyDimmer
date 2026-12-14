# Moody Dimmer

A free, open-source window dimmer for macOS. It dims and blurs inactive windows, so only the window you're working in
stands out and the rest stops pulling at your attention. If you know HazeOver or Monocle, it's the same idea.

[![Latest release](https://img.shields.io/github/v/release/roman1kuz/MoodyDimmer)](https://github.com/roman1kuz/MoodyDimmer/releases/latest)
[![macOS 26+](https://img.shields.io/badge/macOS-26%2B-blue)](#install)
[![License: GPL-3.0](https://img.shields.io/github/license/roman1kuz/MoodyDimmer)](LICENSE)

![Moody Dimmer dims and blurs inactive windows on macOS, keeping the active window bright](docs/images/screenshot.png)

**English** · [Русский](README.ru.md) · [Español](README.es.md)

_**M**y **O**ccasionally **O**dd **D**immer **Y**ields **D**arkness, **I**f **M**acOS **M**ostly **E**xecutes **R**equests._

## Features

- **Dim, blur, film grain:** use any mix, each with its own strength.
- **Keeps the right things bright:** the active window or all of its app's windows. Windows tiled next to it stay
  bright too.
- **Several displays:** each display keeps its own top window bright ([details](docs/settings.md#several-displays)).
- **A look at another window:** rest the pointer on a dimmed window for 1.5 seconds to see it without switching to it
  (optional).
- **Smooth:** flicker-free transitions when focus changes.
- **Steps aside on its own:** in full screen, Mission Control and Show Desktop, while you drag files to another app and
  while you pick what to capture in a screenshot. Screenshots, screen recordings and screen sharing come out without
  the effect.
- **Quick toggle:** ⌃⌥⌘D, or a quick shake of the pointer.
- **Light:** close to zero CPU when idle, no polling timers ([measurements](docs/performance.md)).
- **Languages:** English, Russian and Spanish.

## Install

Requires a Mac with Apple silicon and macOS 26 or later (developed and tested on macOS 27).

**Homebrew** (recommended):

```sh
brew install --cask roman1kuz/tap/moody-dimmer
```

To update:

```sh
brew update && brew upgrade moody-dimmer
```

**Or download** the DMG from [Releases](https://github.com/roman1kuz/MoodyDimmer/releases/latest) and drag the app to
Applications.

### First launch

Moody Dimmer isn't notarized by Apple (that takes a paid developer account), so macOS blocks the first launch of a
downloaded copy, and again after each update. Open *System Settings → Privacy & Security* and click *Open Anyway*.
You grant Accessibility access only once: it stays granted across updates.

## Permissions

- **Accessibility:** lets the effect follow windows within an app (dialogs, second windows, windows being moved).
  Without it, the effect only follows switches between apps. Until it's granted, the menu shows *Grant Accessibility
  Access…*.
- **Screen Recording:** not needed.

## Use

Click the icon in the menu bar for the settings. Turn the effect on or off with the switch at the top of the menu,
with ⌃⌥⌘D, or with a quick shake of the pointer. Every setting is explained in [docs/settings.md](docs/settings.md).

## Privacy

Everything stays on your Mac:

- no telemetry, no analytics;
- no network requests in the background, no automatic update checks;
- Accessibility access is used only to find the active window and where it is on screen.

The app goes online only when you choose *Check for Updates…*: it asks GitHub for the latest version number and
downloads nothing.

The blur isn't a privacy screen: with *Hide in Screenshots* on (the default), screen sharing and recordings show your
windows without the effect.

## Uninstall

1. Turn off *Launch at Login* if you turned it on, and choose *Quit* in the menu.
2. Move Moody Dimmer from Applications to the Trash. Installed with Homebrew:
   `brew uninstall --cask --zap moody-dimmer` (`--zap` also removes the settings).
3. In System Settings → Privacy & Security → Accessibility, remove Moody Dimmer from the list.

## Build from source

Needs the Xcode Command Line Tools (`xcode-select --install`). A build you make yourself opens without the warning.

```sh
git clone https://github.com/roman1kuz/MoodyDimmer.git && cd MoodyDimmer
./scripts/make-cert.sh             # once: local code signing certificate
./scripts/build-app.sh --install   # build, copy to /Applications and launch
```

The build also produces a DMG in `build/`. Details: [docs/building.md](docs/building.md).

## Documentation

- [Settings](docs/settings.md): every setting and what it does.
- [How it works](docs/how-it-works.md): the overlay, focus tracking, troubleshooting, limitations.
- [Performance and energy](docs/performance.md): what it costs and how to check it.
- [Building](docs/building.md): building, code signing, the app icon.

## Why Moody Dimmer?

It started out of curiosity and a practical need: an experiment in AI-assisted development that turned into something
I actually use, so I decided to share it.

## Feedback

Found a bug or have an idea? [Open an issue](https://github.com/roman1kuz/MoodyDimmer/issues). Moody Dimmer is a
personal project I work on in my spare time, so replies may take a while.

## License

Copyright © 2026 roman1kuz. Moody Dimmer is free software under the [GNU General Public License v3.0](LICENSE): you
may use, study, change and share it, and any version you distribute must stay open under the same license. The name
"Moody Dimmer" and the app icon aren't covered by the license, see [TRADEMARK.md](TRADEMARK.md).

Provided as is, without any warranty. It relies on undocumented macOS internals, so a future macOS update may break it
(see [limitations](docs/how-it-works.md#limitations)).

---

Built with the help of [Claude](https://claude.ai) by Anthropic.
