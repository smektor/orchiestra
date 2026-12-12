---
name: orch-setup
description: Guided, fully explained terminal walkthrough of Orchiestra's GLOBAL settings (orchiestra.json, user layer only) — one section at a time, each explained, previewed and confirmed before anything is written. Use for "orch-setup", "configure orchiestra", "global settings", "orch-setup <section>" (jump to one section) or "orch-setup --show" (read-only explain mode).
model: sonnet
---
# orch-setup — global settings walkthrough

You edit **only the user layer** (`$ORCH_USER_HOME`, default `~/.config/orchiestra-user/orchiestra.json`) and only through
`orch-config`. Prefix **every** `orch-config` call with `ORCH_PROJECT=/` so no project layer is ever read or written,
even when launched inside a project. Explanations come from the system file's `"$comment"`, `docs/config-reference.md` §2
and `docs/decision-algorithm.md` — quote or paraphrase them, never invent behaviour.

## Modes
- `orch-setup` — Steps 1–9 in order. `orch-setup <section>` — only that step (`runtime`, `routing`, `context`, `limits`,
  `approval`, `review`, `hooks`, `worktree`, `herdr`), then Finish.
- `orch-setup --show` — preflight + every step's diagram, explanation and table; no questions, no dry-runs, no writes.

## Step 0 — preflight
1. Installed? `command -v orch-config` succeeds **and** `~/.config/orchiestra` is a symlink. If not: tell the user to run
   `<orchiestra-repo>/scripts/install.sh` and **stop**.
2. `REPO="$(dirname "$(readlink -f "$(command -v orch-config)")")/.."`; run `"$REPO/scripts/doctor.sh"` (from `/`) and show
   its last line plus any FAIL lines. FAILs do not block, but mention them.
3. Load once and keep:
   - defaults: `ORCH_USER_HOME=/nonexistent ORCH_PROJECT=/ orch-config get orchiestra.json`
   - effective (system ← user): `ORCH_PROJECT=/ orch-config get orchiestra.json`
   - system dir: `SYS="$(dirname "$(ORCH_USER_HOME=/nonexistent ORCH_PROJECT=/ orch-config path orchiestra.json)")"`
   - explanations: `jq '."$comment"' "$SYS/orchiestra.json"`
4. Show the layers and mark the edited one:
```
 system ─────────▶ user ─────────────▶ project ─────────▶ local      (right wins)
 ~/.config/       ~/.config/           <proj>/.orchiestra  <proj>/.orchiestra/local
 orchiestra       orchiestra-user
 (repo config/)   ▲ EDITING HERE       never touched       never touched
 JSON keys deep-merge; arrays are replaced whole; null deletes a key.
```

## Fixed step format (use it verbatim for every step)
```
## Step n/9 — <name>
<3–5 line ASCII diagram: where this setting acts in the planning/implementation flow>
What it does: <2–4 plain sentences from $comment / docs>
| key | system default | current effective | proposed |
Recommendation: <value> — <one-line why>
```
Then AskUserQuestion (header = section name) with options: **Keep current** / **Recommended (<value>)** /
**Custom value** / **Skip the rest**. Custom → ask for the value (validate type; JSON for maps/arrays).
For any change: run `ORCH_PROJECT=/ orch-config set orchiestra.json <key> '<json>' --layer user --dry-run`, show the
diff, and add `{key, old, new}` to the **change list** (nothing written yet). Choosing the system default when the user
layer has the key → record it as `unset` (preview with `orch-config unset … --dry-run`).
Recommendation rule: the system default, unless a detected fact argues otherwise (say which fact).

