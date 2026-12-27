# Juice — project rules

Read `SPEC.md` in the repo root first. It is the single source of truth.

> One rulebook, both agents. This file is the real one; `.claude/CLAUDE.md` is a
> symlink to it, so Claude and Codex can never drift apart the way they did on
> 2026-08-10 (the scope line said "Codex" and the test count said 91, not 132).

## Build & test

```bash
swift run JuiceTests   # full suite — must pass before any claim of "working"
./build.sh                # test + build into ./dist
./build.sh install        # test + build + copy to /Applications + relaunch
```

There is no Xcode on this machine, only Command Line Tools. **Do not add an XCTest target**
or anything requiring `xcodebuild` — it will not build. See Decision D4 in SPEC.md.

## Verifying behaviour, not code

`--dump` prints the exact menu contents to the terminal:

```bash
/Applications/Juice.app/Contents/MacOS/Juice --dump
```

Use it instead of guessing. It renders from the same `MenuText` source as the real menu,
so if it is right, the menu is right. `--icon <path> [size] [remaining|unknown]` writes a template PNG; `--app-icon <path> [size]` writes the Finder artwork.

## Invariants

- **One source of truth for rendered text.** Every percentage, bar, countdown and date
  string comes from `JuiceCore/Format.swift`; every menu line from `MenuText.swift`.
  Never format a value inline in `AppDelegate`.
- **Never return 0 for unparseable usage.** A missing or garbage value must be `nil` and
  surface as a visible message. A silent 0 renders as a reassuring "100% left" — the worst
  possible failure for this app.
- **Errors are always shown.** Every failure path puts a human-readable reason in the menu.
  No empty rows, no swallowed exceptions.
- **Secrets live in the Keychain only.** Never write a token to a file, a log, or a
  `--dump` output. `Keychain.swift` is the only place that touches them.

- **The carton is a five-hour summary.** `SessionJuice` is the only aggregation source.
  Weekly quotas never influence its fill. Unknown, expired or stale readings must not
  become a fake zero or refill. Use only Juice branding, bundle ID `com.kanwar.juice` and Keychain service `Juice`.

## Scope

Claude: session (5h) and weekly (7d). Codex on a ChatGPT plan: the reported usage windows.
Do not add providers, charts, or history without asking — see the Decisions Log.

<!-- BEGIN:hq-continuity — generated block, do not hand-edit.
     Source: AI HQ/System/project-claude-template.md
     Propagate: python3 ~/"AI HQ/System/bin/sync-project-rules" -->

## Continuity — if your session dies mid-task

KP runs several agents (Claude, Codex, ChatGPT, Grok) and **credits expire
mid-task**. This section is here because you may be an agent that never reads
KP's global rulebook — do not assume someone else is handling continuity.

**Before you start**, check whether a previous session was cut off:

```bash
python3 ~/"AI HQ/System/bin/resume"          # add --json if you parse it
```

Exit 3 means nothing to resume. Otherwise it prints what the last agent was
doing, what it had landed, what failed, and what not to redo. **Report that to
KP.** A request to continue or hand off authorizes continuing after reconciling
with git. Otherwise surface the context without taking over an unrelated task.

**While you work**, leave a trail so the next agent can pick up from any
instant. Claude Code and Codex have shared lifecycle hooks, but **check that
your journal is advancing**. Hooks must be loaded/trusted; if they are absent,
write manually using a unique session id (agent + machine + chat/date):

```bash
FR=~/"AI HQ/System/flight-recorder.py"
python3 "$FR" --session "<your-session-id>" --cwd "$PWD" --prompt "<what KP asked>"
python3 "$FR" --session "<your-session-id>" --note "Edit ok path/to/file.ts"
python3 "$FR" --session "<your-session-id>" --note "Bash FAIL npm run build"
python3 "$FR" --session "<your-session-id>" --goal "<goal>" --done "<landed>" --next "<next step>" --tests "<command/outcome or not run>" --blockers "<none or blocker>" --avoid "<do not redo>"
python3 "$FR" --session "<your-session-id>" --close   # only on a clean finish
```

Checkpoint at the first plan, each meaningful milestone, before a risky or
long-running step, at most ~40 actions, and immediately on a limit warning.
Combine it with your next work call; do not send a message just for the note.
**Never close unfinished work.** App exit is not task completion. On entry,
`resume --list`, `--session <id>`, and `--exclude-session <id>` distinguish
parallel chats. Keep separate worktrees separate; never overwrite a peer's WIP.

**Durability:** open journals survive until explicitly completed; closed
journals may age out after 14 days. Journals are for handoff only.
Anything worth keeping goes in `SPEC.md` §9 at session end — git and SPEC.md
are the permanent record, the journal is not.

<!-- END:hq-continuity -->

<!-- BEGIN:hq-screens — generated block, do not hand-edit.
     Source: AI HQ/Screens.md
     Propagate: python3 ~/"AI HQ/System/bin/sync-project-rules" -->

## Screens — read before touching anything KP looks at

Page, app window, dashboard, chart or report: these eleven rules apply. Each one
is a correction KP had to repeat in 2026. This project's own rules win if they differ.

1. **Leave me in control.** Filter, sort and search sit together on every list. Date choices include 1D and a custom range. What KP can see, he can add, edit and delete.
2. **Answer my question first, fold the rest.** The first view says in plain words what I came to find out and what I can do next. The key number comes first and on the left, its change on the right, big movers visible without a click. A new view is linked from where I'd look for it.
3. **Never bland.** A real theme, tinted cards, colour that means something, a little play.
4. **Say each thing once.** No total, label or heading repeated on the same screen.
5. **Same kind of thing, same look.** One style per control across the whole app. Reuse the existing one before making another.
6. **Hover for the value, click for the story.** Every chart point, bar and row.
7. **Numbers and labels tell the truth.** Rupees in L and Cr with Indian commas, dollars in K, no needless decimals. Label, unit and period match the data beneath them.
8. **The phone is a real screen.** At 390 px wide nothing is cut off, nothing scrolls sideways, and buttons are easy to tap.
9. **Readable at a glance.** Nothing important in grey or in tiny type.
10. **Errors are one plain line with a button that fixes it,** and they clear once it is fixed.
11. **Remember where I was.** Tab, filters, dates and scroll survive a reload and the back button.

**Big change? Rough picture first. Small tweak? Just do it.**

- **Big** means a new screen, tab or section, a redesign, or moving or replacing the main parts
  of a page. Before writing any screen code, show KP one low-fidelity picture: plain boxes, the
  real headings, his real numbers where you have them, phone and laptop side by side. Say in one
  line what question the page answers, then ask one thing: build this? His yes covers the whole build.
- **Small** means everything else: wording, colour, size, spacing, a filter or sort, one control or
  column, a bug fix, or anything he described exactly. Never stop for a picture. **If unsure, it's small.**
- He already approved a picture or plan for it, or nobody is there to answer (a scheduled run)?
  Don't ask. In a scheduled run, leave the big change unbuilt and save the picture for him.

**Before you call a screen done:** run `python3 ~/"AI HQ/System/bin/screen-check" <url>`,
fix what it finds, then open the phone and laptop pictures it saves and judge them as KP
seeing the page cold. The script sees only rules 7, 8 and 9; most corrections are about the
others. Record what you saw: `screen-check --judge <url> --question "<what he opens it to
find out?>" --answer "<what the first view tells him>" --next "<what he can do from here>"`.
If the first view doesn't answer the question, fix the screen.

<!-- END:hq-screens -->
