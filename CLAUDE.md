# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## What this is

**Claude Usage** is a native macOS 15+ menu bar app with a desktop mascot widget. It shows claude.ai plan usage for one or more Claude accounts: the 5-hour session, the weekly limit, the per-model weekly limits, and reset times. It's built with SwiftPM (swift-tools-version 6.0, so **Swift 6 strict concurrency**), SwiftUI and AppKit. It has no Xcode project and no third-party dependencies.

Battery and CPU cost are a core requirement. Idle should be about 0% CPU and about 20 MB RAM. Keep that in mind for any change that animates, polls or observes.

## Commands

```bash
swift build -c release                 # compile only (fastest check)
./scripts/build-app.sh                 # build + assemble + sign build/Claude Usage.app
./scripts/build-app.sh --install       # same, then replace /Applications/Claude Usage.app and relaunch it
swift scripts/make-icon.swift Resources/AppIcon.icns   # regenerate the app icon
```

There is no test target and no linter. To verify a change, build it, then install it and look at the running app.

- **Use the installed app:** run the bundle from `/Applications` rather than the bare `.build/.../ClaudeUsageWidget` binary. The bare binary uses a different `UserDefaults` domain and code signature, so it won't see the real accounts.
- **Find the mascot window:** list on-screen windows with `CGWindowListCopyWindowInfo`. The mascot panel is the layer-3 window owned by "Claude Usage".
- **Screenshot it:** `screencapture -x -o -l <windowID> out.png`.
- **Synthetic input doesn't work:** synthetic clicks and hovers don't reach the panel. To exercise UI states, add a temporary hook that checks an env var and launch with `open -n --env NAME=value "/Applications/Claude Usage.app"`. Remove the hook afterwards.
- **Keep test data out of saved state:** a hook that adds fake accounts must not let them reach `UserDefaults` (`UsageStore.persist`) or the Keychain. Afterwards, confirm only real accounts remain:
  ```bash
  defaults export com.suwansankaja.claude-usage-widget -
  ```

## Signing and permissions

`build-app.sh` signs with the first **Apple Development** identity it finds (override with `SIGN_IDENTITY`).

- **Why a stable signature matters:** with a stable designated requirement, macOS keeps Full Disk Access and Keychain "Always Allow" grants across rebuilds.
- **Ad-hoc fallback:** if no identity is found, the build is signed ad hoc, and every build looks like a new app to TCC.
- **Restart after granting:** macOS applies a new Full Disk Access grant only after the app restarts.
- **Fixed names:** the bundle ID `com.suwansankaja.claude-usage-widget` doubles as the Keychain service name. The executable inside the bundle is `Claude Usage`, while the SwiftPM product is `ClaudeUsageWidget`.

## Architecture

All sources are in `Sources/ClaudeUsageWidget/`. The app is an `LSUIElement` (accessory) app. `App.swift` declares a `MenuBarExtra` (`.window` style) and an `AppDelegate`.

- **Startup:** the delegate starts `UsageStore`, `ClaudeCodeWatcher`, `DesktopWidgetController` and `BrowserSignIn`.
- **Login item:** it registers the app as a login item once, and only when running from `/Applications`.
- **Settings window:** while it's open, the app switches to the `.regular` activation policy so it shows a Dock icon and menus. When the window closes, it switches back to `.accessory`.

### Data flow (multi-account)

- **`UsageStore`** (`@MainActor` singleton) owns `[AccountSession]` in the order they were added.
  - It forwards each session's `objectWillChange`, so views can observe the store alone.
  - **What's saved where:** account records (id, label, enabled, browserAccount, cached snapshot) are saved as JSON under the `accounts` key in UserDefaults. Each session cookie lives in the Keychain under `claude.ai-session.<accountID>`.
  - **Migration:** `migrateSingleAccount()` upgrades the pre-multi-account layout (a single Keychain item `claude.ai-session`).
  - **Adding:** `add(cookieHeader:)` fetches the account email and de-duplicates on it, so signing in again renews an existing account instead of adding a copy.
  - **Visibility:** `enabled` means the account is shown in the widget and menu bar. At least 1 and at most `CritterFormation.maxCritters` (4) accounts are visible at a time.
- **`AccountSession`** holds one account's cookie, organization (cached for an hour), snapshot, status and refresh timer.
  - **Refresh timing:** one timer per account, with tolerance, also scheduled to fire just after the session window resets. Timers pause while the Mac sleeps.
  - **Expired logins:** on `sessionExpired`, a browser-sourced login first tries `BrowserSignIn.freshSession(for:)` to reconnect. Otherwise the account stays listed in a signed-out state rather than being removed.
- **`ClaudeAPI`** calls claude.ai's **internal, unofficial** web endpoints with a `sessionKey=…; lastActiveOrg=…` cookie header. These can change without notice.
  - `api/organizations`, then `pickOrganization`, which prefers the `lastActiveOrg` cookie and then paid chat orgs.
  - `api/organizations/{id}/usage`.
  - `api/account`, for the email used as the account label.
  - `UsageParser` and `UsageFormat` in `Models.swift` turn the responses into `UsageSnapshot` and its display strings.
