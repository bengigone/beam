# Security Policy

## Security model

Beam is designed to run 100% locally on your Mac:

- No cloud backend, telemetry, or analytics.
- Optional Slack tokens are stored exclusively in macOS Keychain (`kSecAttrAccessibleWhenUnlockedThisDeviceOnly`).
- Prompts passed to local CLIs (`t3`, `claude`) are piped over stdin or passed with `--` option terminators rather than shell-interpolated.
- AppleScript queries are static strings without interpolating untrusted page titles or URLs.

## Reporting a vulnerability

If you discover a security issue (for example, command injection, AppleScript injection, Keychain handling flaw, or unintended clipboard/context exposure):

1. Please **do not** open a public issue with exploit details.
2. Use GitHub's **Security → Advisories → Report a vulnerability** flow on this repository (or contact the maintainer directly).
3. Include steps to reproduce and your macOS / Beam version. We'll respond as quickly as possible.
