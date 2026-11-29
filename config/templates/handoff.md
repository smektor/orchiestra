---
run: <run-id>
role: <agent id>
task: <T-NNN or none>
stage: <stage id>
n: <handoff number for this role/task>
reason: compact              # compact | handoff (parent gets `handoff <path>`)
tokens: <rough session size when written>
created: <ISO timestamp>
---
<!-- File: .orchiestra/runs/<run>/handoffs/<role>[-<task>]-<n>.md (policies/context.yaml).
     Max 80 lines (policies/context.yaml limits.max-handoff-lines). Facts and paths only;
     the next session reads ONLY this file plus `orch-state resume <run>`. -->
# Handoff: <role> <task> #<n>

## Where we are
<!-- Stage, what is finished, what is in progress (exactly which step of the procedure). -->

## Done (with evidence)
- <step / sub-change> — files: <paths> — verified by: <command/test or "not yet">

## Remaining (ordered)
1. <next concrete action>
2. <…>

## Decisions taken (do not revisit)
- <decision> — why: <reason> — logged as event: <yes/no>

## Open state
<!-- Orchestrators: task table (id: status, cycles, tier, agent-terminal), open gates,
     pending feedback paths, counters (cycles.<stage>, cycles.final-fix, tasks.<T>.{cycles,failures,handoffs,fix-limit}),
     escalation, task worktree paths.
     Workers: worktree path, changed (uncommitted) files, failing tests with names, assumptions made. -->

## Pitfalls found
<!-- Things that cost time and the next session must not repeat. -->

## Next session must read
- <path> — why
