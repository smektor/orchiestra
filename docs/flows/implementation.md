# Implementation flow

Source of truth: [`config/workflows/implementation.yaml`](../../config/workflows/implementation.yaml), driven by
`orch-implementation-orchestrator` (spawned by the launcher skill `/orch-implement <epic>`, which relays gates to the user). Execution rules, counters, the
child-message vocabulary and `end-status` are defined once in the header of
[`planning.yaml`](../../config/workflows/planning.yaml) and summarised in [planning.md](planning.md); they apply here
unchanged (`blocked` / crash / no report / `handoff` / `question` are handled by `retries.yaml` `agent-failure`, never by
a graph edge). Stages marked **per task** run once per task; instances follow `next` independently and run
concurrently only as allowed by `decomposition.yaml` → `parallelism` ([decision-algorithm.md](../decision-algorithm.md)).

## Isolation: one git worktree per task

```text
user branch ──(HEAD at start = run-base)──┐
                                          ▼
 orch/<run>  integration branch, created by `orch-state new implementation` (not checked out)
   ├─ orch-task/<run>/T-001  worktree <worktree.dir>/<project>/<run>/T-001   ← dispatch: orch-worktree create
   ├─ orch-task/<run>/T-002  worktree <worktree.dir>/<project>/<run>/T-002
   └─ final                  worktree <worktree.dir>/<project>/<run>/final   ← epic checks / review / final-fix
```

`worktree.dir` comes from `orchiestra.json` (default `${XDG_CACHE_HOME:-~/.cache}/orchiestra/worktrees`), so worktrees live
**outside** the project tree (also `_integration`, used by the merge script, and its lock). Agents never hard-code the
path: they use `tasks.<T>.worktree` / `orch-worktree path <run> <T>`.

- `orch-worktree create <run> <T>` (at `dispatch`, idempotent) branches from the **current** `orch/<run>` tip and records
  `tasks.<T>.base-ref` and `tasks.<T>.worktree`. Implementer, reviewers, fix-agent, `diagnose` and post-task checks all
  run with `cwd` = that worktree (`orch-spawn --cwd`, default from state). Run-dir files are addressed by absolute path
  in the **main** tree.
- **Dependencies in the worktree.** After creating a worktree, `orch-worktree create` runs `checks.setup` in it (e.g.
  `pnpm install --frozen-lockfile --prefer-offline`; `project-init.sh` detects pnpm-lock → pnpm, package-lock →
  `npm ci --prefer-offline`, uv.lock → `uv sync --frozen`, otherwise unset) and then symlinks every `worktree.link` path
  (e.g. `node_modules`, `.env`) from the main tree. The script logs this as a `hook` event with id `setup` (the only hook
  it logs; the orchestrator logs all others). A setup failure exits **4** (worktree kept) → outcome `setup-failed` →
  ask-user `setup-failed` (retry / skip / abort). Setup is skipped on an idempotent re-create. If the worktree is a retry of
  a branch that already holds committed work (e.g. after a merge conflict), `base-ref` is the merge-base of `orch/<run>` and
  that branch.
- Agents **never commit**. At stage `merge` the script `orch-worktree merge <run> <T>` commits `<T>: <title>` in the
  worktree and merges it `--no-ff` into `orch/<run>`: exit 0 merged · **exit 3 conflict** (merge aborted → ask-user
  `merge-conflict`) · 1 other error (`merge-failed`). It is idempotent; `task-done` then runs `orch-worktree remove`.
- **Final phase, one model.** The pseudo-task worktree `final` is created at the **first** `final-checks` (from the
  `orch/<run>` tip after the last task merge; recorded under `state.final.{worktree,base-ref,merge-commit}`, not
  `state.tasks`; `orch-spawn --task final|epic` takes `cwd` from it). `final-checks`, `final-diagnose`, `final-review` and
  `final-fix` all run in it with cwd = `final`. Final fixes edit that worktree **directly** — no per-task worktrees — and
  the only counter is `cycles.final-fix` (limit `cycles.final-limit`; there is no `cycles.final`). Epic diff =
  `git -C <final worktree> diff <run-base>` + untracked (= `git diff <run-base>..orch/<run>` before any final fix).
  `integrate` = `orch-worktree merge <run> final` (commits the fixes, merges into `orch/<run>`) after `approve-final`.
