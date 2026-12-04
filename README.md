# rstack-monitor

macOS menu bar app for monitoring rate-limit headroom across **Claude Code**, **Codex**, and **Antigravity** accounts.

Forked from [MariuszT/headroom-ai](https://github.com/MariuszT/headroom-ai) with local Antigravity / Gemini transcript tracking adapted from [muradjabir/gemini_usage_menubar](https://github.com/muradjabir/gemini_usage_menubar).

## Supported Providers

- **Claude Code** — OAuth login; tracks 5-hour, weekly, and per-model limits plus banked limit resets.
- **Codex** — OAuth login (port 1455); tracks 5-hour and weekly limits plus banked reset credits.
- **Antigravity (Local)** — Reads local `transcript.jsonl` files from `~/.gemini/*/brain/` and `~/.rstack/userdata/providers/antigravity/*/*/brain/` using memory-mapped scanning. Tracks daily and 7-day totals plus active model tiers (Neon, Hydrogen, Carbon, Argon, Claude, Flash). No OAuth required.

## Requirements

- macOS 14 or later
- Swift 6 toolchain
- No third-party dependencies

## Build & Run

```sh
make app
open ".build/rstack monitor.app"
```

Run tests:

```sh
swift test
```

## Signing & Release

`Makefile` defaults to Developer ID signing for Team ID `UJ3CRG4CSM`.

- `make app` — builds `.build/rstack monitor.app` and signs with Developer ID if present in the keychain (falls back to ad-hoc signing otherwise).
- `make sign` — signs with hardened runtime and secure timestamp.
- `make release` — signs, notarizes, staples, and builds `.build/rstack-monitor.dmg`.

## Storage

OAuth tokens are stored in the login keychain under `com.iamrajjoshi.rstack-monitor`.

## Credits

- [MariuszT/headroom-ai](https://github.com/MariuszT/headroom-ai) — base macOS app and Claude Code / Codex clients
- [muradjabir/gemini_usage_menubar](https://github.com/muradjabir/gemini_usage_menubar) — local Antigravity / Gemini transcript tracking logic

## License

MIT — see [LICENSE](LICENSE).
