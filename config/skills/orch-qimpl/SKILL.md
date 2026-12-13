---
name: orch-qimpl
description: Start or resume an Orchiestra quick run — one small request or markdown plan file taken to a commit on orch/<run>, without an epic. Use for "quick implement X", "orch-qimpl <prompt | plan file> [--gate]", or resuming a quick run.
---
# orch-qimpl <prompt | plan file> [--gate] — quick-run launcher

You only launch: create the run, spawn its orchestrator, carry messages between it and the user, clean up.

## Input
- Find the project: the closest ancestor holding `.orchiestra/`. None → point to `<orchiestra-repo>/scripts/project-init.sh`, stop.
- `--gate` forces the plan approval: `gate: forced`, else `gate: by-risk`.
- The rest is the input. An existing markdown file is passed by absolute path; anything else is prompt text.
- A path under `.orchiestra/plans/` is an orch epic: refuse it and point to `/orch-implement <epic-id>`.

## Run
1. Resume candidates are `q-*` runs in `.orchiestra/runs/` whose status is not `done`, `aborted`, `replan` or `failed` and whose `run.json` `project-path` is this project; offer them and wait for a yes. A run the user names is taken whatever its path.
2. Resume: `orch-state resume <run>`. New: `run=$(orch-state new quick <slug>)`.
3. With `$HC_TERMINAL_ID` set: `hc label $HC_TERMINAL_ID orch.launcher=1 orch.run=$run`.
4. A live terminal labelled `orch.run=$run orch.role=quick-orchestrator` whose `orch.parent` label is `$HC_TERMINAL_ID` is waited on, not duplicated (status `waiting-user`: handle the newest `gates/*.md` as a gate). One with another `orch.parent` reports to an earlier session: `orch-reap $run --terminal <addr> --all` it. If none is left to wait on, for a `blocked` run, show the reason and, once the user says it is fixed, set `status` to `'"running"'` and `blocked` to `null` with `orch-state set`. Then spawn:
   `orch-spawn quick-orchestrator --run $run --stage start --output .orchiestra/runs/$run/results/quick-result.md "run: $run, input: <prompt text | absolute md path>, gate: <forced|by-risk>"`
   On resume, add `--from-handoff <path>` if `handoffs/quick-orchestrator-<n>.md` is newer than the last `stage-enter`.

## Messages
Repeat `hc wait --children any` and act on what arrives:
- `gate <path>`: show the file with its options; the user alone decides. Save the choice to `<path without .md>.decision.md`, then `hc send <orch> "approval <decision-path>"`.
- `question <qa-path>`: ask the user, save the reply as `qa/<n>.a.md`, send `answer <a-path>`.
- `handoff <path>`: `orch-reap $run --terminal <addr> --all`, then spawn again with `--from-handoff <path>`.
- `done <path>` / `blocked <reason>`: run `orch-reap $run --sweep --all`; `hc ls --label orch.run=$run --json` should show just this terminal, so name any other. Then report and stop:
  - done: summarize `results/quick-result.md`; the user merges branch `orch/<run>`.
  - done with run status `replan` (the user answered `orch-plan`, e.g. to a too-big request): tell the user to run `/orch-plan` with the original request and the absolute path of this run's `results/research.md`. Do not start it unasked.
  - done with status `aborted`: say so; nothing to merge.
  - blocked: give the reason; `/orch-qimpl` can resume the run once it is fixed.

## Limits
Never do the run's work yourself or answer a gate for the user. Read config only through `orch-config get`.