- **The user merges `orch/<run>` into their branch** when the run ends — the system never touches the user's branch.
  (Git cannot hold refs `orch/<run>` and `orch/<run>/<T>` together, hence the `orch-task/` prefix for task branches.)
- Disjoint files and serial paths still gate parallelism, because merges into `orch/<run>` must stay conflict-free.
- Worktrees contain only committed files, but this no longer matters for agents: `orch-spawn` passes the **effective**
  agent (system + project patches) inline with `--agents`, so project overrides apply in any worktree and without a
  project render.
- The orchestrator is the **single logger of `hook` events** for post-task / post-epic checks (one event per hook:
  `{id, exit, blocking, log}`); `run-project-check.sh` never logs.

## Stage graph

```mermaid
flowchart TD
    start["start<br/>implementation-orchestrator (inline)"]
    dispatch["dispatch<br/>inline: ready set + batch<br/>orch-worktree create"]
    implement["implement (per task, cwd worktree)<br/>task-implementer<br/>hooks: pre-task"]
    review["review (per task)<br/>review-orchestrator, scope task"]
    checks{{"checks (per task)<br/>gate: script, hooks: post-task"}}
    diagnose["diagnose (per task)<br/>log-analyzer"]
    validate["validate (per task)<br/>inline, retries.yaml task-validation"]
    fix["fix (per task)<br/>fix-agent<br/>counter tasks.T.cycles"]
    re_review["re-review (per task)<br/>review-orchestrator, scope fixed-findings"]
    merge{{"merge (per task)<br/>gate: script<br/>orch-worktree merge"}}
    task_done["task-done (per task)<br/>inline: orch-worktree remove<br/>hooks: post-review"]
    ask_user{{"ask-user<br/>gate: user (escalation.ask)"}}

    final_checks{{"final-checks (cwd final, created on first entry)<br/>gate: script, hooks: post-epic"}}
    final_diagnose["final-diagnose<br/>log-analyzer"]
    final_review["final-review<br/>review-orchestrator, scope epic"]
    final_validate["final-validate<br/>inline, retries.yaml final-validation"]
    final_fix["final-fix (cwd final)<br/>fix-agent per affected task, edits final directly<br/>counter cycles.final-fix"]
    final_ask{{"final-ask-user<br/>gate: user"}}
    approve_final{{"approve-final<br/>gate: user<br/>skip-if not approval.final"}}
    integrate{{"integrate<br/>gate: script<br/>orch-worktree merge run final"}}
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
    dispatch -->|fail| ask_user
    dispatch -->|setup-failed| ask_user

    implement -->|ok| review
    implement -->|fail| validate
    implement -->|setup-failed| ask_user
    review -->|pass| checks
    review -->|fail| checks
    checks -->|ok| validate
    checks -->|fail| diagnose
    diagnose -->|ok| validate

    validate -->|pass| merge
    validate -->|fix| fix
    validate -->|rerun-checks| checks
    validate -->|retry| implement
    validate -->|accept-with-notes| merge
    validate -->|ask-user| ask_user

    fix -->|ok| re_review
    fix -->|fail| validate
    re_review -->|pass| checks
    re_review -->|fail| checks

    merge -->|ok| task_done
    merge -->|conflict| ask_user
    merge -->|fail| ask_user
    task_done -->|ok| dispatch

    ask_user -->|retry| implement
    ask_user -->|extra-fix| fix
    ask_user -->|edited| checks
    ask_user -->|retry-merge| merge
    ask_user -->|skip| dispatch
    ask_user -->|"replan (status replan)"| end_
    ask_user -->|"abort (status aborted)"| end_

    final_checks -->|ok| final_review
    final_checks -->|fail| final_diagnose
    final_checks -->|setup-failed| final_ask
    final_diagnose -->|ok| final_review
    final_review -->|pass| final_validate
    final_review -->|fail| final_validate
    final_validate -->|pass| approve_final
    final_validate -->|fix| final_fix
    final_validate -->|accept-with-notes| approve_final
    final_validate -->|ask-user| final_ask
    final_fix -->|ok| final_checks
    final_fix -->|fail| final_ask
    final_ask -->|extra-fix| final_fix
    final_ask -->|edited| final_checks
    final_ask -->|accept| approve_final
    final_ask -->|replan| end_
    final_ask -->|abort| end_
    approve_final -->|approved| integrate
    approve_final -->|rejected| final_ask
    integrate -->|ok| memory_update
    integrate -->|conflict| final_ask
    integrate -->|fail| final_ask
    memory_update -->|ok| retro
    memory_update -->|fail| retro
    retro -->|ok| end_
    retro -->|fail| end_
```

