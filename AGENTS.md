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