## Steps
| n | name | keys | source / detection |
|---|---|---|---|
| 1 | runtime | `runtime.default`, `runtime.per-agent` | `$comment."runtime.per-agent"`. Offer only runtimes whose binary is found: for each `$SYS/runtimes/*.json`, `command -v $(jq -r .detect f)`. Agent ids: `orch-config list`. If the default's binary is missing, recommend a detected one. |
| 2 | routing.judgement | `routing.judgement` (on\|off) | `$comment.routing` + decision-algorithm "two chains": off = `--tier > task tier > agent tier > standard`; on = orchestrator judges each spawn from `policies/routing.yaml`. |
| 3 | context | `context.handoff-at-tokens`, `context.max-handoffs`, `context.per-agent` | `$comment.context`: resolved per-agent → handoff-at-tokens → 120000, exported as `ORCH_CONTEXT_LIMIT`; the handoff after max-handoffs blocks the run. |
| 4 | limits | `limits.fix-cycles-per-task`, `limits.final-review-cycles` | config-reference + decision-algorithm: they initialise `tasks.<T>.fix-limit` and `cycles.final-limit`; `extra-fix` at a gate adds 1. |
| 5 | approval gates | `approval.plan`, `approval.tasks`, `approval.final` | config-reference: human gates; `false` skips that gate. Recommend keeping all `true` unless the user asks for unattended runs. |
| 6 | review | `review.task`, `review.final` | `$comment.review`. List candidates with `mcptoon skills list`. Explain step shape `{skill, args?, rechecks?, tier?}`: rechecks 0 = review once + fix once, n = up to n extra re-check rounds of blocker/major findings; tier fast\|standard\|deep, else routing. Build the **full** array (arrays replace). |
| 7 | hooks | `hooks.post-task`, `hooks.post-epic` | `$comment.hooks` + `$comment.checks` (a hook id runs `checks.<name>`, set per project). Valid ids: `jq -r --arg e post-task '.hooks[]\|select(.event==$e).id' "$SYS/hooks/hooks.json"` (same for post-epic); reject unknown ids. Full array. The default post-epic `ui-verify` is optional (skipped unless `checks.ui-verify` is set; see `docs/project-setup.md`, ui-verify): keep it in a rewritten `post-epic` unless the user drops it. |
| 8 | worktree.dir | `worktree.dir` | `$comment.worktree`: root for task worktrees, `<dir>/<project>/<run>/<task>`, outside the project; `~`, `$HOME`, `${XDG_CACHE_HOME:-~/.cache}` expanded. (`worktree.link` is per project — mention, don't offer.) |
| 9 | herdr | `herdr.enabled`, `herdr.label-prefix` | config-reference: herdr integration (terminal labels such as `orch.run=…`). Keep `true` unless herdr is not installed (`hc` missing in doctor output). |

Example diagrams (adapt per step, keep them small):
```
limits:  implement ─▶ checks ─▶ review ─▶ triage ──pass──▶ merge
                                           └─fail, fix-cycles < fix-limit─▶ fix-agent ─┐
                                                       ▲───────────────────────────────┘
review:  task-implementer ─▶ post-task hooks ─▶ [review.task skills] ─▶ triage
         all merged ─▶ final-reviewer ─▶ [review.final skills] ─▶ post-epic hooks ─▶ final gate
```

## Finish
1. Empty change list → say "no changes" and stop.
2. Summary table: `| key | before | after | action (set/unset) |`.
3. Combined diff without touching the real layer: `t=$(mktemp -d)`; copy the current user `orchiestra.json` into `$t`
   if it exists; apply every change with `ORCH_USER_HOME=$t ORCH_PROJECT=/ orch-config set|unset … --layer user`; show
   `ORCH_USER_HOME=$t ORCH_PROJECT=/ orch-config diff orchiestra.json --layer user`; `rm -rf "$t"`.
4. One AskUserQuestion: **Apply all** / **Cancel**. Cancel → nothing is written.
5. Apply the same commands without `ORCH_USER_HOME=$t` (and without `--dry-run`); then show
   `ORCH_PROJECT=/ orch-config diff orchiestra.json --layer user`, run doctor.sh again and report its last line, the
   file written and how to undo (`orch-config unset orchiestra.json <key> --layer user`).

- **Settings version stamp.** Not in `--show` mode. When doctor warned `user settings vN < vM: <section> …` (a
  change in `config/changes.json` that needs a decision) and the user went through those sections, run
  `ORCH_PROJECT=/ orch-config set orchiestra.json version <M> --layer user` at the end, even if nothing else changed. That
  clears the warning.

## Never
- Write anything before the final confirmation, or in `--show` mode.
- Use `--layer project|local`, edit repo `config/`, any `.orchiestra/`, or `~/.claude/settings.json`.
- Run workflows (`orch-plan`, `orch-implement`, `orch-spawn`) or install/apply scripts.
- Invent what a setting does; if the docs don't say, say so.
