```text
   ██████╗ ███████╗ █████╗ ███╗   ███╗
   ██╔══██╗██╔════╝██╔══██╗████╗ ████║
   ██████╔╝█████╗  ███████║██╔████╔██║
   ██╔══██╗██╔══╝  ██╔══██║██║╚██╔╝██║
   ██████╔╝███████╗██║  ██║██║ ╚═╝ ██║
   ╚═════╝ ╚══════╝╚═╝  ╚═╝╚═╝     ╚═╝
   Beam Slack, Gmail, Mail, or web context straight to T3 Code, Claude Code, or Claude Desktop.
```

[![macOS 14+](https://img.shields.io/badge/macOS-14%2B-black?logo=apple)](https://github.com/bengigone/beam)
[![Swift 6](https://img.shields.io/badge/Swift-6-F05138?logo=swift&logoColor=white)](https://github.com/bengigone/beam)
[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](LICENSE)

Stop copying Slack links, digging for email subjects, switching windows, and hunting for the right agent thread. **Beam** is a tiny native macOS menu-bar utility that captures what you're looking at and beams it into a **new or existing AI agent** in two seconds.

```text
┌──────────────────────────────────────────────────────────────────────┐
│  [#] SLACK HIGHLIGHT · #product-eng                            [📋 ×]│
│      "Can we ship the checkout retry fix before Friday's cutover?"   │
├──────────────────────────────────────────────────────────────────────┤
│  🔍 Search active threads or start a new agent…                      │
│  [All ⌘1]  [T3 Code ⌘2]  [Claude Code ⌘3]  [Claude Desktop ⌘4]       │
├──────────────────────────────────────────────────────────────────────┤
│  START NEW                                                           │
│  ▸ [+] New T3 Agent · my-app                         New · T3   ✓   │
│    [+] New Claude Code (bg) · my-app                 New · Claude   │
│    [+] New Claude Desktop Chat                  New Chat · Claude   │
│                                                                      │
│  ACTIVE THREADS & SESSIONS                                           │
│    [⚡] Checkout retry investigation  📌       ● Running · T3        │
│    [>_] Fix webhook idempotency                   Resume · Claude   │
├──────────────────────────────────────────────────────────────────────┤
│ ┌──────────────────────────────────────────────────────────────────┐ │
│ │ Look into this thread and draft a concise status update          │ │
│ │ ──────────────────────────────────────────────────────────────── │ │
│ │ → New T3 Agent · my-app                  [Beam & Open] [✈ Beam]  │ │
│ └──────────────────────────────────────────────────────────────────┘ │
│  ↑↓ Select   ⇥ Note   ↩ Beam   ⌘↩ Beam & Open   ⇧↩ New line    ⚙ ⌘, │
└──────────────────────────────────────────────────────────────────────┘
```

---

## Install with your AI agent (fastest)

Paste this into **T3 Code**, **Claude Code**, **Cursor**, or **Codex**:

```text
Read https://github.com/bengigone/beam/blob/main/AGENTS.md, install Beam on my Mac, and walk me through the one-time macOS permissions.
```

> **Building an agent integration or installing programmatically?** See [`AGENTS.md`](AGENTS.md) for machine-readable prerequisites, commands, verification checks, and troubleshooting.

---

## Install manually (macOS 14+, Xcode / Swift 6)

```bash
git clone https://github.com/bengigone/beam.git
cd beam
./scripts/install.sh
```

That builds a release `.app` bundle, installs it to `/Applications/Beam.app`, and launches it into your menu bar (UFO icon). Press **`⌥Space`** anywhere to open Beam.

Want to test without installing to `/Applications`?

```bash
./scripts/build-app.sh
open dist/Beam.app
```

### Automatic updates

Beam checks GitHub automatically every 30 minutes (and via the UFO menu bar → **Check for Updates…**). When a new update lands on `main`, a subtle dot appears on the UFO icon — click **Update & Relaunch** in the menu bar to pull, rebuild, and restart automatically with zero terminal commands. Every merge to `main` also publishes a versioned [GitHub Release](https://github.com/bengigone/beam/releases).

---

## How it works

```text
  SOURCES (auto-captured on hotkey)               TARGETS (new or existing)
 ┌─────────────────────────────────┐             ┌─────────────────────────────┐
 │ • Slack (highlight, copied link,│             │ • T3 Code                   │
 │   recent copy, or channel/DM)   │             │   new thread OR active/     │
 │ • Gmail (Chrome/Arc/Safari/...) │ ──▶ BEAM ──▶│   pinned threads (`t3` CLI) │
 │ • Apple Mail (selected email)   │  (custom    │ • Claude Code               │
 │ • Any browser tab (title + URL) │   hotkey)   │   new bg/terminal OR resume │
 │ • Any app (highlighted text /   │             │ • Claude Desktop            │
 │   recent clipboard)             │             │   new Chat or Code session  │
 └─────────────────────────────────┘             └─────────────────────────────┘
```

### Supported targets

| Target | Start New | Add to Existing | How Beam connects |
|---|---|---|---|
| **T3 Code** | Yes (auto-inherits project's latest model, or lock one in Settings) | Yes (queues cleanly even if busy) | Official `t3` CLI (`t3 thread list / start / send`) |
| **Claude Code** | Yes (background `--bg` or interactive terminal) | Yes (`--bg --resume <session>`) | Official `claude` CLI + `~/.claude/projects` + `claude-cli://` |
| **Claude Desktop** | Yes (Chat & Code tabs prefilled) | — *(no local API yet)* | Official `claude://` deep links |

### Supported context sources

- **Gmail** *(Google Chrome, Arc, Safari, Brave, Edge, Vivaldi)* — automatically captures subject, account, and URL. Enable Chrome's *View → Developer → Allow JavaScript from Apple Events* to also pull the exact sender, Gmail thread ID, and excerpt.
- **Slack Desktop** — highlight any message or copy a message/permalink (`⌘C` or `Copy link` / `L`) and hit `⌥Space`. Beam grabs the highlight or recent copy alongside the active channel/DM name — no Slack bot or API key required.
  - *Optional power-user mode:* paste a read-only Slack User Token (`xoxp-…`) in **Settings → Slack** (stored in macOS Keychain) to pick from the last 5 messages in your active channel/DM via `⌥1`–`⌥5` with zero copying.
- **Apple Mail** — captures the selected email's subject, sender, Message-ID, and excerpt.
- **Any browser tab or app** — captures the page title + URL, highlighted text, or recent clipboard.

---

## Keyboard shortcuts

| Shortcut | Action |
|---|---|
| `⌥Space` | Toggle Beam from anywhere *(rebind anytime in Settings `⌘,`)* |
| `↑` / `↓` | Move selection while searching |
| Click a row | Lock selection & jump cursor into the instruction box |
| `Tab` | Switch between Search and Instruction composer |
| `↩` | Beam in the background (stay in Slack/Gmail) |
| `⌘↩` | Beam and jump straight to the thread / app |
| `⇧↩` | New line in the instruction box |
| `⌘1`–`⌘4` | Filter targets (`All` / `T3 Code` / `Claude Code` / `Claude Desktop`) |
| `⌥1`–`⌥5` | Quick-pick a recent Slack message *(when optional Slack token is set)* |
| `⌘,` | Open Settings |
| `Esc` | Dismiss and restore focus to your previous app |

---

## One-time macOS setup

1. **Accessibility (recommended):** Open **System Settings → Privacy & Security → Accessibility** → add `/Applications/Beam.app` and toggle it **ON**. This lets Beam read Slack's active channel/DM name and highlighted text across apps.
2. **Browser / Mail Automation:** macOS prompts you once the first time you press `⌥Space` in Chrome, Safari, Arc, or Mail — click **Allow**.
3. **Chrome Gmail extras (optional, 5 sec):** In Chrome's menu bar, turn on **View → Developer → Allow JavaScript from Apple Events** so Beam also captures Gmail's exact sender, thread ID, and snippet.
4. **Slack live message picker (optional):** Skip this if highlight/copy is all you need. If you want a live last-5-messages picker inside Slack, create a personal Slack app at [api.slack.com/apps](https://api.slack.com/apps) → **From a manifest** using the manifest in [`AGENTS.md`](AGENTS.md#optional-slack-live-message-picker), install it to your workspace, and paste the `xoxp-…` token into **Beam Settings → Slack** (stored in macOS Keychain).

---

## Privacy & local-first design

- **100% local:** Zero telemetry, zero analytics, zero cloud relay. Beam talks only to local CLIs (`t3`, `claude`), local deep links (`claude://`, `claude-cli://`), and macOS APIs.
- **Keychain-only secrets:** The optional Slack token is stored strictly in macOS Keychain (`kSecAttrAccessibleWhenUnlockedThisDeviceOnly`), never in plaintext config files.

---

## Contributing & roadmap

PRs and ideas are welcome! Adding a new target (Codex, Cursor, OpenCode, Goose, custom webhook) just means conforming to `TargetAdapter` in [`Sources/BeamCore/TargetAdapter.swift`](Sources/BeamCore/TargetAdapter.swift).

See [`CONTRIBUTING.md`](CONTRIBUTING.md) to get started, or open an issue to suggest a source/target.

## License

[MIT](LICENSE)
