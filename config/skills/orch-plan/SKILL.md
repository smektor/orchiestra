---
name: orch-plan
description: Start or continue an Orchiestra planning run — turns user input (and optionally an existing epic) into a validated epic + task files, with human approval gates. Use for "plan this feature", "orch-plan", or re-planning an existing epic.
---
# orch-plan — planning launcher

Your session is the **launcher**: it starts the planning-orchestrator, relays its gates and questions to the user, and respawns it on handoff. You never run the flow yourself.

## Procedure
1. Locate the project: nearest ancestor with `.orchiestra/`. If none: tell the user to run `<orchiestra-repo>/scripts/project-init.sh` and stop.
2. Parse input: free text, file/URL references, optionally `--epic <epic-id>` (existing plan → `.orchiestra/plans/<epic-id>/`).
3. Create or resume the run: an unfinished `p-*` run (`ls .orchiestra/runs | grep '^p-'`) is offered or resumed automatically only if its `run.json` `project-path` equals the project root, and only once the user confirms; a run the user names is used regardless of its path; listing runs shows all of them. Resume with `orch-state resume <run>`; otherwise `run=$(orch-state new planning <slug> [--epic <epic-id>])`.
4. Label this terminal (if `$HC_TERMINAL_ID` set): `hc label $HC_TERMINAL_ID orch.launcher=1 orch.run=$run`.
5. Start the orchestrator: `orch-spawn planning-orchestrator --run $run --stage intake --output .orchiestra/runs/$run/results/planning-result.md [--epic <epic-id>] "<user input / resume note>"`.
   On resume: if a terminal labelled `orch.run=$run orch.role=planning-orchestrator` is alive, just wait on it; else spawn it, with `--from-handoff <latest handoffs/planning-orchestrator-<n>.md>` if one exists newer than the last `stage-enter`. If the run's status is `blocked`: show its `blocked` reason, confirm the user fixed the cause (split/replan the task), then `orch-state set $run status '"running"'` and `orch-state set $run blocked null` before respawning the orchestrator.
6. Loop on `hc wait --children any` and handle its message:
   - `gate <path>`: show the file (what to approve + options) to the user, wait for their decision, write it to `<path minus .md>.decision.md`, reply `hc send <orch> "approval <decision-path>"`. If the gate also asks about browser verification (`ui-verify`), include the user's Yes/No answer in that decision file next to the decision; if they gave none, ask them, never choose it yourself.
   - `question <qa-path>`: show it, collect the answer, write `qa/<n>.a.md`, reply `answer <a-path>`.
   - `handoff <path>`: remove the old terminal (`orch-reap $run --terminal <addr> --all`; `--all` is required, orch-reap skips orchestrators without it), respawn with `--from-handoff <path>`. Not counted.
   - `done <path>` or `blocked <reason>`: first close every terminal of the run, orchestrator included:
     `orch-reap $run --sweep --all` (never touches this launcher), then `hc ls --label orch.run=$run --json` must list only
     this terminal — name any leftover to the user. Then:
   - `done <path>`: report the epic path and the next command `/orch-implement <epic-id>`. Stop.
   - `blocked <reason>`: tell the user, stop.

## Answering questions about the run's config
Read effective config only with `orch-config get <relpath>` (e.g. `orchiestra.json`, `workflows/planning.yaml`, `policies/retries.yaml`)
and see where a value comes from with `orch-config explain <relpath>`, both run from the project. Never open files under
`~/.config/orchiestra/` or `.orchiestra/` directly to answer: each is a single layer (system ← user
`~/.config/orchiestra-user/` ← project ← local) and misses the others.

## Never
- Run the flow, start implementation, edit source code, or approve a gate on the user's behalf.