Note there is no `exhausted` edge on `fix` / `final-fix`: the bound is checked by `retries.yaml` **before** the stage is
entered (`fix-cycle` needs `tasks.<T>.cycles < tasks.<T>.fix-limit`; `final-fix` needs `cycles.final-fix <
cycles.final-limit`), so a task that is out of cycles goes `validate → ask-user` instead.

Task status: `pending → running → review → checks → fixing → merging → done`; side states `escalated`, `skipped`,
`failed`. Per-task counters (all start at 0): `failures` (a signal for the tier choice), `cycles` (+1 on every `fix`
entry), `handoffs`, `fix-limit` (from `limits.fix-cycles-per-task`, `extra-fix` adds 1). Run: `cycles.final-fix`,
`cycles.final-limit` (from `limits.final-review-cycles`). Counters move only via `orch-state incr`.

**Which options a user gate offers** comes from `retries.yaml` → `ask-user.options.implementation.<gate>.<ask>`:

| Gate / ask | Options |
|---|---|
| `ask-user` / `environment` | edited, retry, skip, abort |
| `ask-user` / `fix-ineffective` | extra-fix, edited, retry, skip, replan |
| `ask-user` / `cycles-exhausted` | extra-fix, edited, skip, replan, abort |
| `ask-user` / `agent-failed` | retry, edited, skip, replan, abort |
| `ask-user` / `task-too-big` | replan, skip, abort |
| `ask-user` / `run-paused` | retry, replan, abort |
| `ask-user` / `merge-conflict` | retry-merge, retry, skip, abort |
| `ask-user` / `merge-failed` | retry-merge, skip, abort |
| `ask-user` / `worktree` | retry, skip, abort |
| `ask-user` / `setup-failed` | retry, skip, abort |
| `ask-user` / `start-failed` | replan, abort |
| `final-ask-user` / `environment` | edited, accept, abort |
| `final-ask-user` / `cycles-exhausted` | extra-fix, edited, accept, replan, abort |
| `final-ask-user` / `agent-failed` | extra-fix, edited, accept, abort |
| `final-ask-user` / `rejected` | extra-fix, edited, replan, abort |
| `final-ask-user` / `merge-conflict` | edited, abort |
| `final-ask-user` / `setup-failed` | edited, abort |
| `approve-final` | approved, rejected |

Semantics: `retry` re-implements in a **fresh worktree** (`failures` stays; the orchestrator may step up the tier);
`extra-fix` adds exactly 1 to `fix-limit` (or `cycles.final-limit`), logged as an `approval` event; `edited` = the user
fixed files in the named worktree (for `final-ask-user`: the `final` worktree), nothing is re-spawned, `checks` run again; `retry-merge` = the user resolved the
conflict; `skip` marks the task and its dependants `skipped` and removes their worktrees (`approve-final` lists them).
Before every pause the task (or run) is `escalated` / `waiting-user` and **one** message is sent (template in
`retries.yaml`).

## Stage table

Paths relative to `.orchiestra/runs/<run>/` unless starting with `.orchiestra/`. Every spawn passes `--output`.

