# Juice 🧃

A little juice carton in your Mac menu bar that shows how much Claude and Codex
session allowance you have left. Click it for each quota, reset time and countdown.

## The carton

The liquid level shows the **average percentage remaining across available five-hour
Claude and Codex sessions**. It is a percentage summary of separate allowances, not a
pool of transferable tokens. Weekly limits stay in the menu and do not affect the carton.

Hover for the average and each provider's contribution. With one available provider,
the tooltip says so. Missing, failed, expired or over-ten-minute-old session readings
are excluded. With no usable readings the carton shows **?**, rather than pretending
the allowance is empty or full. It updates after provider polls and checks expiry every
30 seconds without making extra API requests.

The menu-bar icon is a crisp 18-point black-and-transparent template that macOS tints
for light, dark and selected appearances. Finder gets the colourful grinning carton.

## Install

```bash
./build.sh install
```

The installer runs the complete suite, builds and signs `Juice.app`, installs it in
`/Applications`, and launches it. Command Line Tools is enough; Xcode is not required.
Previous app bundles are kept in `~/Library/Application Support/Juice/Previous Versions`.

Juice was formerly PuppyBar. The installer replaces that menu-bar app. Its hidden
bundle identifier and Keychain service retain their original values so saved connections
and app identity carry over. Credentials are never copied into files or logs.

## Connect

**Codex** uses your existing local Codex sign-in automatically.

**Claude:** run `claude setup-token`, copy the result, then click the carton →
**Reconnect Claude…** and paste it into the secure field. The token goes only into
your macOS Keychain and is sent only to `api.anthropic.com`.

## Everyday use

| Want | Do |
|---|---|
| Fresh numbers | Click the reload icon in the Juice header |
| Start automatically | Click the carton → Launch at Login |
| Read the same usage in Terminal | `/Applications/Juice.app/Contents/MacOS/Juice --dump` |
| Remove the Claude token | Reconnect Claude… → Remove Token |

Usage is consistently shown as **% used** inside the menu. The carton shows **remaining**.
Green is under 80% used, orange is 80–94%, and red is 95% or more.
Providers are polled every five minutes and when a stale menu opens. The countdown
updates without resizing the open menu.

## Development

```bash
swift run JuiceTests
./build.sh
```

`--icon <path.png> [size] [remaining|unknown]` renders the template;
`--app-icon <path.png> [size]` renders the colourful artwork. The installer includes
the full ICNS size set. See [SPEC.md](SPEC.md) for architecture and known limitations.

## Data sources

Claude usage comes from the `anthropic-ratelimit-unified-*` headers on a one-token
Haiku request. Codex usage comes from `chatgpt.com/backend-api/wham/usage` using the
existing sign-in. These undocumented endpoints may change; errors stay visible.
Each Claude poll costs about one output token, around 288 per day at five-minute polling.

MIT. Not affiliated with Anthropic or OpenAI. Endpoint approaches adapted from
[claude-monitor](https://github.com/rjwalters/claude-monitor) and
[AIQuotaBar](https://github.com/yagcioglutoprak/AIQuotaBar), both MIT.
