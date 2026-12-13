# Quick flow

Source of truth: [`config/workflows/quick.yaml`](../../config/workflows/quick.yaml), driven by
`orch-quick-orchestrator` (spawned by the launcher skill `/orch-qimpl <prompt | plan file> [--gate]`, which relays gates to
the user). Interactive version: [`quick.html`](quick.html). One request becomes **one task `T-001` in one git worktree**
and one commit on `orch/<run>`, which the user merges. Nothing is written to `.orchiestra/plans/`; the task file is
`plan/T-001.md` in the run dir. Execution rules, the child-message vocabulary and `end-status` are defined in the header of
[`planning.yaml`](../../config/workflows/planning.yaml) and summarised in [planning.md](planning.md). Differences: a
child's `question` goes to the parent (there is no `services` agent), and an agent failure (blocked, crash, no report,
failed result) adds 1 to `tasks.T-001.failures` and follows `retries.yaml` `agent-failure`. The implement and fix stages
take `fail` (→ triage) instead, and memory takes `fail` (→ done).

## Stage graph

Rectangles = agent or inline stages, hexagons = gates (`gate: user` or `gate: script`), stadium = terminal.
`@return` (agent-failed `retry`) re-enters the stage stored in `escalation.stage`.

```mermaid
flowchart TD
    start["start<br/>quick-orchestrator (inline)"]
    scout["scout<br/>quick-scout"]
    validate["validate<br/>inline: verdict and T-001 task file"]
    too_big{{"too-big<br/>gate: user<br/>orch-plan, abort"}}
    scout_invalid{{"scout-invalid<br/>gate: user<br/>edited, orch-plan, abort"}}
    plan_approval{{"plan-approval<br/>gate: user (approved, edited, abort)<br/>skipped: risk low and no --gate"}}
    baseline{{"baseline<br/>gate: script<br/>orch-worktree create + orch-baseline run"}}
    baseline_failing{{"baseline-failing<br/>gate: user<br/>continue, fix-first, abort"}}
    implement["implement (cwd worktree)<br/>task-implementer"]
    checks{{"checks<br/>gate: script, hooks: post-task"}}
    diagnose["diagnose<br/>log-analyzer"]
    triage["triage<br/>inline, retries.yaml task-triage"]
    fix["fix<br/>fix-agent<br/>counter tasks.T-001.cycles"]
    review["review<br/>quick-reviewer (AC check)"]
    review_fix["review-fix<br/>fix-agent<br/>counter tasks.T-001.cycles"]
    fix_limit{{"fix-limit<br/>gate: user<br/>extra-fix, edited, accept, abort"}}
    merge{{"merge<br/>gate: script<br/>orch-worktree merge"}}
    merge_conflict{{"merge-conflict<br/>gate: user<br/>retry-merge, abort"}}
    merge_failed{{"merge-failed<br/>gate: user<br/>retry-merge, abort"}}
    setup_failed{{"setup-failed<br/>gate: user<br/>retry, abort"}}
    agent_failed{{"agent-failed<br/>gate: user<br/>retry, abort"}}
    ret(["@return: re-enter escalation.stage"])
    memory["memory<br/>memory-manager"]
    done["done<br/>inline: remove worktree, result file"]
    end_([end])

    start -->|ok| scout
    start -->|resumed| scout
    start -->|"fail (status failed)"| end_

    scout -->|ok| validate
    scout -->|fail| agent_failed
    validate -->|ok| plan_approval
    validate -->|too-big| too_big
    validate -->|"retry (once)"| scout
    validate -->|invalid| scout_invalid
    too_big -->|"orch-plan (status replan)"| end_
    too_big -->|abort| end_
    scout_invalid -->|edited| validate
    scout_invalid -->|orch-plan| end_
    scout_invalid -->|abort| end_

    plan_approval -->|approved| baseline
    plan_approval -->|edited| validate
    plan_approval -->|abort| end_

    baseline -->|ok| implement
    baseline -->|disabled| implement
    baseline -->|failing| baseline_failing
    baseline -->|fail| setup_failed
    baseline_failing -->|continue| implement
    baseline_failing -->|fix-first| implement
    baseline_failing -->|abort| end_

    implement -->|ok| checks
    implement -->|fail| triage
    implement -->|setup-failed| setup_failed
    checks -->|ok| triage
    checks -->|fail| diagnose
    diagnose -->|ok| triage

    triage -->|pass| review
    triage -->|fix| fix
    triage -->|rerun-checks| checks
    triage -->|retry| implement
    triage -->|fix-limit| fix_limit
    triage -->|agent-failed| agent_failed
    fix -->|ok| checks
    fix -->|fail| triage

    review -->|pass| merge
    review -->|fail| review_fix
    review -->|limit| fix_limit
    review_fix -->|ok| checks
    review_fix -->|unresolved| fix_limit
    review_fix -->|fail| agent_failed

    fix_limit -->|extra-fix| fix
    fix_limit -->|edited| checks
    fix_limit -->|accept| merge
    fix_limit -->|abort| end_

    merge -->|ok| memory
    merge -->|conflict| merge_conflict
    merge -->|fail| merge_failed
    merge_conflict -->|retry-merge| merge
    merge_conflict -->|abort| end_
    merge_failed -->|retry-merge| merge
    merge_failed -->|abort| end_

    setup_failed -->|retry| baseline
    setup_failed -->|abort| end_
    agent_failed -->|retry| ret
    agent_failed -->|abort| end_

    memory -->|ok| done
    memory -->|fail| done
    done -->|ok| end_
```

Every `abort` edge ends the run with status `aborted`; `orch-plan` ends it with status `replan` (run `/orch-plan` with the
request and `results/research.md`).

## Agents

| Stage | Agent | Writes (under `.orchiestra/runs/<run>/`) |
|---|---|---|
| `scout` | quick-scout (cwd project) | `results/research.md` (verdict `quick` or `too-big`), `plan/T-001.md` |
| `implement` | task-implementer | `results/T-001.json` |
| `diagnose` | log-analyzer | `analysis/T-001-*.json` |
| `fix`, `review-fix` | fix-agent | `results/T-001-fix-<n>.json`, `results/T-001-review-s1-r<n>.json` |
| `review` | quick-reviewer: acceptance criteria met, nothing unexpected changed | `reviews/T-001-ac[-r<n>].md` |
| `memory` | memory-manager (skipped when `project.memory-project` is unset) | `results/memory.md` |

All other stages run inline in quick-orchestrator or as scripts. `done` writes `results/quick-result.md`.

## Baseline and limits

- **Baseline.** `baseline` creates the `T-001` worktree and runs the `post-task` hooks on the clean tree
  (`checks.baseline: false` → `disabled`). Failing hook ids stop at `baseline-failing`: `continue` ignores them for this
  run, `fix-first` has the implementer fix them too, `abort` ends the run.
- **Fix cycles.** Check fixes and review fixes share `tasks.T-001.cycles`, bound `tasks.T-001.fix-limit`; `extra-fix`
  adds 1. `cycles.validate` counts failed validations: the first re-spawns the scout, later ones go to `scout-invalid`.
- **Gate options** come from `retries.yaml` → `ask-user.options.quick.<gate>.default`; any other reply is asked again.