| Stage | Agent / gate | Inputs | Outputs | Outcomes → next |
|---|---|---|---|---|
| `start` | orchestrator (inline) | `plans/<epic>/epic.md`, `tasks/*.md` | task table in state | ok/resumed→dispatch · fail→ask-user `start-failed` (unapproved epic, dependency cycle, unknown depends-on, overlapping files without dependency, missing `orch/<run>` or `run-base`) |
| `dispatch` | orchestrator (inline) | state, `decomposition.yaml` parallelism | worktrees created (+ `checks.setup`, `worktree.link`), batch launched | setup-failed→ask-user `setup-failed` · ok→implement · wait→dispatch · none-left→final-checks · stuck→ask-user `run-paused` · fail→ask-user `worktree` |
| `implement` (per task) | task-implementer; hook `pre-task` | `packs/task-implementer-{task}.md` | `results/{task}.json` | ok→review · fail→validate · setup-failed→ask-user |
| `review` (per task) | review-orchestrator, scope `task` | task file, results, task diff in worktree | `reviews/{task}-summary.md`, `reviews/{task}-<reviewer>.md` | pass/fail→checks |
| `checks` (per task) | script gate, hooks `post-task` (default lint, typecheck, test) run in the worktree | `.checks` commands | `logs/{task}-<hook-id>.log` | ok→validate · fail→diagnose |
| `diagnose` (per task) | log-analyzer (one spawn for all failing logs) | `logs/{task}-*.log`, `results/{task}.json` | `analysis/{task}-<hook-id>.json` (`--output analysis/{task}-*.json`) | ok→validate |
| `validate` (per task) | orchestrator (inline), `task-validation` | result ok AND blocking hooks 0 AND verdict pass | decision event | pass→merge · fix→fix · rerun-checks→checks · retry→implement · accept-with-notes→merge · ask-user→ask-user |
| `fix` (per task) | fix-agent; counter `tasks.<T>.cycles` | `reviews/{task}-summary.md` (blocker+major), `analysis/{task}-*.json` (owner fix/implementer), task file | `results/{task}-fix-{n}.json` (fixed / not-fixed / disputed) | ok→re-review · fail→validate |
| `re-review` (per task) | review-orchestrator, scope `fixed-findings` | reviewers with open blocker/major + fix diff | new `## Revision r<n>` in summary, `reviews/{task}-<reviewer>-r{n}.md` | pass/fail→checks |
| `merge` (per task) | script gate `orch-worktree merge {run} {task}` | task worktree | commit `<T>: <title>`, merge into `orch/<run>` | ok→task-done · conflict/fail→ask-user |
| `task-done` (per task) | orchestrator (inline); hook `post-review` (non-blocking) | — | `orch-worktree remove`, status `done` | ok→dispatch |
| `ask-user` | gate: user | `escalation`, task id, evidence | decision | see options table |
| `final-checks` | script gate, hooks `post-epic` (default build, test-epic) in the `final` worktree, created on the first entry | `.checks` | `logs/epic-<hook-id>.log` | ok→final-review · fail→final-diagnose · setup-failed→final-ask-user |
| `final-diagnose` | log-analyzer | `logs/epic-*.log` | `analysis/epic-<hook-id>.json` | ok→final-review |
| `final-review` | review-orchestrator, scope `epic` (final-reviewer + `review.final-reviewers`), cwd `final` | plan, all results, `git diff <run-base>` in the final worktree | `reviews/final-summary.md` | pass/fail→final-validate |
| `final-validate` | orchestrator (inline), `final-validation` | post-epic hooks + final verdict | decision event | pass→approve-final · fix→final-fix · accept-with-notes→approve-final · ask-user→final-ask-user |
| `final-fix` | fix-agent, one spawn per affected task, sequential, **in the `final` worktree** (`--task final`, no task worktrees); counter `cycles.final-fix` | final findings mapped to tasks by file | `results/epic-fix-{n}-{task}.json` | ok→final-checks · fail→final-ask-user |
| `final-ask-user` | gate: user | — | decision | extra-fix→final-fix · edited→final-checks · accept→approve-final · replan/abort→end |
| `approve-final` | gate: user (skipped if `approval.final` false) | verdict, open minors, skipped tasks, branch `orch/<run>` | approval event | approved→integrate · rejected→final-ask-user |
| `integrate` | script gate `orch-worktree merge {run} final` | `final` worktree | final fixes committed into `orch/<run>`; worktree removed | ok→memory-update · conflict/fail→final-ask-user |
| `memory-update` | memory-manager | epic.md, results, review summaries, analysis, decision events | `results/memory.md` | ok/fail→retrospective |
| `retrospective` | flow-improver | `events.jsonl`, `state.json` | `.orchiestra/proposals/<date>-<slug>.md` | ok/fail→end (status done; the user is told to merge `orch/<run>`) |

