# Orbit

A lightweight pie menu for macOS. Press a hotkey, flick toward an app, done.

## Phase 1 (current): app switcher

- **⌥Space** opens a pie of your running apps at the mouse pointer.
- **Hold & release:** hold ⌥Space, point at an app, let go.
- **Tap & click:** tap ⌥Space, then click a slice, use ←/→ + Return, or press 1–9.
- **Close:** Esc, click outside, or ⌥Space again.
- Works over full-screen apps and on every Space; never steals focus while open.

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
- Carbon hot keys instead of an event tap, so nothing runs until you press the trigger and no Accessibility permission is needed.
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