- **`ClaudeCodeWatcher`** watches `~/.claude.json` with a `DispatchSource` and reads `oauthAccount.emailAddress`.
  - Claude Code saves the file by replacing it, so the source is re-armed after rename or delete events.
  - The matching account (`UsageStore.isClaudeCodeAccount`) gets a coral glow and a "Claude Code" badge.

### Signing in (three paths, all ending in `UsageStore.add`)

1. **`LoginWindowController`** (the default) shows claude.ai's login page in a `WKWebView`. It captures the `sessionKey` cookie once the user is signed in.
   - **Persistent storage:** it uses a persistent, app-private `WKWebsiteDataStore(forIdentifier:)`, so the login is independent of the user's browser and Google remembers accounts.
   - **Fresh start:** it clears claude.ai's data from that store before each sign-in, so every sign-in can add a different account.
   - **Popups:** Google and Apple sign-in open as real child windows (`WKUIDelegate`), which keeps `window.opener` working.
2. **`BrowserSignIn` + `BrowserSession`** import the default browser's claude.ai login.
   - **Chromium browsers:** they copy the cookie SQLite database (plus its WAL), get the Safe Storage key from the Keychain, and decrypt with PBKDF2-SHA1 and AES-128-CBC. They strip the 32-byte host hash when the database meta version is 24 or higher.
   - **Firefox:** they read `moz_cookies`.
   - **Permissions:** this may need Full Disk Access. That's why `relaunchAndRetry` exists, with a resume flag in UserDefaults.
   - **Shared login:** the login is shared with the browser, so logging out there ends it.
3. **Pasted `sessionKey`**, from `SignInView` in the popover.

### Desktop mascot

- **`DesktopWidgetController`** owns a borderless, non-activating `WidgetPanel` (an `NSPanel`) that hosts `MascotWidgetView`.
  - **Resizing:** AppKit doesn't reliably resize the panel when SwiftUI content changes, so the controller applies `NSHostingController.preferredContentSize` itself through KVO.
  - **Anchoring:** `WidgetPanel.setFrame` keeps the mascot's top-center fixed, clamps the panel to the screen and handles edge-aligned card expansion. `isRepositioning` separates programmatic moves from user drags.
  - **Dragging:** drags use `performDrag`, which is asynchronous, so the new position is saved from `didMoveNotification` (key `mascotTopCenter`). `didDragThisPress` stops the end of a drag counting as a click.
  - **Expanding:** it's click-only, never on hover, and has two phases. `expanded` grows the window, then `cardVisible` fades the card in. Collapsing reverses the order. `WidgetState.selectedID` is the account whose card is open.
  - **Pausing:** animation pauses when the panel is occluded, the screens sleep or the session is locked.
- **`PixelMascot`** (`Views/PixelMascot.swift`) is an `NSViewRepresentable` around `MascotLayerView`.
  - **Rendering:** the critter is built from `CALayer` blocks on a fixed 64×46 pt stage (grid unit `u = 4`), scaled to fit. All motion is `CABasicAnimation`/`CAKeyframeAnimation` running in the render server.
  - **Don't use SwiftUI animation for this:** do not move the mascot animation to SwiftUI `TimelineView` or `repeatForever` animations. That approach was measured at about 5% CPU and 140 MB.
  - **Rebuilding:** `build(_:)` rebuilds the layers only when the `Configuration` (mood, grips, gaze, highlight) changes.
  - **Pause and resume:** pausing sets the layer's `speed` to 0. Resuming rejoins the live clock instead of continuing from the paused frame.
- **Formations:** `CritterFormation` places up to 4 critters and decides who holds whose hand.
  - **Layouts:** 2 stand side by side. 3 are a pair plus one critter above. 4 are two stacked pairs. Top-row labels go above the critters.
  - **Joined hands:** each partner draws its half of one shared curve. Joined critters use `aligned: true` animations, which take their phase from the clock, so hands stay joined even though the critters are separate views built at different times.
  - **Layering:** the widget draws all critters first, then all pills, so arms never cover a pill.

### Views

`Views/` contains the menu bar popover (`PopoverView`, with `AccountTabs` when there are multiple accounts), Settings (`SettingsView`, including per-account show switches and sign-out), sign-in (`SignInOptions`, shared by the popover, mascot card and Settings) and shared pieces (`Components.swift`: `Theme`, usage bars, badges, `widgetBackground`, which uses glass on macOS 26+).

`AccountUsageContent` is the usage body shared by the popover and the mascot card.

## Conventions

- **Concurrency:** all UI and state types are `@MainActor`. For NotificationCenter and Combine callbacks that arrive on the main queue, wrap the body in `MainActor.assumeIsolated`.
- **Preferences:** keys live in `enum Prefs` in `App.swift`, with defaults registered in `Prefs.registerDefaults()`.
- **Never log or print session cookies.** When inspecting the Keychain or `~/.claude.json`, print structure or field names, not values.
- **Keep the README in sync:** `README.md` describes user-facing behaviour (features, sign-in options, signing and permissions). Update it when behaviour changes.
