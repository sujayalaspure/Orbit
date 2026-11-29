# Orbit

<p align="center">
  <img src="docs/hero.png" alt="Orbit: a pie menu of app icons around the pointer, with Mail highlighted" width="800">
</p>

A lightweight pie menu for macOS. Hold ⌥, flick toward an app, done.

**[Download the latest release](../../releases/latest)**

## Features

- **Hold ⌥ (Option) on its own for 0.6 seconds** to open a pie of your running apps at the mouse pointer.
- **Flick & release:** keep holding, point at an app (or press 1–9 / arrow keys), let go of ⌥.
- **Release anywhere else** (e.g. the centre): the pie closes without switching. Esc also closes it.
- Using ⌥ for anything else (⌥E, ⌥⌘…, ⌥-click) cancels the hold, so normal shortcuts aren't affected.
- Works over full-screen apps and on every Space; never steals focus while open.
- Apps are ordered most-recently-used first (or by launch order). Each of the first nine apps shows its number key (1–9) below it, the frontmost app has a dot above it, and ⌘H-hidden apps are dimmed.
- Smooth scale-and-fade open/close, subtle hover/switch sounds and trackpad haptics.
- Respects Reduce Motion (fade only) and Increase Contrast (solid background).
- **Launcher ring:** press **Tab** or **scroll** while the pie is open to switch between running apps and your pinned apps, folders, files and websites. Pinned apps that are running get a dot. Can be turned off in Settings.

**Settings** (menu-bar icon → Settings…, ⌘, or open the app again), in three tabs:
- Trigger key: ⌥ Option, ⌃ Control, ⌘ Command, ⇧ Shift or fn / 🌐 Globe (for fn, set System Settings → Keyboard → "Press 🌐 key to" to "Do Nothing")
- Hold duration: 0.2–1.5 s (default 0.6 s)
- Pie position: at the mouse pointer or centre of the screen
- App order: recently used first or launch order
- Show up to: limit the Running ring to the 4, 6, 8, 10 or 12 most recent apps (default: all)
- Haptic feedback and sounds on/off
- Launch at login
- Hidden apps: apps that never appear in the Running ring
- Launcher: turn the ring on/off; pin items with +, by dropping from Finder, or add a website; drag to reorder

**Permission:** the first launch asks for **Input Monitoring** (System Settings → Privacy & Security). Orbit only listens for modifier-key changes and never reads what you type.

## Performance goals

Resource use is the top priority.

| Metric (idle) | Measured |
|---|---|
| Memory footprint | ~13 MB |
| CPU | 0% |
| Idle wakeups | 0 |
| Binary size | ~290 KB |

How:
- Pure AppKit + Core Animation, with no SwiftUI runtime.
- The ⌥ trigger is a listen-only event tap on modifier changes only, so typing and mouse movement never wake Orbit. A second tap that cancels on keys and clicks is switched on only during the 0.6-second hold.
- Mouse monitors and keyboard navigation keys exist only while the pie is visible.
- One panel, created once; icon layers are pooled and reused.
- Icons rasterized once at the exact pixel size, cached per process, and pruned when apps quit.
- "Recently used" order is read from the window stack when the pie opens. Observing app-switch notifications instead would keep ~5 MB resident.
- Sounds are built-in system sounds, loaded on first use only.
- Launcher icons are rendered once when pinned and cached as PNGs in `~/Library/Application Support/Orbit`; pinned files are stored as bookmarks so they survive moves and renames.

## Build

Requires Xcode 16+ (Swift 6 toolchain), macOS 14+.

```bash
make run     # build release .app and launch it
make test    # unit tests
make release VERSION=0.2.0               # test, build, zip, tag, push, GitHub release
make release VERSION=0.2.0 NOTES=notes.md # use your own "What's new" text
make release VERSION=0.2.0 DRY_RUN=1     # build and zip only
swift scripts/make-icon.swift            # redraw Resources/AppIcon.icns
```

The app bundle is written to `build/Orbit.app`. Open `Package.swift` in Xcode to develop.

## Roadmap

1. ~~Pie overlay + app switcher~~
2. ~~Polish: animations, sounds, app order, settings~~
3. ~~Launcher ring (pinned apps, folders, files, websites)~~
4. Per-app shortcut triggers (skipped for now)
5. Music remote (skipped for now)
6. Developer ID signing, notarization, auto-updates (skipped for now)

## Install

Download `Orbit-<version>.zip` from [Releases](../../releases), unzip, and move `Orbit.app` to Applications.
The build is ad-hoc signed (not notarized), so the first time: right-click `Orbit.app` → **Open** → **Open**,
or run `xattr -dr com.apple.quarantine /Applications/Orbit.app`. Then allow **Input Monitoring** when asked.

## License

[MIT](LICENSE)
