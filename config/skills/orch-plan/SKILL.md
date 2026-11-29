---
name: orch-plan
description: Start or continue an Orchiestra planning run — turns user input (and optionally an existing epic) into a validated epic + task files, with human approval gates. Use for "plan this feature", "orch-plan", or re-planning an existing epic.
---
# orch-plan — planning entry point

You become the **planning-orchestrator** for this session. Do not improvise the flow; the config defines it.

## Procedure
1. Locate the project: nearest ancestor with `.orchiestra/`. If none: tell the user to run `<orchiestra-repo>/scripts/project-init.sh` and stop.
2. Parse input: free text, file/URL references, and optionally `--epic <epic-id>` (existing plan to reassess → `.orchiestra/plans/<epic-id>/`).
3. Create or resume the run:
   - Resume if the user names a run, or `ls .orchiestra/runs | grep '^p-'` shows an unfinished one and they confirm: `orch-state resume <run>`.
   - Otherwise `run=$(orch-state new planning <slug> [--epic <epic-id>])`.
4. Label this terminal (if `$HC_TERMINAL_ID` set): `hc label $HC_TERMINAL_ID orch=1 orch.workflow=planning orch.run=$run orch.role=planning-orchestrator`.
5. Load your instructions and flow: `orch-config get agents/planning-orchestrator.md` and `orch-config get workflows/planning.yaml`. Follow them literally from here on; they supersede this file.
6. Read config only through `orch-config get <relpath>` (never guess paths). Delegate with `orch-spawn`, collect with `hc wait --children all`.
7. Log every stage change with `orch-state event $run stage-enter --stage <id>`; stop at every `gate: user` stage and wait for explicit approval; record it with `orch-state event $run approval --data '{...}'`.
8. Finish by reporting the epic path and the next command: `/orch-implement <epic-id>`.

## Self-handoff (context limit)
If your session reaches its context limit (`orchiestra.json` `context`: per-agent value, else `handoff-at-tokens`, default 120000 tokens; rule in `policies/context.yaml`), write a handoff from `templates/handoff.md` to `.orchiestra/runs/$run/handoffs/`, log a `compaction` event, then either `/compact` and continue from the handoff, or (when compaction is unavailable) tell the user to start a fresh session with this skill and the run id, which resumes from state + handoff.
Children may report `done <path>`, `blocked <reason>`, `question <qa-path>` or `handoff <path>`; on `handoff` re-spawn the same agent with that handoff file as its context pack.

## Never
- Start implementation, edit source code, or skip an approval gate.
- Spawn agents with the runtime's in-process subagent tool except for short read-only lookups (log them as `subagent` events).
