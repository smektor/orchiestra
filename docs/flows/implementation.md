# Implementation flow

Source of truth: [`config/workflows/implementation.yaml`](../../config/workflows/implementation.yaml), driven by
`orch-implementation-orchestrator` (entry point: skill `/orch-implement <epic>`). Stages marked **per task** run
once per task; instances follow `next` independently and may run concurrently only as allowed by
`policies/decomposition.yaml` → `parallelism` (see [decision-algorithm.md](../decision-algorithm.md)).
Which non-pass outcome `validate` / `final-validate` picks is decided by `policies/retries.yaml`
(rule-sets `task-validation`, `final-validation`, `agent-failure`).

## Stage graph — per-task loop and epic completion

```mermaid
flowchart TD
    start["start<br/>implementation-orchestrator (inline)"]
    dispatch["dispatch<br/>implementation-orchestrator (inline)"]
    implement["implement (per task)<br/>task-implementer<br/>hooks: pre-task"]
    review["review (per task)<br/>review-orchestrator, scope task"]
    checks{{"checks (per task)<br/>gate: script, hooks: post-task"}}
    diagnose["diagnose (per task)<br/>log-analyzer"]
    validate["validate (per task)<br/>implementation-orchestrator (inline)"]
    fix["fix (per task)<br/>fix-agent<br/>max-cycles limits.fix-cycles-per-task"]
    re_review["re-review (per task)<br/>review-orchestrator, scope fixed-findings"]
    task_done["task-done (per task)<br/>inline, hooks: post-review"]
    ask_user{{"ask-user<br/>gate: user"}}

    final_checks{{"final-checks<br/>gate: script, hooks: post-epic"}}
    final_diagnose["final-diagnose<br/>log-analyzer"]
    final_review["final-review<br/>review-orchestrator, scope epic"]
    final_validate["final-validate<br/>implementation-orchestrator (inline)"]
    final_fix["final-fix<br/>fix-agent<br/>max-cycles limits.final-review-cycles"]
    final_ask{{"final-ask-user<br/>gate: user"}}
    approve_final{{"approve-final<br/>gate: user<br/>skip-if not approval.final"}}
    memory_update["memory-update<br/>memory-manager"]
    retro["retrospective<br/>flow-improver"]
    end_([end])

    start -->|ok| dispatch
    start -->|resumed| dispatch
    start -->|fail| ask_user

    dispatch -->|ok| implement
    dispatch -->|wait| dispatch
    dispatch -->|none-left| final_checks
    dispatch -->|stuck| ask_user

    implement -->|ok| review
    implement -->|fail| validate
    implement -->|blocked| validate

    review -->|pass| checks
    review -->|fail| checks

    checks -->|ok| validate
    checks -->|fail| diagnose
    diagnose -->|ok| validate

    validate -->|pass| task_done
    validate -->|fix| fix
    validate -->|rerun-checks| checks
    validate -->|retry| implement
    validate -->|accept-with-notes| task_done
    validate -->|ask-user| ask_user

    fix -->|ok| re_review
    fix -->|fail| validate
    fix -->|exhausted| validate
    re_review -->|pass| checks
    re_review -->|fail| checks

    task_done -->|ok| dispatch

    ask_user -->|retry| implement
    ask_user -->|extra-fix| fix
    ask_user -->|edited| checks
    ask_user -->|skip| dispatch
    ask_user -->|"replan (end-status replan)"| end_
    ask_user -->|"abort (end-status aborted)"| end_

    final_checks -->|ok| final_review
    final_checks -->|fail| final_diagnose
    final_diagnose -->|ok| final_review
    final_review -->|pass| final_validate
    final_review -->|fail| final_validate
    final_validate -->|pass| approve_final
    final_validate -->|fix| final_fix
    final_validate -->|accept-with-notes| approve_final
    final_validate -->|ask-user| final_ask
    final_fix -->|ok| final_checks
    final_fix -->|fail| final_ask
    final_fix -->|exhausted| final_ask
    final_ask -->|extra-fix| final_fix
    final_ask -->|accept| approve_final
    final_ask -->|replan| end_
    final_ask -->|abort| end_
    approve_final -->|approved| memory_update
    approve_final -->|rejected| final_ask
    memory_update -->|ok| retro
    memory_update -->|fail| retro
    retro -->|ok| end_
    retro -->|fail| end_
```