Names of context files: handoffs `handoffs/<role>[-<task>]-<n>.md`; packs `packs/<role>-<task>.md` (e.g.
`packs/task-implementer-T-003.md`, `packs/review-security-T-003.md`) or `packs/<role>.md`.

## Typical run (sequence)

Two independent tasks. T-001 passes first time; T-002 gets a major review finding, fixed in one cycle.

```mermaid
sequenceDiagram
    autonumber
    actor U as User
    participant IO as implementation-orchestrator (t1)
    participant ST as orch-state / events.jsonl
    participant H as herdr (hc)
    participant G as orch-worktree (git)
    participant TI as task-implementer
    participant RO as review-orchestrator
    participant RV as reviewers
    participant HK as run-project-check.sh
    participant FX as fix-agent
    participant MM as memory-manager

    U->>IO: /orch-implement E-001
    IO->>ST: orch-state new implementation e-001 --epic E-001 --tasks T-001,T-002
    Note over ST,G: creates branch orch/run and records run-base
    IO->>H: hc label t1 orch.workflow=implementation orch.role=implementation-orchestrator
    IO->>ST: stage start, then dispatch, decision decomposition parallelism batch of 2
    IO->>G: orch-worktree create run T-001 and T-002
    G-->>IO: worktrees under worktree.dir on orch-task/run/T-00x, checks.setup run (hook event setup), links made, base-ref recorded
    par T-001 and T-002 (batch cap from limits.max-parallel)
        IO->>H: orch-spawn task-implementer --task T-001 --output results/T-001.json
        IO->>H: orch-spawn task-implementer --task T-002 --output results/T-002.json
    end
    Note over H: hc run --bg --outlive-parent --cwd worktree, claude --agent orch-task-implementer --permission-mode auto
    IO->>ST: event spawn x2 and tasks.T-00x.agent-terminal, status running
    IO->>H: hc wait --children any
    TI-->>IO: hc send t1 "done .../results/T-001.json"
    IO->>H: orch-reap run --terminal addr recorded in tasks.T-001.agent-terminal
    IO->>H: orch-spawn review-orchestrator --task T-001 --stage review
    RO->>H: orch-spawn review-code-quality, review-tests (cwd worktree)
    RV-->>RO: done reviews/T-001-review-*.md
    RO-->>IO: done reviews/T-001-summary.md, verdict pass
    IO->>HK: post-task hooks lint, typecheck, test in the T-001 worktree
    HK-->>IO: exit 0 x3, IO logs hook events
    IO->>ST: decision task-validation pass
    IO->>G: orch-worktree merge run T-001 (commit T-001 title, merge into orch/run)
    G-->>IO: exit 0
    IO->>G: orch-worktree remove run T-001, status done
    TI-->>IO: done results/T-002.json
    IO->>H: review-orchestrator for T-002, summary verdict fail with 1 major
    IO->>HK: checks in the T-002 worktree, all exit 0
    IO->>ST: decision task-validation fix-cycle (cycles 0 below fix-limit 1)
    IO->>ST: orch-state incr tasks.T-002.cycles
    IO->>H: orch-spawn fix-agent --task T-002 --output results/T-002-fix-1.json
    FX-->>IO: done results/T-002-fix-1.json
    IO->>H: review-orchestrator scope fixed-findings, report suffix -r1, verdict pass
    IO->>HK: checks again, pass
    IO->>G: merge T-002, no conflict, then remove
    IO->>ST: dispatch reports none-left, stage final-checks
    IO->>G: orch-worktree create run final (first final-checks entry, setup and links like a task)
    IO->>HK: post-epic hooks build, test-epic in the final worktree
    IO->>H: orch-spawn review-orchestrator --stage final-review (scope epic)
    RO-->>IO: done reviews/final-summary.md, verdict pass
    IO->>U: gate approve-final (verdict, open minors, branch orch/run)
    U-->>IO: approved
    IO->>G: integrate: orch-worktree merge run final, then remove
    IO->>H: orch-spawn memory-manager, then flow-improver (--stage retrospective)
    IO->>ST: status done
    IO->>U: done, merge branch orch/run into your branch when ready
```

Messages a child can send its parent instead of `done`: `blocked <reason>`, `question <qa-path>`, `handoff <path>`;
the parent can answer a question with `answer <a-path>` — see [herdr.md](../herdr.md).
