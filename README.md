# Claude Usage Widget

A tiny native macOS menu bar app and desktop widget that shows your **claude.ai plan usage**: the current 5-hour session, the weekly limit, and the per-model weekly limits when your plan has them. These are the same numbers as **Settings → Usage** on claude.ai.

> Unofficial personal project. Not affiliated with or endorsed by Anthropic.

## Features

- **Menu bar icon**: the pixel critter plus your current session %.
- **Popover card**: plan badge, animated progress bars, reset times, and a "Heads up" pace warning when you're on track to run out before the reset.
- **Desktop mascot**: a little pixel critter that's always on screen and walks in place, blinks and looks around. Below it, a pill shows your session % with your plan underneath.
  - **Click** it to open the full usage card, and click again to close it. Hovering or dragging never opens it.
  - **Drag** it anywhere. It remembers its spot and stays put even when the card is nudged to fit on screen.
  - Its **mood follows your usage**: calm, then walking faster at 60%, sweating and turning red at 90%+, and asleep while you're signed out.
  - Right-click for options: keep above windows, animate, hide.
  - Resize it with **Settings → Display → Mascot size** (60–200%). It stays crisp at any size.
- **Multiple accounts**: add as many Claude accounts as you like (for example personal and work).
  - Each shown account gets its own critter, and they hold hands and look at each other: two side by side, three as that pair with one more just above, four as two pairs, one above the other. Click a critter to open that account's card. Click another to switch.
  - The menu bar popover has a tab for each account.
  - In **Settings → Accounts**, turn an account's switch off to hide it from the mascot and menu bar without signing it out. At least one and at most four accounts are shown at a time.
- **Claude Code account**: the critter for the account that Claude Code on this Mac is signed in with glows softly in a lighter tint of its own coral, with a matching terminal icon next to its plan. The card, popover and Settings label it **Claude Code**. The app reads `~/.claude.json` and updates within a second when you `/login` to another account.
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

1. Click the mascot, or open **Settings**, and click **Sign in to Claude**.
2. claude.ai's sign-in opens in Claude Usage's own window. Sign in with Google, Apple or **Continue with email**, which sends a code to your inbox. The window closes by itself.
   - This login belongs to Claude Usage alone. Logging in or out of Claude in your browser never affects it. It lasts until you click **Sign Out** in Claude Usage.
   - The window remembers your Google and Apple sign-ins for next time. Signing out of Claude Usage clears only its claude.ai login.
3. To track another account, open **Settings → Accounts → Add another account** and sign in again. Each sign-in starts fresh, so you can choose a different Google account or email. Signing in to an account that's already listed just renews its login.
4. Alternatives:
   - **Use your browser's login** (Brave, Chrome, Edge, Arc, Vivaldi, Opera, Chromium, Firefox). The app lists the Claude accounts signed in across your browser profiles. This login is **shared** with the browser, so logging out of Claude there signs the app out too. The app reconnects if you sign back in to the same account. It needs a one-time Keychain **Always Allow**, and may need **Full Disk Access**.
   - **Use a session key**: paste a `sessionKey` cookie, from the menu bar popover.

## How it works

| Piece | File |
| --- | --- |
| Menu bar scene and preferences | `Sources/ClaudeUsageWidget/App.swift` |
| claude.ai requests (`/api/organizations`, `/api/organizations/{id}/usage`) | `ClaudeAPI.swift` |
| Accounts list, per-account polling, sleep/wake handling | `UsageStore.swift`, `AccountSession.swift` |
| Which account Claude Code is signed in with | `ClaudeCodeWatcher.swift` |
| Sign in through the default browser | `BrowserSignIn.swift` |
| Reading and decrypting the browser's claude.ai cookies | `BrowserSession.swift` |
| Private login window (with Google/Apple popups) | `LoginWindowController.swift` |
| Mascot panel: click-to-open card, dragging, pausing | `DesktopWidgetController.swift` |
| Pixel mascot frames and Core Animation loop | `Views/PixelMascot.swift` |
| UI | `Views/` |

**Privacy:** each account's session cookie is stored only in your login Keychain and is only ever sent to `claude.ai`.

**Note:** the usage endpoint is the internal one the claude.ai web app uses. It isn't a public API, so it could change without notice.

### Signing and permissions

`build-app.sh` signs with your **Apple Development** identity when one is installed. Xcode creates it when you sign in with an Apple ID. With a stable signature, macOS keeps Full Disk Access and Keychain **Always Allow** across rebuilds.

Without that identity, the app is ad-hoc signed, and macOS treats every rebuild as a new app. You'd need to grant the permissions again each time. You can set `SIGN_IDENTITY` to choose a different identity.

macOS only applies a new Full Disk Access grant after the app restarts. The sign-in card has a **Restart** button for this, and sign-in continues automatically afterwards.

## License

MIT
