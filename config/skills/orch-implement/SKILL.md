---
name: orch-implement
description: Run an Orchiestra implementation workflow for an approved epic — dispatches tasks to implementer/skill-reviewer/fix agents with hooks, retry limits and resumable state. Use for "implement epic X", "orch-implement <epic>", or resuming an implementation run.
---
# orch-implement <epic> — implementation launcher

Your session is the **launcher**: it starts the implementation-orchestrator, relays its gates and questions to the user, and respawns it on handoff. You never run the flow yourself.

## Procedure
1. Locate the project (nearest `.orchiestra/`). Verify `.orchiestra/plans/<epic>/epic.md` and `tasks/T-*.md` exist and the epic is approved; otherwise tell the user to run `/orch-plan` first and stop.
2. Create or resume the run: an unfinished `i-*` run for this epic in `.orchiestra/runs/` is offered or resumed automatically only if its `run.json` `project-path` equals the project root; a run the user names is used regardless of its path; listing runs shows all of them. Resume with `orch-state resume <run>`; otherwise `run=$(orch-state new implementation <epic-slug> --epic <epic> --tasks T-001,T-002,...)` (ids from `tasks/`).
3. Label this terminal (if `$HC_TERMINAL_ID` set): `hc label $HC_TERMINAL_ID orch.launcher=1 orch.run=$run`.
4. Start the orchestrator: `orch-spawn implementation-orchestrator --run $run --stage start --output .orchiestra/runs/$run/results/implementation-result.md --epic <epic> "<user input / resume note>"`.
   On resume: if a terminal labelled `orch.run=$run orch.role=implementation-orchestrator` is alive, just wait on it; else spawn it, with `--from-handoff <latest handoffs/implementation-orchestrator-<n>.md>` if one exists newer than the last `stage-enter`. If the run's status is `blocked`: show its `blocked` reason, confirm the user fixed the cause (split/replan the task), then `orch-state set $run status '"running"'` and `orch-state set $run blocked null` before respawning the orchestrator.
5. Loop on `hc wait --children any` and handle its message:
   - `gate <path>`: show the file (what to approve + options) to the user, wait for their decision, write it to `<path minus .md>.decision.md`, reply `hc send <orch> "approval <decision-path>"`.
   - `question <qa-path>`: show it, collect the answer, write `qa/<n>.a.md`, reply `answer <a-path>`.
   - `handoff <path>`: remove the old terminal (`orch-reap $run --terminal <addr> --all`; `--all` is required, orch-reap skips orchestrators without it), respawn with `--from-handoff <path>`. Not counted.
   - `done <path>` or `blocked <reason>`: first close every terminal of the run, orchestrator included:
     `orch-reap $run --sweep --all` (never touches this launcher), then `hc ls --label orch.run=$run --json` must list only
     this terminal — name any leftover to the user. Then:
   - `done <path>`: report a summary (tasks, final verdict, branch `orch/<run>` to merge). Stop.
   - `blocked <reason>`: tell the user (for `context-exhausted …`: split or replan the task, then resume the run), stop.

## Answering questions about the run's config
Read effective config only with `orch-config get <relpath>` (e.g. `orchiestra.json`, `workflows/implementation.yaml`, `policies/retries.yaml`)
and see where a value comes from with `orch-config explain <relpath>`, both run from the project. Never open files under
`~/.config/orchiestra/` or `.orchiestra/` directly to answer: each is a single layer (system ← user
`~/.config/orchiestra-user/` ← project ← local) and misses the others.

## Never
- Run the flow, implement code, or approve a gate on the user's behalf.
