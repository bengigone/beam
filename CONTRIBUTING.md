# Contributing to Beam

Thanks for wanting to make Beam better!

## Ways to contribute

- **New agent targets** (e.g. Codex, Cursor, OpenCode, Goose, custom webhooks) — implement `TargetAdapter` in `Sources/BeamCore/`.
- **New context sources** (e.g. Superhuman, Mimestream, Linear desktop, Notion, Figma) — extend `Sources/BeamCore/ContextCapture.swift` with unit-tested parsers.
- **UX & macOS polish** — keyboard ergonomics, animations, Accessibility edge cases, Settings improvements.
- **Bug reports & ideas** — open an issue using the templates.

## Workflow

1. **Fork** the repository and create a branch from `main` (e.g. `feat/codex-target` or `fix/safari-gmail`).
2. Keep changes focused and dependency-free where possible (Beam builds with stock Swift 6 + Apple frameworks).
3. Add or update unit tests in `Tests/BeamCoreTests/`.
4. Verify locally:
   ```bash
   swift test
   ./scripts/build-app.sh
   ```
5. Open a **Pull Request** against `main`. CI runs `swift test` and a release build on macOS automatically; maintainers review and merge all PRs.

## Guidelines

- **Local-first & privacy-first:** No telemetry, no analytics, no hardcoded tokens, and never store secrets outside macOS Keychain.
- **Zero AppleScript injection:** Keep AppleScript snippets static (never interpolate untrusted text into script strings).
- **Synthetic test data only:** Never include real emails, tokens, or private workspace links in tests or examples.
