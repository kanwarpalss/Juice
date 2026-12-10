# PuppyBar 🐾

A puppy paw in your macOS menu bar that shows your Claude and Codex usage and when each quota resets.

Example menu:

```
🐾
─────────────────────────────────────────────
PuppyBar                                    ↻
─────────────────────────────────────────────
Codex · ChatGPT plan           Checked 3:30 PM
Session (5h)                          6% used
▓░░░░░░░░░
Resets today at 8:00 PM (in 4h 30m)
─────────────────────────────────────────────
Claude                         Checked 3:30 PM
Session (5h)                       38% used
▓▓▓▓░░░░░░
Resets today at 5:12 PM (in 1h 42m)
Weekly (7d)                        79% used
▓▓▓▓▓▓▓▓░░
Resets Mon, Dec 14 at 5:30 PM (in 4d 2h)
─────────────────────────────────────────────
Launch at Login                            ✓
Quit PuppyBar
```

The paw keeps the menu bar quiet; hover it for a compact no-click summary of all current usage.

## Install

```bash
./build.sh install
```

That runs the tests, builds `PuppyBar.app`, copies it to `/Applications`, and launches it.
No Xcode needed — Command Line Tools is enough.

If macOS blocks the first launch, right-click `PuppyBar.app` → **Open** (it's an unsigned
local build).

## Connecting

**Codex usage appears automatically** when PuppyBar can use the existing Codex sign-in.

**Claude needs one step:**

```bash
claude setup-token
```

Copy the token it prints, click the paw, then choose **Reconnect Claude…** directly
inside the Claude section. Paste it and click Save.

The token goes straight into your macOS Keychain (service `PuppyBar`). It is never written
to a file, never logged, and is sent only to `api.anthropic.com`.
PuppyBar reads the saved connection automatically. The Claude section offers a **View usage**
link whenever PuppyBar cannot read the quota.

## Everyday use

| Want | Do |
|---|---|
| Fresh numbers | Click the reload icon in PuppyBar's top strip; it polls both providers |
| See it in the terminal | `/Applications/PuppyBar.app/Contents/MacOS/PuppyBar --dump` |
| Start automatically | Click the paw → Launch at Login |
| Remove the Claude token | Click the paw → Claude section → Reconnect Claude… → Remove Token |

Colours: 🟢 under 80% used · 🟡 80–94% · 🔴 95%+.

## How it gets the numbers

- **Claude** — sends a 1-token ping to `api.anthropic.com/v1/messages` and reads the
  `anthropic-ratelimit-unified-*` response headers. These come back even when you're
  rate-limited, which is exactly when the number matters most.
- **ChatGPT** — reads `chatgpt.com/backend-api/wham/usage` with your existing session.

PuppyBar polls every 5 minutes in the background and when you open a stale menu. The
countdown updates in place while you read it. New provider data appears on the next opening.

## Development

```bash
swift run PuppyBarTests   # full suite
./build.sh                # build only, into ./dist
```

See [SPEC.md](SPEC.md) for architecture, the decisions log, and known issues.

## Honest caveats

- **Not affiliated with Anthropic or OpenAI.** These are undocumented internal endpoints.
  They can change or disappear without notice, and PuppyBar will show an error when they do
  rather than pretend everything is fine.
- Each Claude poll costs about one Haiku token (~288/day). Negligible, but not zero.
- The Claude header format hasn't been verified against a live response yet — see
  Known Issues in SPEC.md.

MIT. Endpoint approach adapted from [rjwalters/claude-monitor](https://github.com/rjwalters/claude-monitor)
and [AIQuotaBar](https://github.com/yagcioglutoprak/AIQuotaBar), both MIT.
