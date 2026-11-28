# Orbit

A lightweight pie menu for macOS. Press a hotkey, flick toward an app, done.

## Phase 1 (current): app switcher

- **Hold ⌥ (Option) on its own for 0.6 seconds** to open a pie of your running apps at the mouse pointer.
- **Flick & release:** keep holding, point at an app, let go of ⌥.
- **Release anywhere else** (e.g. the centre): the pie closes without switching. Esc or a click outside also closes it.
- **Close:** Esc or click outside.
- Using ⌥ for anything else (⌥E, ⌥⌘…, ⌥-click) cancels the hold, so normal shortcuts aren't affected.
- Works over full-screen apps and on every Space; never steals focus while open.

**Settings** (menu-bar icon → Settings…, ⌘, or open the app again):
- Trigger key: ⌥ Option, ⌃ Control, ⌘ Command or ⇧ Shift
- Hold duration: 0.2–1.5 s (default 0.6 s)
- Pie position: at the mouse pointer or centre of the screen
- Haptic feedback on/off
- Launch at login
- Hidden apps: apps that never appear in the pie

**Permission:** the first launch asks for **Input Monitoring** (System Settings → Privacy & Security). Orbit only listens for modifier-key changes and never reads what you type.

## Performance goals

Resource use is the top priority.

| Metric (idle) | Measured |
|---|---|
| Memory footprint | ~13 MB |
| CPU | 0% |
| Idle wakeups | 0 |
| Binary size | ~96 KB |

How:
- Pure AppKit + Core Animation, with no SwiftUI runtime.
- The ⌥ trigger is a listen-only event tap on modifier changes only, so typing and mouse movement never wake Orbit. A second tap that cancels on keys and clicks is switched on only during the 0.6-second hold.
- Mouse monitors and keyboard navigation keys exist only while the pie is visible.
- One panel, created once; icon layers are pooled and reused.
- Icons rasterized once at the exact pixel size, cached per process, and pruned when apps quit.

## Build

Requires Xcode 16+ (Swift 6 toolchain), macOS 14+.

```bash
make run     # build release .app and launch it
make test    # unit tests
```

The app bundle is written to `build/Orbit.app`. Open `Package.swift` in Xcode to develop.

## Roadmap

1. ~~Pie overlay + app switcher~~
2. Polish: sounds, settings for position and modes
3. Launcher ring (pinned apps, folders, files)
4. Per-app shortcut triggers (+ preset import/export)
5. Music remote (Apple Music, Spotify)
6. Settings, launch at login, signing and notarization
