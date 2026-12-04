# rstack-monitor

macOS menu bar app for monitoring rate-limit headroom across **Claude Code**, **Codex**, and **Antigravity** accounts.

Forked from [MariuszT/headroom-ai](https://github.com/MariuszT/headroom-ai) with Antigravity transcript tracking adapted from [muradjabir/gemini_usage_menubar](https://github.com/muradjabir/gemini_usage_menubar).

## Install

### Download (macOS 14+, Apple Silicon)

1. Download the latest signed & notarized DMG: [**rstack-monitor.dmg**](https://github.com/iamrajjoshi/rstack-monitor/releases/latest/download/rstack-monitor.dmg)
2. Open the DMG and drag **rstack monitor.app** into **Applications**.
3. Launch **rstack monitor** and click **Add account** to connect Claude Code, Codex, or Antigravity.

### Build from source

Requires macOS 14+ and Swift 6 (no third-party dependencies):

```sh
git clone https://github.com/iamrajjoshi/rstack-monitor.git
cd rstack-monitor
make app
open ".build/rstack monitor.app"
```

Run tests:

```sh
swift test
```

## Supported Providers

- **Claude Code** — OAuth login; tracks 5-hour, weekly, per-model, and overage limits (with automatic unified rate-limit header fallback when `/api/oauth/usage` returns 429) plus banked limit resets.
- **Codex** — OAuth login (port 1455); tracks 5-hour and weekly limits, usage-based Business plans, and banked reset credits.
- **Antigravity** — Reads local `transcript.jsonl` files from `~/.gemini/*/brain/` and `~/.rstack/userdata/providers/antigravity/*/*/brain/`, tracking daily and 7-day totals plus active model tiers (Neon, Hydrogen, Carbon, Argon, Claude, Flash).

## Signing & Releases

Pushing a `v*` tag triggers [`.github/workflows/release.yml`](.github/workflows/release.yml), which builds, Developer ID–signs, notarizes, staples, and publishes `rstack-monitor.dmg` to GitHub Releases.

Local signing targets in [`Makefile`](Makefile):
- `make app` — builds `.build/rstack monitor.app` (signs with Developer ID if present in keychain, ad-hoc otherwise).
- `make sign` — signs with hardened runtime and secure timestamp.
- `make release` — signs, notarizes, staples, and builds `.build/rstack-monitor.dmg`.

## Storage

OAuth tokens are stored in the login keychain under `com.iamrajjoshi.rstack-monitor`.

## Credits

- [MariuszT/headroom-ai](https://github.com/MariuszT/headroom-ai) — base macOS app and Claude Code / Codex clients
- [muradjabir/gemini_usage_menubar](https://github.com/muradjabir/gemini_usage_menubar) — Antigravity / Gemini transcript tracking logic

## License

MIT — see [LICENSE](LICENSE).
