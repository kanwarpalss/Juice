# Juice — SPEC

> Single living source of truth for this project. Always current. No parallel session log.

**Last updated:** 2026-12-27

---

## 1. What it is

A native macOS menu-bar app. A small juice carton shows the average remaining
five-hour session allowance. Click it to see:

- **Claude** — session (5-hour) and weekly (7-day) windows, plus a weekly Opus cap when reported.
- **ChatGPT** — quota usage from the local Codex sign-in. The reported duration identifies each window.

Session and Weekly cards show the percentage left. Session resets use only a countdown
such as Resets in **4h 30m**. Weekly resets lead with days and hours followed by the local date and time in brackets.

## 2. Why it exists

KP runs both Claude and ChatGPT heavily and wants one glanceable answer to
"how much have I used, and when does it reset?" without opening two websites.

## 3. Architecture

```
Helper/          JuiceClaude executable for Claude Keychain reads and usage requests
Sources/
  JuiceCore/     Pure logic — no AppKit. Parsing, formatting, models, menu text.
    Models.swift      Window, ProviderState, ProviderSnapshot, Severity
    Parsing.swift     Anthropic headers + ChatGPT JSON -> Window
    Format.swift      Every percentage, bar, countdown and date string (ARCH-04)
    MenuText.swift    Every rendered line — menu and --dump share this
    SessionJuice.swift Fresh five-hour aggregation shared by icon and tooltip
  Juice/         The app.
    main.swift        Entry point + --dump / --icon / --app-icon flags
    AppDelegate.swift NSStatusItem, menu, polling, Launch at Login
    Providers.swift   AnthropicProvider, OpenAIProvider
    Keychain.swift    Juice's own Keychain drawer
    ConnectWindow.swift  Where the Claude token is pasted
    CartonIcon.swift  Template carton + colourful Finder artwork, drawn in code
    Diagnostics.swift Usage dump + exact-pixel icon export
  JuiceTests/    Test suite as a plain executable (see Decision D4)
```

**Data flow:** timer (5 min), popover-open or Reload → both providers fetch in parallel.
Each reply updates its provider rows and the carton together. Triggers during a pending
refresh use the same batch.

## 4. Data sources

### Claude
`POST https://api.anthropic.com/v1/messages` — a 1-token Haiku ping. The usage numbers
come from the **response headers**, not the body:

| Header | Meaning |
|---|---|
| `anthropic-ratelimit-unified-5h-utilization` | session % used |
| `anthropic-ratelimit-unified-5h-reset` | session reset (epoch) |
| `anthropic-ratelimit-unified-7d-utilization` | weekly % used |
| `anthropic-ratelimit-unified-7d-reset` | weekly reset (epoch) |
| `anthropic-ratelimit-unified-7d-opus-utilization` | weekly Opus cap, when present |

Auth: a token from `claude setup-token`, pasted by the user into the Connect window,
stored in the macOS Keychain under the service `Juice` / account
`anthropic-oauth-token`. The service remains unchanged through the Juice rename.

### ChatGPT
`GET https://chatgpt.com/backend-api/wham/usage` with the access token from
`~/.codex/auth.json` (or `$CODEX_HOME/auth.json`). The file is re-read on every poll so
background token refreshes by the ChatGPT/Codex app are picked up without a restart.
Returns `rate_limit.primary_window` and, when available, `secondary_window` with
`used_percent`, `limit_window_seconds`, and `reset_at`. The reported duration identifies
the window. The Codex CLI exposes a reference readout through `account/rateLimits/read`.

## 5. Decisions Log

