# <img src="Screenshots/icon.png" width="40" align="top" alt=""> rstack-monitor

Native macOS menu bar monitor for rate limits, pace, and usage across **Claude Code**, **Codex**, and **Antigravity** accounts.

Built for the `rstack` suite — zero third-party dependencies, dark dot-matrix UI, per-provider vector logos in the menu bar, window pace markers, and Developer ID–signed DMG releases.

## Install

### Download (macOS 14+, Apple Silicon)

1. Download the latest signed & notarized DMG: [**rstack-monitor.dmg**](https://github.com/iamrajjoshi/rstack-monitor/releases/latest/download/rstack-monitor.dmg)
2. Open the DMG and drag **rstack monitor.app** into **Applications**.
3. Launch **rstack monitor** and click **Add account** to connect Claude Code, Codex, or Antigravity.

### Build from source

Requires macOS 14+ and Swift 6:

```sh
git clone https://github.com/iamrajjoshi/rstack-monitor.git
cd rstack-monitor
make app
open ".build/rstack monitor.app"
```

Run the test suite:

```sh
swift test
```

## Features

- **Menu bar telemetry:** Distinct vector logos for Claude Code, Codex, and Antigravity paired with live percentages and mini fill bars.
- **Claude Code:** Multi-account OAuth login tracking 5-hour, weekly, per-model, and overage windows plus banked limit resets — with automatic fallback to Anthropic's `anthropic-ratelimit-unified-*` response headers when `/api/oauth/usage` returns 429.
- **Codex:** Multi-account OAuth login (port 1455) tracking 5-hour and weekly windows, available credit balances, usage-based Business plans (`spend_control`), and banked reset credits.
- **Antigravity:** Queries the live local Antigravity Connect-RPC (`RetrieveUserQuotaSummary`) for real `Gemini`, `Argon`, `Carbon`, `Flash`, and `Claude / GPT` quota pools. On GCP-managed Enterprise tiers without consumer caps, displays real daily/weekly prompt counts from `~/.gemini/*/brain/` and `~/.rstack/userdata/providers/antigravity/` with an optional daily budget in Settings.
- **Window pace & burn-rate:** Every timed window shows an elapsed-time tick mark on its bar, turning amber with an estimated time-to-limit tooltip when burning ahead of pace.
- **Today's token strip & plan badges:** Quiet footer readout (`Today · tok · cache %`) and per-account tier badges (`Pro`, `Team`, `Business`, `Max`, `Ultra`).

## Releases & Signing

Pushing a `v*` tag triggers [`.github/workflows/release.yml`](.github/workflows/release.yml), which tests, builds, Developer ID–signs, notarizes, staples, and publishes `rstack-monitor.dmg` to GitHub Releases.

Local targets in [`Makefile`](Makefile):
- `make app` — builds `.build/rstack monitor.app` (Developer ID–signed if present in keychain, ad-hoc otherwise).
- `make sign` — signs with hardened runtime and secure timestamp.
- `make release` — signs, notarizes, staples, and packages `.build/rstack-monitor.dmg`.

## Storage

OAuth tokens are stored in your login keychain under `com.iamrajjoshi.rstack-monitor`.

## Credits

- Originally forked from [MariuszT/headroom-ai](https://github.com/MariuszT/headroom-ai) (MIT)
- Local Antigravity transcript scanning adapted from [muradjabir/gemini_usage_menubar](https://github.com/muradjabir/gemini_usage_menubar)

## License

MIT — see [LICENSE](LICENSE).
