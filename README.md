# StandReminder

A tiny macOS menu bar app that reminds you to change position (sit ↔ stand) without notifications: the edges of your screens glow softly instead.

## Features

- Glowing screen border on all displays, click-through, never blocks your work
- Reminds every 30 min by default (configurable, 5–120 min)
- Glows a set number of times, then restarts by itself, or optionally keeps glowing until you click **Done**
- Pauses automatically when you're away from the keyboard and mouse
- Adjustable glow size and color, with live preview
- Optional open at login
- No Dock icon, no notifications, no dependencies

### Why 30 minutes?

There is no official optimum, but research points to changing posture roughly every 30 minutes:

- A randomized trial (Griffith University) found a 30 min sit : 15 min stand routine reduced lower back pain more than self-chosen timing, and was easier to stick to.
- Cornell's ergonomics guidance ("20-8-2") is built on 30-minute cycles: 20 min sitting, 8 min standing, 2 min moving.
- Moving around during breaks helps more than the exact schedule.

## Install

Requires macOS 14+ and the Xcode command line tools (`xcode-select --install`).

```sh
./build.sh
```

This builds the app, runs a small self-test, installs it to `/Applications/StandReminder.app` and starts it.

The app lives in the menu bar (standing figure icon). If the icon is hidden by a menu bar manager, open the app again from Applications to show its settings in a window.

## License

MIT, see [LICENSE](LICENSE).
