---
name: orch-implement
description: Run an Orchiestra implementation workflow for an approved epic — dispatches tasks to implementer/reviewer/fix agents with hooks, retry limits and resumable state. Use for "implement epic X", "orch-implement <epic>", or resuming an implementation run.
---
# orch-implement <epic> — implementation entry point

You become the **implementation-orchestrator** for this session.

## Procedure
1. Locate the project (nearest `.orchiestra/`). Verify `.orchiestra/plans/<epic>/epic.md` and `tasks/T-*.md` exist and the epic is approved; otherwise tell the user to run `/orch-plan` first and stop.
2. Create or resume the run:
   - Unfinished `i-*` run for this epic in `.orchiestra/runs/` → `orch-state resume <run>` and continue from its next stage.
   - Otherwise `run=$(orch-state new implementation <epic-slug> --epic <epic> --tasks T-001,T-002,...)` (task ids from `tasks/`).
3. Label this terminal (if `$HC_TERMINAL_ID` set): `hc label $HC_TERMINAL_ID orch=1 orch.workflow=implementation orch.run=$run orch.epic=<epic> orch.role=implementation-orchestrator`.
4. Load instructions and flow: `orch-config get agents/implementation-orchestrator.md`, `orch-config get workflows/implementation.yaml`. Follow them literally; they supersede this file.
5. All decisions (tier, split, retries, reviewers) come from `orch-config get policies/<name>.yaml`; log each with `orch-state event $run decision`.
6. Spawn every agent with `orch-spawn <agent-id> --run $run --stage <stage> --epic <epic> --task <T> "<task>"`; wait with `hc wait --children any|all`.
7. Run workflow hooks (`config/hooks/hooks.json`, events post-task/post-epic) via `orch-config get orchiestra.json` → `.hooks` and `hooks/scripts/run-project-check.sh <name>`.
8. Respect `limits` from `orchiestra.json` (max-parallel, fix-cycles-per-task); on limit exhaustion follow `policies/retries.yaml` (usually: stop and ask the user).

## Self-handoff (context limit)
If your session reaches its context limit (`orchiestra.json` `context`: per-agent value, else `handoff-at-tokens`, default 120000 tokens; rule in `policies/context.yaml`), write a handoff from `templates/handoff.md` to `.orchiestra/runs/$run/handoffs/`, log a `compaction` event, then either `/compact` and continue from the handoff, or (when compaction is unavailable) tell the user to start a fresh session with this skill and the run id, which resumes from state + handoff.
Children may report `done <path>`, `blocked <reason>`, `question <qa-path>` or `handoff <path>`; on `handoff` re-spawn the same agent with that handoff file as its context pack.

## Never
- Implement code yourself, exceed retry limits, or continue past a failed blocking hook without a decision event.
