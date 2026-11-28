# PuppyBar — project rules

Read `SPEC.md` in the repo root first. It is the single source of truth.

> One rulebook, both agents. This file is the real one; `.claude/CLAUDE.md` is a
> symlink to it, so Claude and Codex can never drift apart the way they did on
> 2026-08-10 (the scope line said "Codex" and the test count said 91, not 132).

## Build & test

```bash
swift run PuppyBarTests   # full suite — must pass before any claim of "working"
./build.sh                # test + build into ./dist
./build.sh install        # test + build + copy to /Applications + relaunch
```

There is no Xcode on this machine, only Command Line Tools. **Do not add an XCTest target**
or anything requiring `xcodebuild` — it will not build. See Decision D4 in SPEC.md.

## Verifying behaviour, not code

`--dump` prints the exact menu contents to the terminal:

```bash
/Applications/PuppyBar.app/Contents/MacOS/PuppyBar --dump
```

Use it instead of guessing. It renders from the same `MenuText` source as the real menu,
so if it is right, the menu is right. `--paw <path> [size]` writes the icon to a PNG.

## Invariants

- **One source of truth for rendered text.** Every percentage, bar, countdown and date
  string comes from `PuppyBarCore/Format.swift`; every menu line from `MenuText.swift`.
  Never format a value inline in `AppDelegate`.
- **Never return 0 for unparseable usage.** A missing or garbage value must be `nil` and
  surface as a visible message. A silent 0 renders as a reassuring "100% left" — the worst
  possible failure for this app.
- **Errors are always shown.** Every failure path puts a human-readable reason in the menu.
  No empty rows, no swallowed exceptions.
- **Quota headings and durations agree.** Both providers use Session (5h) and Weekly (7d)
  when those durations are reported. ChatGPT labels come from duration, never API slot order.
  Check the complete label in menu and tooltip; unknown periods stay explicitly unknown.
- **Secrets live in the Keychain only.** Never write a token to a file, a log, or a
  `--dump` output. `Keychain.swift` is the only place that touches them.

## Scope

Claude and ChatGPT: session (5h) + weekly (7d), when reported. That is the whole product.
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
KP and wait** — do not silently continue someone else's plan.

**While you work**, leave a trail so the next agent can pick up from any
instant. Claude Code does this automatically via hooks; **every other agent
must do it by hand**:

```bash
FR=~/"AI HQ/System/flight-recorder.py"
python3 "$FR" --session "<your-session-id>" --cwd "$PWD" --prompt "<what KP asked>"
python3 "$FR" --session "<your-session-id>" --note "Edit ok path/to/file.ts"
python3 "$FR" --session "<your-session-id>" --note "Bash FAIL npm run build"
python3 "$FR" --session "<your-session-id>" --intent "next=<the very next step>"
python3 "$FR" --session "<your-session-id>" --close   # only on a clean finish
```

Update `--intent` every ~15 meaningful actions, and always before a risky or
long-running step. A journal with no `--close` is what marks the session as
interrupted, so **never close a session you did not actually finish**.

**Durability:** the journal is ephemeral (14 days) and is for handoff only.
Anything worth keeping goes in `SPEC.md` §9 at session end — git and SPEC.md
are the permanent record, the journal is not.

<!-- END:hq-continuity -->
