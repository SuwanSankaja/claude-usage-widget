# Claude Usage Widget

A tiny native macOS menu bar app and desktop widget that shows your **claude.ai plan usage**: the current 5-hour session, the weekly limit, and the per-model weekly limits when your plan has them. These are the same numbers as **Settings → Usage** on claude.ai.

> Unofficial personal project. Not affiliated with or endorsed by Anthropic.

## Features

- **Menu bar icon**: the pixel critter plus your current session %.
- **Popover card**: plan badge, animated progress bars, reset times, and a "Heads up" pace warning when you're on track to run out before the reset.
- **Desktop mascot**: a little pixel critter that's always on screen and walks in place, blinks and looks around. Below it, a pill shows your session %.
  - **Hover** to expand the full usage card. **Click** to pin it open, and click again to collapse.
  - **Drag** it anywhere. It remembers its spot and stays put even when the card is nudged to fit on screen.
  - Its **mood follows your usage**: calm, then walking faster at 60%, sweating and turning red at 90%+, and asleep while you're signed out.
  - Right-click for options: keep above windows, animate, hide.
  - Resize it with **Settings → Display → Mascot size** (60–200%). It stays crisp at any size.
- **Starts at login** automatically once installed to `/Applications`. You can turn this off in Settings.
- **Interactive**:
  - Hover a bar to see a live countdown ("Resets in 2h 14m").
  - Click a percentage to switch between *used* and *left*.
  - Use the refresh button to update right away.
- **Easy sign-in**: log in on claude.ai's own page in a temporary window, or paste a `sessionKey`.
- **Light on battery**:
  - Native Swift/SwiftUI (~20 MB RAM, 0% CPU when idle).
  - The mascot's frames are pre-rendered once and played by Core Animation in the system render server, so the animation costs ~0% app CPU. It freezes whenever the mascot is covered, the display sleeps or the screen is locked.
  - One small request every 5 minutes by default, on a timer with tolerance so macOS can batch wake-ups.
  - Pauses while the Mac sleeps.
  - Refreshes automatically right after your session resets.
  - The login web view is freed as soon as you're signed in.
- **Settings window**: account and **Sign Out**, refresh interval (1–30 min), menu bar %, mascot options, launch at login. Open it from the gear in the menu bar popover, the mascot's right-click menu, or ⌘, while it's frontmost. While it's open, the app shows a Dock icon and its menus in the top-left menu bar; otherwise it stays in the background.

## Install

Requires macOS 15+ and the Xcode command line tools (Swift 6).

```bash
git clone https://github.com/SuwanSankaja/claude-usage-widget.git
cd claude-usage-widget
./scripts/build-app.sh --install   # builds, copies to /Applications and launches
```

Without `--install`, the app is written to `build/Claude Usage.app`.

## Usage

1. Hover the mascot, or click the menu bar icon, then click **Sign in with \<your default browser\>**.
2. The app lists every Claude account signed in across your browser profiles, with its email, plan and profile. Pick one.
   - **Use a different account…** opens claude.ai in your browser, with your saved Google and Apple accounts. Log out there and sign in with another account. The app picks up the new login automatically.
   - If no browser profile is signed in yet, claude.ai opens straight away so you can sign in.
   - A browser login is **shared** with that browser profile, so logging out of Claude there signs the app out too. If you then sign back in to the same account in the browser, the app reconnects on its own. For a login that's independent of your browser, use **Use a private sign-in window**, or a separate browser profile.
   - macOS asks once to let Claude Usage read the browser's cookie key from the Keychain. Choose **Always Allow**.
   - If macOS blocks access to the browser's data, turn on **Claude Usage** under System Settings → Privacy & Security → **Full Disk Access**. The sign-in screen has a button that opens it.
   - Only the claude.ai `sessionKey` and `lastActiveOrg` cookies are read. Supported browsers: Brave, Chrome, Edge, Arc, Vivaldi, Opera, Chromium and Firefox.
3. Alternatives:
   - **Use a private sign-in window**: claude.ai's login in a separate window with its own empty cookie store.
   - **Use a session key**: paste a `sessionKey` cookie copied from your browser's DevTools.
3. The mascot appears in the top-right corner. Hover it for your usage, and drag it wherever you like. You can hide or show it with the ⧉ button in the menu bar popover.

## How it works

| Piece | File |
| --- | --- |
| Menu bar scene and preferences | `Sources/ClaudeUsageWidget/App.swift` |
| claude.ai requests (`/api/organizations`, `/api/organizations/{id}/usage`) | `ClaudeAPI.swift` |
| Polling, sleep/wake handling, caching | `UsageStore.swift` |
| Sign in through the default browser | `BrowserSignIn.swift` |
| Reading and decrypting the browser's claude.ai cookies | `BrowserSession.swift` |
| Private login window (with Google/Apple popups) | `LoginWindowController.swift` |
| Mascot panel: hover/click expansion, dragging, pausing | `DesktopWidgetController.swift` |
| Pixel mascot frames and Core Animation loop | `Views/PixelMascot.swift` |
| UI | `Views/` |

**Privacy:** the session cookie is stored only in your login Keychain and is only ever sent to `claude.ai`.

**Note:** the usage endpoint is the internal one the claude.ai web app uses. It isn't a public API, so it could change without notice.

### Signing and permissions

`build-app.sh` signs with your **Apple Development** identity when one is installed. Xcode creates it when you sign in with an Apple ID. With a stable signature, macOS keeps Full Disk Access and Keychain **Always Allow** across rebuilds.

Without that identity, the app is ad-hoc signed, and macOS treats every rebuild as a new app. You'd need to grant the permissions again each time. You can set `SIGN_IDENTITY` to choose a different identity.

macOS only applies a new Full Disk Access grant after the app restarts. The sign-in card has a **Restart** button for this, and sign-in continues automatically afterwards.

## License

MIT