Task status progression (`state.json` → `tasks.<T>.status`): `pending → running → review → checks → fixing → done`;
side states `escalated` (waiting for user), `skipped`, `failed`. Counters per task: `cycles` (fix cycles used),
`failures` (= routing `prior-failures`), `tier`. Run level: `state.cycles.final`.

## Stage table

Paths relative to `.orchiestra/runs/<run>/` unless starting with `.orchiestra/`.

| Stage | Agent / gate | Inputs | Outputs | Outcomes → next |
|---|---|---|---|---|
| `start` | orchestrator (inline) | `plans/<epic>/epic.md`, `tasks/*.md` | task table in state | ok→dispatch · resumed→dispatch · fail→ask-user (epic unapproved, dependency cycle, unknown depends-on, overlapping files without dependency edge) |
| `dispatch` | orchestrator (inline) | state, `decomposition.yaml` parallelism | batch launched | ok→implement · wait→dispatch · none-left→final-checks · stuck→ask-user |
| `implement` (per task) | task-implementer; hook `pre-task` | `packs/{task}.md` | `results/{task}.json` | ok→review · fail→validate · blocked→validate |
| `review` (per task) | review-orchestrator, scope `task` | task file, results, `git diff <base-ref>` | `reviews/{task}-summary.md`, `reviews/{task}-<reviewer>.md` | pass/fail→checks (verdict consumed by validate) |
| `checks` (per task) | script gate; hooks `post-task` (default lint, typecheck, test) | `.checks` commands | `logs/{task}-<hook-id>.log` | ok→validate · fail→diagnose |
| `diagnose` (per task) | log-analyzer (one spawn for all failing logs) | `logs/{task}-*.log`, `results/{task}.json` | `analysis/{task}-<hook-id>.json` (check, location, probable-cause, owner) | ok→validate |
| `validate` (per task) | orchestrator (inline; `retries.yaml` `task-validation`) | result ok AND blocking hooks exit 0 AND review verdict pass | decision event | pass→task-done · fix→fix · rerun-checks→checks · retry→implement · accept-with-notes→task-done · ask-user→ask-user |
| `fix` (per task) | fix-agent; `max-cycles: limits.fix-cycles-per-task` (default 1) | `reviews/{task}-summary.md` (blocker+major), `analysis/{task}-*.json` (owner fix/implementer), task file | `results/{task}-fix-{n}.json` (fixed / not-fixed / disputed) | ok→re-review · fail→validate · exhausted→validate |
| `re-review` (per task) | review-orchestrator, scope `fixed-findings` | only reviewers with open blocker/major + fix diff | new revision section in `{task}-summary.md` | pass/fail→checks |
| `task-done` (per task) | orchestrator (inline); hook `post-review` (non-blocking) | — | status `done` | ok→dispatch |
| `ask-user` | gate: user (one message built from `retries.yaml` `ask-user.message`) | task id, failed hooks/findings, cycles, probable cause | decision | retry→implement · extra-fix→fix · edited→checks · skip→dispatch · replan→end · abort→end |
| `final-checks` | script gate; hooks `post-epic` (default build, test-epic) | `.checks` | `logs/epic-<hook-id>.log` | ok→final-review · fail→final-diagnose |
| `final-diagnose` | log-analyzer | `logs/epic-*.log` | `analysis/epic-<hook-id>.json` | ok→final-review |
| `final-review` | review-orchestrator, scope `epic` (final-reviewer + `review.final-reviewers`) | plan, all results, diff stat | `reviews/final-summary.md` | pass/fail→final-validate |
| `final-validate` | orchestrator (inline; `final-validation`) | post-epic hooks + final verdict | decision event | pass→approve-final · fix→final-fix · accept-with-notes→approve-final · ask-user→final-ask-user |
| `final-fix` | fix-agent, one spawn per affected task, sequential; `max-cycles: limits.final-review-cycles` | final findings mapped to tasks by file | `results/epic-fix-{n}.json` | ok→final-checks · fail→final-ask-user · exhausted→final-ask-user |
| `final-ask-user` | gate: user | — | decision | extra-fix→final-fix · accept→approve-final · replan→end · abort→end |
| `approve-final` | gate: user (skipped if `approval.final` false) | final-summary verdict, open minors, task table | approval event | approved→memory-update · rejected→final-ask-user |
| `memory-update` | memory-manager | epic.md, results, final-summary, decision events | `results/memory.md` | ok/fail→retrospective (never blocks) |
| `retrospective` | flow-improver | `events.jsonl`, `state.json` | `.orchiestra/proposals/<date>-<slug>.md` | ok/fail→end |