| # | Decision | Rejected alternative | Why |
|---|---|---|---|
| D1 | Read Claude usage from rate-limit **headers** on a 1-token ping | `/api/oauth/usage` | That endpoint rate-limits so aggressively it can't be polled (anthropics/claude-code#31637). Headers come back on every response, **including 429s**, which is exactly when you most want the number. |
| D2 | Native Swift + AppKit | Python + rumps (AIQuotaBar's stack) | No Python venv to rot, no runtime deps, real `.app` for Login Items. Machine has Swift 6.1 via Command Line Tools — Xcode not required. |
| D3 | Claude token pasted by the user into a Keychain-backed window | Scraping browser cookies / Claude.app's Electron Safe Storage | Cookie scraping is fragile and invasive. Nothing on this machine exposes a reusable Claude API token — the Keychain entries hold only MCP plugin tokens. |
| D4 | Tests are a plain executable (`swift run JuiceTests`) | XCTest | XCTest ships with Xcode; this machine has Command Line Tools only. Requiring a 15 GB Xcode install to run tests is a worse trade than a 40-line harness. Exits non-zero on failure, so it still gates the build. |
| D5 | Paw drawn in code as a template image | Shipping a PNG asset | Crisp at any scale, and template mode auto-inverts for light/dark menu bars. |
| D6 | Initially treat the ChatGPT primary window as weekly | Also showing a session window | The initial implementation expected a single window. A 5-hour primary and 7-day secondary window expose the label bug corrected by D21. |
| D7 | No desktop notifications in v1 | 80%/95% alerts like AIQuotaBar | `UNUserNotificationCenter` is unreliable for an unsigned, non-notarised local build. Better to ship nothing than a half-working alert. Revisit if the app gets signed. |
| D8 | Menu bar shows the paw only — no percentage | Worst-case % beside the paw | KP tracks three windows (Claude session, Claude weekly, ChatGPT weekly) and needs all three, so he clicks regardless. One number can't represent three and just adds noise. All three now live in the hover tooltip for a no-click peek. |
| D9 | Menu items are `isEnabled = true` with `menu.autoenablesItems = false` | Disabled non-interactive items | macOS dims disabled items regardless of the foreground colour set on the attributed title, which made the CLAUDE / CHATGPT headings look greyed out. A nil action keeps them inert while the text renders at full strength. Superseded in practice by D10 for provider content — kept here as the record of the first attempt. |
| D10 | Provider sections render as a custom `NSView` (`ProviderSectionView`) set as the `NSMenuItem`'s `.view`, laid out with explicit frames | `NSMenuItem.attributedTitle` with embedded `\n` for multi-line rows | AppKit's own height calculation for multi-line attributedTitle text is unreliable — this was the actual root cause of the dropdown resizing oddly on every open and leaving blank space below Quit, not a font/colour issue. A view we size ourselves has a frame we control exactly. Real drawn progress bars (`ProgressBarView`) replaced the unicode-block bars, removing monospace-font drift as a source of uneven rows. |
| D11 | `NSApp.mainMenu` is set to a minimal Edit menu (`paste:` / `copy:` / `cut:` / `selectAll:` with nil targets) at launch, even though it's never visibly shown | Leaving `mainMenu` unset | Menu-bar-only (`.accessory`) apps have no visible menu bar, so AppKit has nowhere to register ⌘V — it silently no-ops in the Connect Claude field. Assigning `mainMenu` still works for key-equivalent routing even though it's never rendered; this is the standard fix for text editing in `LSUIElement` apps. |
| D12 | Menu-open refresh is throttled to once per 20s (`staleAfter`); background 5-minute ticks skip the rebuild entirely while the menu is open | Rebuilding on every open + every background tick, as v1 did | v1 rebuilt the menu twice per open — once instantly, once ~1s later when the async fetch completed — which is what actually produced "keeps changing size" on every single click. Now: instant paint from cache on open, re-fetch only if stale, and background ticks never resize a menu the user is currently looking at. |
| D13 | Treat every Claude utilization value from `0` through `1` as a fraction, so bare `1` means fully used | Treat bare `1` as one percent | Anthropic's live header convention uses `1` / `1.0` for an exhausted quota. Showing 1% used at a hard limit is the more harmful interpretation. Scientific notation and conflicting case-duplicate headers are rejected rather than guessed. |
| D14 | A Claude HTTP 429 renders its session as `100% used` and no separate warning row | Show the raw header value plus “Limit reached” | A 429 is definitive that the current session is exhausted; a contradictory utilization header made the menu say “99% left” and “Limit reached” simultaneously. Only the session is overridden—the weekly figure remains the value Anthropic sent. |
| D15 | Provider sections use a calm typographic hierarchy and contextual reconnect actions; menu refreshes never rebuild while open | Coloured provider branding, global Connect option, and repainting after an open-menu refresh | Larger neutral provider names anchor the menu; small muted labels and a deeper green keep normal usage quiet. Purple/blue branding competed with severity colours. A reconnect action belongs next to the affected provider. Fresh data is staged until close so the menu cannot jump while being read. |
| D16 | Every quota is shown as `% used`; all footer actions use the same foreground strength | Mixing “% left” with “% used”, or dimming only Refresh and Quit | A single direction makes all three quotas comparable at a glance. Footer actions are equally interactive, so differing text weights suggested a false disabled state. |
| D17 | Hide plan labels and animate every actionable custom row on hover | Showing a possibly stale plan name or leaving custom controls without hover feedback | The plan label misrepresented the current subscription. Custom views bypass AppKit’s standard item highlight, so each action row draws a restrained accent-tint fade on mouse enter/exit. |
| D18 | Put refresh in a fixed Juice header with its age and a reload icon; use playful provider-specific heading tints | A loose Refresh row in the footer and black provider headings | The header makes refresh discoverable without competing with settings. It invokes the existing parallel provider poll, and its refresh age tells KP when the shown values were fetched. Claude's purple and ChatGPT's teal provide lighthearted identity without changing the meaning of quota-severity colours. |
| D20 | Published to public `kanwarpalss/Juice`; `main` advanced with an ancestor-checked `git branch -f`, and `AGENTS.md` is tracked | Keeping the repo local, or advancing `main` via `git checkout main && git merge` | The repo is a personal tool with no secrets in tracked files (Keychain-only invariant verified by a pre-push scan), so public costs nothing and gives off-machine backup. `branch -f` was chosen because `main` was checked out in no worktree and the fast-forward was proven first — it advances the branch without switching KP's working directory out from under him. `AGENTS.md` is the Codex-facing twin of `.claude/CLAUDE.md`; a rule file that agents must obey belongs in the repo, not outside it (reversing the earlier "must remain outside the commit" note). |
| D19 | Show a darker-neutral elapsed-period track at the right of the reset line when the provider supplies both reset time and period length | Add a “Time X% elapsed” line, or guess a progress bar from the reset countdown alone | The track answers how much of the 5-hour or 7-day window has passed without adding vertical clutter or confusing it with quota used. It is absent rather than invented when either input is missing or invalid. |
| D21 | Name Codex quota windows by their reported duration | Use primary and secondary slot names as quota meanings | A 5-hour window and a 7-day window keep their correct labels, even if the slots swap. Unknown periods have a neutral label. |
| D22 | Show one quota bar and put the countdown beside the local reset time in parentheses | Keep the separate elapsed-period bar from D19 | The entire date, time, and remaining duration fit on one readable line. Only the countdown text updates while the menu is open. |
| D23 | Use one shared system-font scale: Juice 16pt, providers 14pt, usage 13pt, and all supporting text 12pt | Independent sizes, fractional sizes and monospaced numbers across individual views | A clear hierarchy keeps the app coherent. Usage is only slightly larger than its quota label and uses the same severity colour as its bar. The connection window shares the scale; long status messages wrap instead of clipping. |
| D24 | Rename the product, repository, executables, targets and checkout folders to Juice; retain the hidden bundle ID and Keychain service | Replacing identifiers or moving credentials as part of the visual rename | Existing connections and app identity must survive. The legacy identifiers are compatibility keys, not user-facing branding. |
| D25 | Carton fill is the equal average percentage remaining across available five-hour provider sessions | Summing percentages, including weekly limits or treating missing data as empty | Separate provider allowances are not transferable. The tooltip names each contribution and unavailable provider. Stale data over ten minutes and expired resets are unavailable. Supersedes D8's static paw. |
| D26 | Draw an 18pt black-and-clear template carton for the menu bar and a colourful ICNS mascot for Finder | A detailed colour bitmap in the menu bar | AppKit can tint template artwork for light, dark and selected states. An unknown mark distinguishes missing data from an exhausted allowance. The same vector drawing remains sharp at 1x and 2x. Supersedes D5's paw artwork. |
| D27 | Use a transient status popover and fetch on every open and on Reload | Throttle opens and stage replies until a native menu closes | The popover can display a changed quota or a connection error as soon as the provider replies. Its height follows the current rows, including changes in window count. Concurrent triggers share one request batch. Supersedes D12 and D15's refresh behavior. |
| D28 | Monitor local and other-app mouse downs while open. Show Claude first in sage and ChatGPT second in teal, with heavier rules. | Rely only on transient dismissal and use a single bright green | Accessory popovers could stay open on outside clicks. Neutral ordinary percentages and subtle tints distinguish sections while preserving orange and red warnings. |
| D29 | Use Juice throughout and handle dismissal explicitly | Keep compatibility identifiers and transient auto-close | A second carton click could close then immediately reopen the menu. The Juice identity supersedes D24 and explicit dismissal supersedes D27's transient behavior. |
| D30 | Disable login Keychain interaction during each automatic read and show blocked access in the menu | Rely on LAContext alone | The file-based Keychain still prompted with LAContext alone. Limit interactive access to explicit user actions. |
| D31 | The carton toggles on left press. Outside monitors ignore its screen frame. | Let both the monitor and button dismiss the menu | One press could close and reopen it. Test both deliveries together, including the release and a subsequent click. |
| D32 | Show remaining quota beside a solid bar with striped usage and a time-left marker | Put the reset label over the marker or compare used quota with time left | Both quantities count down in the same direction. The reset stays visible below the track. Supersedes D16’s percentage direction and D23’s quota type size. |
| D33 | Use Session, Weekly and Weekly Opus headings and countdown-only session resets | Repeat familiar durations and session clock times | Keep familiar rows compact. Actual duration still determines the window, marker and carton. Unknown periods keep their own labels. |
| D34 | Preserve the signed JuiceClaude executable on ordinary updates | Reauthorize each new app build or duplicate credentials in a file | Each Mac authorizes its own reader. Only status and usage headers return to Juice. |

## 6. Current State

Both providers use compact headings in the menu and tooltip. Session reset times
stay relative across midnight. Only the countdown duration is bold in each reset line.
Expired or missing readings remain explicit and regular weight.

Provider headings use bundled vector marks. Claude keeps the coral starburst and
ChatGPT follows the system label color. JuiceClaude handles automatic reads without prompting.
Blocked access offers Allow Claude… while missing or rejected credentials offer Reconnect Claude….

**2026-12-16:** Each quota has a separate card. The vertical line tracks the
fraction of the reported window remaining. Hover shows both values. The countdown
tick moves the line independently of polls. Missing, expired or inconsistent timing
hides it without inventing a refill.

The native click regression now waits for a visible status item and clicks the actual
carton to open, close and reopen, during and after refresh. It also checks a neighboring
menu-bar click and a second window.

**2026-12-15:** The startup and Keychain update was installed on both Macs at `1cca193`. Launch at Login reports enabled on both after
relaunch. Both providers returned matching usage on repeated silent desktop reads.
443 core checks and native checks passed on both. No logout was performed.

**2026-12-15, both Macs:** Installed the Juice-only build from `aaa471e`. Both Macs passed
443 checks and the native refresh and dismissal suite. The MacBook's Claude service was
renamed in place. Both providers returned usage there. The Mini initially had only ChatGPT connected. Both Git branches were rewritten, so use the current Git IDs.

The title uses berry and rose. Juice controls dismissal directly to prevent a second
carton click from reopening the menu. Use Juice for all branding and identifiers.

**2026-12-15 MacBook Pro:** Installed the Claude-first menu. All 443 core checks and the native refresh and dismissal checks passed. Inspected both appearance previews and installed usage rows.

**2026-12-15:** Opening Juice or clicking Reload requests fresh limits. Each result
updates the open popover, provider check time, and carton without a close and reopen.
The native refresh check exercises the actual AppKit controls with test providers.

**2026-12-13:** Both Claude and Codex are connected on the MacBook Pro. Their session
and weekly readings and displayed reset times matched independent official provider
readouts. An independent two-provider arithmetic check matched `SessionJuice`, and
measuring the generated carton's liquid at 18/36/180px matched that result. Weekly
quotas do not enter its fill. All 445 existing checks passed again; no application
code changed. Direct capture of the running menu-bar icon was unavailable through
the desktop reader, so the raster check covers the production drawing output.

**2026-12-12:** Juice is installed and running on the MacBook Pro and Mac Mini. Swift targets and executable are `Juice`,
`JuiceCore` and `JuiceTests`. The carton uses the same `SessionJuice` summary as its
tooltip and accessibility description. It refreshes after polls, every 30 seconds
while closed, and during the open-menu countdown update. It never guesses a refill.

The 16/14/13/12 system-font scale remains consistent across the menu and connection
window. All 445 core checks pass, including the deliberate failure self-test.
Native renders cover live usage rows in light/dark appearances and carton fill states
at 18px and 36px. Both machines passed all 445 tests plus installed binary, signature,
process, ICNS size, CLI error-handling and real Codex summary checks. These initial
release checks used Codex; the MacBook Claude connection was subsequently checked
on 2026-12-13. The Mini's connection state was not rechecked in that later pass.

## 7. Known Issues

| # | Issue | Severity |
|---|---|---|
| K1 | Claude's parser accepts integer percentages and fractions. Rendering usage and validating all accepted raw header formats are separate checks. Compare the rendered windows with the official Claude Usage page when checking a connection. Live session/weekly readings and reset times matched on 2026-12-13. | Medium |
| K2 | The first helper install or a changed helper can require Always Allow on each Mac. A locked Keychain or revoked token can still interrupt usage. | Low |
| K3 | Unsigned/non-notarised. First launch from `/Applications` may need right-click → Open. | Low |
| K4 | Each Claude poll costs ~1 Haiku output token. At a 5-minute interval that's ~288 tokens/day. Negligible, but it is not literally free. | Low |
| K6 | The second carton click now closes Juice in the native status-window regression. Launch at Login now reports enabled on both Macs. | Low |
| K5 | Native checks send press and release events to the actual status button and exercise the real reload control. Outside clicks in a second test window pass. Direct cross-app dismissal remains unchecked because desktop access timed out. The Connect window's paste behavior still needs a direct UI check. | Low |

## 8. Testing

`swift run JuiceTests` — 456 checks. Covers header format ambiguity (integer vs
fraction), garbage headers returning nil rather than a reassuring 0, absurd epochs,
missing reset times, null `secondary_window`, string-encoded numbers, over-100% usage,
negative usage, past reset times, clock skew, bar width invariance, a bare full-fraction
Claude value, near-full display rounding, conflicting duplicate header casing, exhausted
session display, swapped Codex slots, unknown or malformed durations, complete quota and
reset lines, local midnight, daylight saving time, and expired or missing reset times.
Session-summary checks add mixed providers, duplicate
windows/snapshots, newest-error precedence, non-finite values, stale/expired readings,
missing resets, exact five-hour duration selection, and truthful partial-data tooltips.

The suite begins with a **deliberate failing check** and aborts with exit code 2 if the
harness doesn't catch it — no green that lies. (TEST-12)

`bash Tests/refresh.sh` runs the native check in a signed-in macOS desktop session
with test providers. It exercises opening, reopening during an active request, Reload,
partial replies, errors, and a change in the number of rows while the popover stays open.

One-time native typography checks on 2026-12-11 rendered the actual menu views with
live provider data in light and dark appearances. They checked the shared font family,
heading hierarchy, complete checked/reset lines before and after a reset, and connection
validation messages. The measurement check caught the old single-line status overflow
before the status field was allowed to wrap. These checks supplement the core suite.

## 9. Handoff

Use the installed binary's `--login-status` to check registration and `--enable-login`
to request it. Check Claude from the signed-in desktop session. An SSH session can
see a locked Keychain. Choose Allow Claude… once and select Always Allow for JuiceClaude. Only use `--authorize-claude` for an explicit interactive
authorization. Never loop or export a token. The one-time transfer approval is spent.

Use `/Users/kanwar/Code/Juice` on each Mac. `main` is the release branch.
`./build.sh` tests and builds; `./build.sh install` installs and launches.
`/Applications/Juice.app/Contents/MacOS/Juice --dump` prints the same usage rows plus
the carton summary. Codex uses the local sign-in; Claude uses its local Keychain entry.

Keep the marker and remaining quota in the same direction. Check both ends of the bar and a clock tick without new usage. For menu changes run `bash Tests/refresh.sh`. Set `JUICE_PREVIEW` to an existing directory for light and dark test-data PNGs. Inspect the rows before dismissal, as
`--dump` checks provider data without exercising the visible popover. Run the complete click sequence. A close-only check missed an immediate reopen.

Latest provider check: both providers on the MacBook matched official usage readouts;
the exact average and production carton raster agreed. No account values are stored here.

## 10. Deployment

This is a native app installed independently on the MacBook Pro and Mac Mini, with
no pm2 service or web port. The Mini is reached through the existing `macmini` SSH alias.
The repository is `https://github.com/kanwarpalss/Juice`; each checkout lives at
`/Users/kanwar/Code/Juice` and each app at `/Applications/Juice.app`.

When moving an existing checkout from the old name, run `swift package clean` once:
Swift module caches embed their original absolute path. Then install from that machine's
clean `main` with `./build.sh install`. Keep the existing app in place until the build. Helper/build.sh checks the installed signature and copies the same reader when its inputs match. Run `bash Tests/helper.sh` after building to check reuse and corruption rejection. The installer runs
the full suite, assembles the complete ICNS set, signs and checks the bundle before
stopping Juice. Previous bundles are moved to
`~/Library/Application Support/Juice/Previous Versions`, then Juice is installed and opened.
The bundle ID is `com.kanwar.juice` and the Keychain service is `Juice`.
"Launch at Login" uses the new identity through `SMAppService`. Both registrations reported enabled after relaunch.

## 11. Provenance

The Claude and OpenAI marks come from [Lobe Icons](https://github.com/lobehub/lobe-icons/tree/c71762f85b4eb965f369de91a1063cd5cebbd623/packages/static-svg/icons).
The installer bundles both SVGs and the MIT notice from `Artwork/`.

Not affiliated with Anthropic or OpenAI. Uses undocumented internal endpoints that may
change without notice. Approach and endpoint knowledge adapted from the MIT-licensed
[rjwalters/claude-monitor](https://github.com/rjwalters/claude-monitor) (Anthropic
rate-limit headers, ChatGPT `wham/usage`) and
[yagcioglutoprak/AIQuotaBar](https://github.com/yagcioglutoprak/AIQuotaBar)
(80/95% severity convention, menu layout). Code here is original.
