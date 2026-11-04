# Claude Usage Widget

A tiny native macOS menu bar app and desktop widget that shows your **claude.ai plan usage**: the current 5-hour session, the weekly limit, and the per-model weekly limits when your plan has them. These are the same numbers as **Settings → Usage** on claude.ai.

> Unofficial personal project. Not affiliated with or endorsed by Anthropic.

## Features

- **Menu bar meter**: two mini bars (session / week) plus the session % next to them.
- **Popover card**: plan badge, animated progress bars, reset times, and a "Heads up" pace warning when you're on track to run out before the reset.
- **Desktop widget**: a frosted-glass panel you can drag anywhere. It sits on the desktop like a native widget, or can float above other windows. Right-click for options.
- **Interactive**:
  - Hover a bar to see a live countdown ("Resets in 2h 14m").
  - Click a percentage to switch between *used* and *left*.
  - Use the refresh button to update right away.
- **Easy sign-in**: log in on claude.ai's own page in a temporary window, or paste a `sessionKey`.
- **Light on battery**:
  - Native Swift/SwiftUI (~20 MB RAM, 0% CPU when idle).
  - One small request every 5 minutes by default, on a timer with tolerance so macOS can batch wake-ups.
  - Pauses while the Mac sleeps.
  - Refreshes automatically right after your session resets.
  - The login web view is freed as soon as you're signed in.
- Launch at login, configurable refresh interval (1–30 min), light and dark mode.

## Install

Requires macOS 15+ and the Xcode command line tools (Swift 6).

```bash
git clone https://github.com/SuwanSankaja/claude-usage-widget.git
cd claude-usage-widget
./scripts/build-app.sh --install   # builds, copies to /Applications and launches
```

Without `--install`, the app is written to `build/Claude Usage.app`.

## Usage

1. Click the bars icon in the menu bar, then **Sign in to Claude**.
2. Log in with **email**. Google sign-in often refuses embedded browsers. Once you're logged in, the window closes on its own.
   - Alternative: open claude.ai in your browser. Go to DevTools → Application → Cookies, copy the `sessionKey` value, and paste it under **Use a session key instead**.
3. Turn on the desktop widget with the ⧉ button in the popover footer, or in Settings.

## How it works

| Piece | File |
| --- | --- |
| Menu bar scene and preferences | `Sources/ClaudeUsageWidget/App.swift` |
| claude.ai requests (`/api/organizations`, `/api/organizations/{id}/usage`) | `ClaudeAPI.swift` |
| Polling, sleep/wake handling, caching | `UsageStore.swift` |
| Login web view and cookie capture | `LoginWindowController.swift` |
| Desktop panel | `DesktopWidgetController.swift` |
| UI | `Views/` |

**Privacy:** the session cookie is stored only in your login Keychain and is only ever sent to `claude.ai`.

**Note:** the usage endpoint is the internal one the claude.ai web app uses. It isn't a public API, so it could change without notice.

### Keychain prompt after rebuilding

The app is ad-hoc signed. After you rebuild it, macOS may ask once whether it may read its Keychain item. Choose **Always Allow**.

## License

MIT