`ask-user` / `final-ask-user` before any pause: task (or run) status `escalated`, run status `waiting-user`.

## Typical run (sequence)

Epic with two independent tasks; T-001 passes first time, T-002 has a failing review finding fixed in one cycle.

```mermaid
sequenceDiagram
    autonumber
    actor U as User
    participant IO as implementation-orchestrator (t1)
    participant ST as orch-state / events.jsonl
    participant H as herdr (hc)
    participant TI as task-implementer
    participant RO as review-orchestrator
    participant RV as reviewers
    participant HK as hooks (run-project-check.sh)
    participant FX as fix-agent
    participant FR as final reviewers
    participant MM as memory-manager

    U->>IO: /orch-implement E-001
    IO->>ST: orch-state new implementation e-001 --epic E-001 --tasks T-001,T-002
    IO->>H: hc label t1 orch.workflow=implementation orch.role=implementation-orchestrator
    IO->>ST: stage start → dispatch · decision(decomposition parallelism: batch of 2)
    par T-001 and T-002 (batch cap from limits.max-parallel)
        IO->>H: orch-spawn task-implementer --task T-001 (tier from routing.yaml)
        IO->>H: orch-spawn task-implementer --task T-002
    end
    IO->>ST: event spawn ×2 · tasks.T-00x.status=running, base-ref=HEAD
    IO->>H: hc wait --children any
    TI-->>IO: hc send t1 "done runs/<run>/results/T-001.json"
    IO->>ST: event report · status review
    IO->>H: orch-spawn review-orchestrator --task T-001
    RO->>H: orch-spawn review-code-quality, review-tests (per review.yaml)
    RV-->>RO: done reviews/T-001-review-*.md
    RO-->>IO: done reviews/T-001-summary.md (verdict pass)
    IO->>HK: checks: lint, typecheck, test → logs/T-001-*.log
    HK-->>IO: exit 0 ×3
    IO->>ST: decision(retries task-validation: pass) · status done
    TI-->>IO: done results/T-002.json
    IO->>H: review-orchestrator --task T-002 → summary verdict fail (1 major)
    IO->>HK: checks → all exit 0
    IO->>ST: decision(task-validation: fix-cycle, cycles 0 < 1)
    IO->>H: orch-spawn fix-agent --task T-002 (--tier from routing, prior-failures counted)
    FX-->>IO: done results/T-002-fix-1.json
    IO->>H: review-orchestrator scope fixed-findings → pass
    IO->>HK: checks again → pass
    IO->>ST: decision(pass) · T-002 done · post-review hook
    IO->>ST: dispatch → none-left · stage final-checks
    IO->>HK: post-epic hooks: build, test-epic
    IO->>H: orch-spawn review-orchestrator --stage final-review (scope epic)
    RO->>H: spawn final-reviewer, review-architecture, review-security, review-performance
    FR-->>RO: done reviews/final-*.md
    RO-->>IO: done reviews/final-summary.md (pass)
    IO->>U: gate approve-final (verdict, open minors, task table)
    U-->>IO: approved
    IO->>H: orch-spawn memory-manager → results/memory.md
    IO->>H: orch-spawn flow-improver → .orchiestra/proposals/
    IO->>ST: status done
```

Messages a child can send its parent instead of `done`: `blocked <reason>`, `question <qa-path>`,
`handoff <path>` — see [herdr.md](../herdr.md).
