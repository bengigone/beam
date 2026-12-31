# AGENTS.md — Beam Setup & Contribution Guide

This file is written so AI coding agents (T3 Code, Claude Code, Cursor, Codex, etc.) can cleanly install Beam for a user or contribute code changes with zero guesswork.

---

## Part 1: Installing Beam for a User

Follow these exact steps when a user asks you to install or set up Beam on their Mac.

### 1. Preflight checks (run in one shell command)

```bash
sw_vers -productVersion
xcode-select -p
swift --version
which t3 claude || true
ls -d /Applications/Claude.app ~/Applications/Claude.app 2>/dev/null || true
```

**Requirements:**
- **macOS 14.0+** (Sonoma or newer)
- **Xcode / Swift 6 toolchain** (`swift --version` must be 6.0+; if missing, tell the user to run `xcode-select --install` or install Xcode)
- At least one supported target installed (`t3` CLI, `claude` CLI, or `Claude.app`)

### 2. Clone, test, build, and install

Pick a clean directory (e.g. `~/beam` or `~/Desktop/Repositories/beam` if that folder exists) and run:

```bash
git clone https://github.com/bengigone/beam.git
cd beam
swift test
./scripts/install.sh
```

`scripts/install.sh`:
1. Compiles a release binary (`swift build -c release`)
2. Packages `dist/Beam.app` with `Info.plist` and ad-hoc signs it
3. Copies it to `/Applications/Beam.app`
4. Launches `/Applications/Beam.app` (menu-bar app — paper-plane icon)

### 3. Verify it is running

```bash
pgrep -fl Beam
```

Confirm a running `/Applications/Beam.app/Contents/MacOS/Beam` process.

### 4. Walk the user through one-time macOS permissions

Do **not** try to modify macOS TCC databases. Instead, open the official settings pane and walk the user through these 2–3 short steps:

```bash
open "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility"
open -R "/Applications/Beam.app"
```

Tell the user:
1. **Accessibility (10 sec):** Drag `Beam.app` from Finder into the **Accessibility** list (or click `+` → `/Applications/Beam.app`) and toggle it **ON**. *(Needed for reading Slack's active channel/DM name and highlighted text across apps. Note: because local builds are ad-hoc signed, if you rebuild Beam later you may need to toggle Accessibility off/on once.)*
2. **Chrome Gmail extras (optional, 5 sec):** In Google Chrome's menu bar, enable **View → Developer → Allow JavaScript from Apple Events** so Beam also captures Gmail's sender, thread ID, and excerpt. On first `⌥Space` in Chrome/Safari/Arc/Mail, click **Allow** on the macOS Automation prompt.
3. **Test it:** Tell the user to go to Slack or Gmail, highlight/copy a message (in Slack) or open an email (in Gmail), and press **`⌥Space`**.
   - Click a destination row to lock selection → type optional multiline instructions (`⇧↩` for new lines) → click **Beam** or press **`↩`** to send in the background (`⌘↩` to send and open).
   - Press **`⌘,`** (or click the paper-plane menu bar icon → **Settings…**) to change the global hotkey, manage project folders, or pick a default T3 Code model.

### Optional: Slack live message picker

Only offer this if the user wants Beam to fetch the last 5 messages in their active Slack channel/DM without highlighting or copying anything. **Never ask the user to paste a token into chat.** Direct them to paste it strictly into **Beam Settings (`⌘,`) → Slack** (stored in macOS Keychain).

Slack App Manifest (at `https://api.slack.com/apps` → **Create New App** → **From a manifest**):

```yaml
display_information:
  name: Beam
oauth_config:
  scopes:
    user:
      - channels:read
      - groups:read
      - im:read
      - mpim:read
      - channels:history
      - groups:history
      - im:history
      - mpim:history
      - users:read
settings:
  org_deploy_enabled: false
  socket_mode_enabled: false
  token_rotation_enabled: false
```

### Troubleshooting

- **Hotkey doesn't open Beam:** Check `pgrep -fl Beam` and look for the paper-plane icon in the menu bar. If another app (e.g. ChatGPT Desktop or Raycast) owns `⌥Space`, rebind Beam's shortcut via menu bar icon → **Settings… → General**.
- **Slack highlight / channel not detected:** Confirm `Beam` is enabled in **System Settings → Privacy & Security → Accessibility** (toggle off and back on after any local rebuild).
- **T3 Code threads not showing:** Confirm `t3` is installed (`which t3`), T3 Code is running, and the user's project folder is listed in **Beam Settings → Projects**.
- **T3 new thread complains about `modelSelection`:** Beam auto-infers provider/model from the project's most recent thread; if a project has zero threads yet, set a default model in **Beam Settings → Targets** after creating one thread in T3.

---

## Part 2: Developing & Contributing to Beam

### Repo layout

- `Package.swift` — Swift 6 package targeting macOS 14+ with zero third-party dependencies.
- `Sources/BeamCore/` — Pure testable core library:
  - `Models.swift` — Data types (`CapturedContext`, `AgentDestination`, `T3ModelSelection`, `DispatchResult`).
  - `ContextCapture.swift` — Frontmost app capture (Slack Accessibility + highlight/clipboard, Chromium/Safari AppleScript + Gmail DOM parser, Apple Mail).
  - `PromptFormatter.swift` — Formats captured context + optional user instruction into a clean prompt.
  - `TargetAdapter.swift` — Protocol for pluggable destinations (`healthCheck`, `loadDestinations`, `send`).
  - `T3CodeTarget.swift` — T3 Code CLI adapter (`t3 thread list / start / send`).
  - `ClaudeCodeTarget.swift` — Claude Code CLI adapter (`claude agents --json`, `~/.claude/projects/*.jsonl`, `claude --bg`, `claude-cli://`).
  - `ClaudeDesktopTarget.swift` — Claude Desktop deep-link adapter (`claude://claude.ai/new`, `claude://code/new`).
  - `SlackClient.swift` — Optional read-only Slack Web API client (Keychain-backed token).
  - `KeychainStore.swift`, `SettingsStore.swift`, `ProjectDiscovery.swift`, `ProcessRunner.swift`, `FuzzyMatcher.swift`.
- `Sources/Beam/` — Native AppKit + SwiftUI menu-bar app:
  - `BeamApp.swift` — Menu bar status item, app lifecycle, global hotkey wiring, clipboard freshness tracker, local keyboard monitor.
  - `FloatingPanel.swift` — Non-activating translucent `NSPanel` floating across full-screen spaces.
  - `BeamHUDView.swift` — Floating command bar UI with context header, destination picker, and multiline composer.
  - `BeamViewModel.swift` — `@MainActor @Observable` coordinator.
  - `SettingsView.swift`, `HotkeyManager.swift`, `ToastWindow.swift`.
- `Tests/BeamCoreTests/` — Swift Testing suite covering parsers, prompt formatting, fuzzy matching, and target decoders.

### Verification before opening a PR

1. Keep Swift 6 strict concurrency clean (zero warnings/errors).
2. Add unit tests under `Tests/BeamCoreTests/` for any new parser, formatter, or target adapter.
3. Run locally:
   ```bash
   swift test
   ./scripts/build-app.sh
   ```
4. Never commit real personal emails, workspace IDs, tokens, or proprietary URLs in tests or docs — use obviously synthetic placeholders (`acme.dev`, `acme.slack.com`, `C01EXAMPLE1`).
