# Implementation flow

Source of truth: [`config/workflows/implementation.yaml`](../../config/workflows/implementation.yaml), driven by
`orch-implementation-orchestrator` (spawned by the launcher skill `/orch-implement <epic>`, which relays gates to the user). Interactive version with a worked example:
[`implementation.html`](implementation.html). Execution rules, counters, the
child-message vocabulary and `end-status` are defined once in the header of
[`planning.yaml`](../../config/workflows/planning.yaml) and summarised in [planning.md](planning.md); they apply here
unchanged (`blocked` / crash / no report / `handoff` / `question` are handled by `retries.yaml` `agent-failure`, never by
a graph edge). Stages marked **per task** run once per task. Tasks run **one at a time**: `dispatch` picks the
lowest-id pending task whose `depends-on` are all done, and the next task starts only after the previous one is done.

## Isolation: one git worktree per task

```text
user branch ──(HEAD at start = run-base)──┐
                                          ▼
 orch/<run>  integration branch, created by `orch-state new implementation` (not checked out)
   ├─ orch-task/<run>/T-001  worktree <worktree.dir>/<project>/<run>/T-001   ← dispatch: orch-worktree create
   ├─ orch-task/<run>/T-002  worktree <worktree.dir>/<project>/<run>/T-002
   ├─ baseline               worktree <worktree.dir>/<project>/<run>/baseline ← once, before dispatch; removed after the run
   └─ final                  worktree <worktree.dir>/<project>/<run>/final   ← epic review / checks / final-fix
```

`worktree.dir` comes from `orchiestra.json` (default `${XDG_CACHE_HOME:-~/.cache}/orchiestra/worktrees`), so worktrees live
**outside** the project tree (also `_integration`, used by the merge script, and its lock). Agents never hard-code the
path: they use `tasks.<T>.worktree` / `orch-worktree path <run> <T>`.

- `orch-worktree create <run> <T>` (at `dispatch`, idempotent) branches from the **current** `orch/<run>` tip and records
  `tasks.<T>.base-ref` and `tasks.<T>.worktree`. Implementer, skill-reviewers, fix-agent, `diagnose` and post-task checks all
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
- **Baseline.** Once per run, before the first `dispatch`, stage `baseline` creates the pseudo-task worktree `baseline`
  from `orch/<run>`, runs the `post-task` hooks on that clean tree (`orch-baseline run`, which logs their `hook` events)
  and removes it. A recorded result is reused on resume; `checks.baseline: false` gives `disabled`. Failing hook ids stop
  at the user gate `baseline-failing`: `continue` ignores them for this run, `fix-first` has one named task fix them,
  `abort` ends the run (status `aborted`).
- Agents **never commit**. At stage `merge` the script `orch-worktree merge <run> <T>` commits `<T>: <title>` in the
  worktree and merges it `--no-ff` into `orch/<run>`: exit 0 merged · **exit 3 conflict** (merge aborted → ask-user
  `merge-conflict`) · 1 other error (`merge-failed`). It is idempotent; `task-done` then runs `orch-worktree remove`.
- **Final phase, one model.** The pseudo-task worktree `final` is created at the **first** `final-review` (from the
  `orch/<run>` tip after the last task merge; recorded under `state.final.{worktree,base-ref,merge-commit}`, not
  `state.tasks`; `orch-spawn --task final|epic` takes `cwd` from it). `final-review`, `final-review-fix`, `final-checks`, `final-diagnose` and
  `final-fix` all run in it with cwd = `final`. Final fixes edit that worktree **directly** — no per-task worktrees — and
  the only counter is `cycles.final-fix` (limit `cycles.final-limit`; there is no `cycles.final`). Epic diff =
  `git -C <final worktree> diff <run-base>` + untracked (= `git diff <run-base>..orch/<run>` before any final fix).
  `integrate` = `orch-worktree merge <run> final` (commits the fixes, merges into `orch/<run>`) after `approve-final`.
- **The user merges `orch/<run>` into their branch** when the run ends — the system never touches the user's branch.
  (Git cannot hold refs `orch/<run>` and `orch/<run>/<T>` together, hence the `orch-task/` prefix for task branches.)
- Worktrees contain only committed files, but this no longer matters for agents: `orch-spawn` passes the **effective**
  agent (system + project patches) inline with `--agents`, so project overrides apply in any worktree and without a
  project render.
- The orchestrator is the **single logger of `hook` events** for post-task / post-epic checks (except the baseline run) (one event per hook:
  `{id, exit, blocking, log}`); `run-project-check.sh` never logs.

## Stage graph

```mermaid
flowchart TD
    start["start<br/>implementation-orchestrator (inline)"]
    baseline{{"baseline (once per run)<br/>gate: script, hooks: post-task<br/>orch-baseline run"}}
    baseline_failing{{"baseline-failing<br/>gate: user<br/>continue, fix-first, abort"}}
    dispatch["dispatch<br/>inline: next ready task<br/>orch-worktree create"]
    implement["implement (per task, cwd worktree)<br/>task-implementer<br/>hooks: pre-task"]
    review["review (per task)<br/>skill-reviewer per review.task step/round<br/>(inline loop, pointer tasks.T.review)"]
    review_fix["review-fix (per task)<br/>fix-agent for the failing step"]
    checks{{"checks (per task)<br/>gate: script, hooks: post-task"}}
    diagnose["diagnose (per task)<br/>log-analyzer"]
    triage["triage (per task)<br/>inline, retries.yaml task-triage"]
    fix["fix (per task)<br/>fix-agent<br/>counter tasks.T.cycles"]
    merge{{"merge (per task)<br/>gate: script<br/>orch-worktree merge"}}
    task_done["task-done (per task)<br/>inline: orch-worktree remove<br/>hooks: post-review"]
    ask_user{{"ask-user<br/>gate: user (escalation.ask)"}}

    final_review["final-review (cwd final, created on first entry)<br/>step 0 final-reviewer, then skill-reviewer per review.final step"]
    final_review_fix["final-review-fix<br/>fix-agent for the failing step"]
    final_checks{{"final-checks (cwd final)<br/>gate: script, hooks: post-epic"}}
    final_diagnose["final-diagnose<br/>log-analyzer"]
    final_triage["final-triage<br/>inline, retries.yaml final-triage"]
    final_fix["final-fix (cwd final)<br/>fix-agent per affected task, edits final directly<br/>counter cycles.final-fix"]
    final_ask{{"final-ask-user<br/>gate: user"}}
    approve_final{{"approve-final<br/>gate: user<br/>skip-if not approval.final"}}
    integrate{{"integrate<br/>gate: script<br/>orch-worktree merge run final"}}
    memory_update["memory-update<br/>memory-manager"]
    end_([end])

    start -->|ok| baseline
    start -->|resumed| baseline
    start -->|fail| ask_user

    baseline -->|ok| dispatch
    baseline -->|disabled| dispatch
    baseline -->|failing| baseline_failing
    baseline -->|fail| ask_user
    baseline_failing -->|continue| dispatch
    baseline_failing -->|fix-first| dispatch
    baseline_failing -->|"abort (status aborted)"| end_

    dispatch -->|ok| implement
    dispatch -->|none-left| final_review
    dispatch -->|stuck| ask_user
    dispatch -->|fail| ask_user
    dispatch -->|setup-failed| ask_user

    implement -->|ok| review
    implement -->|fail| triage
    implement -->|setup-failed| ask_user
    review -->|fail| review_fix
    review -->|"next (advance step/round)"| review
    review -->|done| checks
    review_fix -->|ok| review
    review_fix -->|unresolved| ask_user
    review_fix -->|fail| ask_user
    checks -->|ok| triage
    checks -->|fail| diagnose
    diagnose -->|ok| triage

    triage -->|pass| merge
    triage -->|fix| fix
    triage -->|rerun-checks| checks
    triage -->|retry| implement
    triage -->|ask-user| ask_user

    fix -->|ok| checks
    fix -->|fail| triage

    merge -->|ok| task_done
    merge -->|conflict| ask_user
    merge -->|fail| ask_user
    task_done -->|ok| dispatch

    ask_user -->|retry| implement
    ask_user -->|extra-fix| fix
    ask_user -->|edited| checks
    ask_user -->|continue| review
    ask_user -->|retry-merge| merge
    ask_user -->|skip| dispatch
    ask_user -->|"replan (status replan)"| end_
    ask_user -->|"abort (status aborted)"| end_

    final_review -->|fail| final_review_fix
    final_review -->|"next (advance step/round)"| final_review
    final_review -->|done| final_checks
    final_review -->|setup-failed| final_ask
    final_review_fix -->|ok| final_review
    final_review_fix -->|unresolved| final_ask
    final_review_fix -->|fail| final_ask
    final_checks -->|ok| final_triage
    final_checks -->|fail| final_diagnose
    final_diagnose -->|ok| final_triage
    final_triage -->|pass| approve_final
    final_triage -->|fix| final_fix
    final_triage -->|ask-user| final_ask
    final_fix -->|ok| final_checks
    final_fix -->|fail| final_ask
    final_ask -->|extra-fix| final_fix
    final_ask -->|edited| final_checks
    final_ask -->|continue| final_review
    final_ask -->|accept| approve_final
    final_ask -->|replan| end_
    final_ask -->|abort| end_
    approve_final -->|approved| integrate
    approve_final -->|rejected| final_ask
    integrate -->|ok| memory_update
    integrate -->|conflict| final_ask
    integrate -->|fail| final_ask
    memory_update -->|ok| end_
    memory_update -->|fail| end_
```

Note there is no `exhausted` edge on `fix` / `final-fix`: the bound is checked by `retries.yaml` **before** the stage is
entered (`fix-cycle` needs `tasks.<T>.cycles < tasks.<T>.fix-limit`; `final-fix` needs `cycles.final-fix <
cycles.final-limit`), so a task that is out of cycles goes `triage → ask-user` instead.

Task status: `pending → running → review → fixing (review-fix) → checks → fixing → merging → done`; side states `escalated`, `skipped`,
`failed`. Per-task counters (all start at 0): `failures` (a signal for the tier choice), `cycles` (+1 on every `fix`
entry; `review-fix` does not count), `review` = `{step, round}` pointer (also `final.review`; final step 0 = final-reviewer, skill steps are 1-based indexes into `review.task` / `review.final`), `handoffs`, `fix-limit` (from `limits.fix-cycles-per-task`, `extra-fix` adds 1). Run: `cycles.final-fix`,
`cycles.final-limit` (from `limits.final-review-cycles`). Counters move only via `orch-state incr`.

**Which options a user gate offers** comes from `retries.yaml` → `ask-user.options.implementation.<gate>.<ask>`:

| Gate / ask | Options |
|---|---|
| `ask-user` / `environment` | edited, retry, skip, abort |
| `ask-user` / `fix-ineffective` | extra-fix, edited, retry, skip, replan |
| `ask-user` / `cycles-exhausted` | extra-fix, edited, skip, replan, abort |
| `ask-user` / `agent-failed` | retry, edited, skip, replan, abort |
| `ask-user` / `run-paused` | retry, replan, abort |
| `ask-user` / `merge-conflict` | retry-merge, retry, skip, abort |
| `ask-user` / `merge-failed` | retry-merge, skip, abort |
| `ask-user` / `worktree` | retry, skip, abort |
| `ask-user` / `setup-failed` | retry, skip, abort |
| `ask-user` / `start-failed` | replan, abort |
| `ask-user` / `review-unresolved` | continue, edited, skip, abort |
| `final-ask-user` / `environment` | edited, accept, abort |
| `final-ask-user` / `cycles-exhausted` | extra-fix, edited, accept, replan, abort |
| `final-ask-user` / `agent-failed` | extra-fix, edited, accept, abort |
| `final-ask-user` / `rejected` | extra-fix, edited, replan, abort |
| `final-ask-user` / `merge-conflict` | edited, abort |
| `final-ask-user` / `setup-failed` | edited, abort |
| `final-ask-user` / `review-unresolved` | continue, edited, abort |
| `approve-final` | approved, rejected |
| `baseline-failing` | continue, fix-first, abort |

Semantics: `retry` re-implements in a **fresh worktree** (`failures` stays; the orchestrator may step up the tier);
`extra-fix` adds exactly 1 to `fix-limit` (or `cycles.final-limit`), logged as an `approval` event; `continue` (at `review-unresolved`) = accept the unresolved finding and advance to the next review step; `edited` = the user
fixed files in the named worktree (for `final-ask-user`: the `final` worktree), nothing is re-spawned, `checks` run again; `retry-merge` = the user resolved the
conflict; `skip` marks the task and its dependants `skipped` and removes their worktrees (`approve-final` lists them).
Before every pause the task (or run) is `escalated` / `waiting-user` and **one** message is sent (template in
`retries.yaml`).

## Stage table

Paths relative to `.orchiestra/runs/<run>/` unless starting with `.orchiestra/`. Every spawn passes `--output`.

| Stage | Agent / gate | Inputs | Outputs | Outcomes → next |
|---|---|---|---|---|
| `start` | orchestrator (inline) | `plans/<epic>/epic.md`, `tasks/*.md` | task table in state | ok/resumed→baseline · fail→ask-user `start-failed` (unapproved epic, dependency cycle, unknown depends-on, missing `orch/<run>` or `run-base`) |
| `baseline` | script gate `orch-baseline run`, hooks `post-task`, once per run | clean tree of `orch/<run>` (worktree `baseline`) | state `baseline`, `logs/baseline-<hook-id>.log` | ok/disabled→dispatch · failing→baseline-failing · fail→ask-user `start-failed` |
| `baseline-failing` | gate: user | `orch-baseline note <run>` | `baseline.decision` (`orch-baseline decide`) | continue/fix-first→dispatch · abort→end |
| `dispatch` | orchestrator (inline) | state (next ready task, lowest id) | worktree created (+ `checks.setup`, `worktree.link`), task launched | setup-failed→ask-user `setup-failed` · ok→implement · none-left→final-review · stuck→ask-user `run-paused` · fail→ask-user `worktree` |
| `implement` (per task) | task-implementer; hook `pre-task` | `packs/task-implementer-{task}.md` | `results/{task}.json` | ok→review · fail→triage · setup-failed→ask-user |
| `review` (per task) | skill-reviewer, one spawn per `review.task` step and round (inline loop; empty list → straight to `checks`) | task file, results, task diff in worktree, `tasks.<T>.review` pointer | `reviews/{task}-s<i>-<skill>.md` (round n>1: `-r<n>`) | fail→review-fix · next→review · done→checks |
| `review-fix` (per task) | fix-agent, one spawn for the failing step's blocker/major findings; does not consume `cycles` | the step report, task file | `results/{task}-review-s<i>-r<n>.json` (fixed / not-fixed / disputed) | ok→review (next round, or next step) · unresolved/fail→ask-user `review-unresolved` |
| `checks` (per task) | script gate, hooks `post-task` (default lint, typecheck, test) run in the worktree | `.checks` commands | `logs/{task}-<hook-id>.log` | ok→triage · fail→diagnose |
| `diagnose` (per task) | log-analyzer (one spawn for all failing logs) | `logs/{task}-*.log`, `results/{task}.json` | `analysis/{task}-<hook-id>.json` (`--output analysis/{task}-*.json`) | ok→triage |
| `triage` (per task) | orchestrator (inline), `task-triage` | result ok AND blocking hooks 0 | decision event | pass→merge · fix→fix · rerun-checks→checks · retry→implement · ask-user→ask-user |
| `fix` (per task) | fix-agent; counter `tasks.<T>.cycles` | `analysis/{task}-*.json` (owner fix/implementer), task file | `results/{task}-fix-{n}.json` (fixed / not-fixed / disputed) | ok→checks · fail→triage |
| `merge` (per task) | script gate `orch-worktree merge {run} {task}` | task worktree | commit `<T>: <title>`, merge into `orch/<run>` | ok→task-done · conflict/fail→ask-user |
| `task-done` (per task) | orchestrator (inline); hook `post-review` (non-blocking) | — | `orch-worktree remove`, status `done` | ok→dispatch |
| `ask-user` | gate: user | `escalation`, task id, evidence | decision | see options table (`continue`→review) |
| `final-checks` | script gate, hooks `post-epic` (default build, test-epic, ui-verify; [`ui-verify`](../project-setup.md#ui-verify-browser-check-of-the-app) is optional: skipped unless `checks.ui-verify` is set) in the `final` worktree | `.checks` | `logs/epic-<hook-id>.log` | ok→final-triage · fail→final-diagnose |
| `final-diagnose` | log-analyzer | `logs/epic-*.log` | `analysis/epic-<hook-id>.json` | ok→final-triage |
| `final-review` | inline loop, cwd `final` (created on first entry): step 0 = built-in final-reviewer (epic acceptance criteria met, nothing unexpected), then one skill-reviewer spawn per `review.final` step and round | plan, all results, `git diff <run-base>` in the final worktree, `.final.review` pointer | `reviews/epic-final-reviewer.md`, `reviews/epic-s<i>-<skill>[-r<n>].md` | fail→final-review-fix · next→final-review · done→final-checks · setup-failed→final-ask-user |
| `final-review-fix` | fix-agent, one spawn per failing step, edits the `final` worktree directly | the failing report | `results/epic-review-s<i>-r<n>.json` | ok→final-review · unresolved/fail→final-ask-user `review-unresolved` |
| `final-triage` | orchestrator (inline), `final-triage` | post-epic hooks | decision event | pass→approve-final · fix→final-fix · ask-user→final-ask-user |
| `final-fix` | fix-agent, ONE spawn from the epic check analyses, **in the `final` worktree** (`--task final`); counter `cycles.final-fix` | `analysis/epic-*.json` | `results/epic-fix-{n}.json` | ok→final-checks · fail→final-ask-user |
| `final-ask-user` | gate: user | — | decision | extra-fix→final-fix · edited→final-checks · continue→final-review · accept→approve-final · replan/abort→end |
| `approve-final` | gate: user (skipped if `approval.final` false) | review verdicts, open minors, skipped tasks, branch `orch/<run>` | approval event | approved→integrate · rejected→final-ask-user |
| `integrate` | script gate `orch-worktree merge {run} final` | `final` worktree | final fixes committed into `orch/<run>`; worktree removed | ok→memory-update · conflict/fail→final-ask-user |
| `memory-update` | memory-manager | epic.md, results, review reports (counts only), analysis, decision events | `results/memory.md` | ok/fail→end (status done; the user is told to merge `orch/<run>`) |

Names of context files: handoffs `handoffs/<role>[-<task>]-<n>.md`; packs `packs/<role>-<task>.md` (e.g.
`packs/task-implementer-T-003.md`, `packs/skill-reviewer-T-003.md`) or `packs/<role>.md`.

## Typical run (sequence)

Two independent tasks. T-001 passes first time; T-002 gets a major review finding, fixed by one review-fix spawn.

```mermaid
sequenceDiagram
    autonumber
    actor U as User
    participant IO as implementation-orchestrator (t1)
    participant ST as orch-state / events.jsonl
    participant H as herdr (hc)
    participant G as orch-worktree (git)
    participant TI as task-implementer
    participant RV as skill-reviewer
    participant HK as run-project-check.sh
    participant FX as fix-agent
    participant MM as memory-manager

    U->>IO: /orch-implement E-001
    IO->>ST: orch-state new implementation e-001 --epic E-001 --tasks T-001,T-002
    Note over ST,G: creates branch orch/run and records run-base
    IO->>H: hc label t1 orch.workflow=implementation orch.role=implementation-orchestrator
    IO->>ST: stage start, then baseline
    IO->>HK: orch-baseline run: post-task hooks in the baseline worktree, all exit 0 (worktree removed)
    IO->>ST: dispatch: next task T-001 (one at a time)
    IO->>G: orch-worktree create run T-001
    G-->>IO: worktree under worktree.dir on orch-task/run/T-001, checks.setup run (hook event setup), links made, base-ref recorded
    IO->>H: orch-spawn task-implementer --task T-001 --output results/T-001.json
    Note over H: hc run --bg --outlive-parent --cwd worktree, claude --agent orch-task-implementer --permission-mode auto
    IO->>ST: event spawn and tasks.T-001.agent-terminal, status running
    IO->>H: hc wait --children any
    TI-->>IO: hc send t1 "done .../results/T-001.json"
    IO->>H: orch-reap run --terminal addr recorded in tasks.T-001.agent-terminal
    IO->>H: orch-spawn skill-reviewer --task T-001 --stage review (step s1, skill code-review)
    RV-->>IO: done reviews/T-001-s1-code-review.md, verdict pass
    IO->>HK: post-task hooks lint, typecheck, test in the T-001 worktree
    HK-->>IO: exit 0 x3, IO logs hook events
    IO->>ST: decision task-triage pass
    IO->>G: orch-worktree merge run T-001 (commit T-001 title, merge into orch/run)
    G-->>IO: exit 0
    IO->>G: orch-worktree remove run T-001, status done
    IO->>G: dispatch: orch-worktree create run T-002 (from the new orch/run tip)
    IO->>H: orch-spawn task-implementer --task T-002 --output results/T-002.json
    TI-->>IO: done results/T-002.json
    IO->>H: orch-spawn skill-reviewer for T-002, report verdict fail with 1 major
    IO->>H: stage review-fix: orch-spawn fix-agent --output results/T-002-review-s1-r1.json (cycles unchanged)
    FX-->>IO: done results/T-002-review-s1-r1.json (fixed)
    IO->>ST: step s1 has rechecks 0, so advance: no steps left, stage checks
    IO->>HK: checks in the T-002 worktree, all exit 0
    IO->>ST: decision task-triage pass
    IO->>G: merge T-002, no conflict, then remove
    IO->>ST: dispatch reports none-left, stage final-review
    IO->>G: orch-worktree create run final (first final-review entry, setup and links like a task)
    IO->>H: orch-spawn final-reviewer (step 0, epic acceptance criteria met, nothing unexpected)
    IO->>H: orch-spawn skill-reviewer scope epic per review.final step
    RV-->>IO: done reviews/epic-s1-ponytail-review.md, verdict pass
    IO->>HK: post-epic hooks build, test-epic, ui-verify (optional) in the final worktree
    IO->>U: gate approve-final (review verdicts, open minors, branch orch/run)
    U-->>IO: approved
    IO->>G: integrate: orch-worktree merge run final, then remove
    IO->>H: orch-spawn memory-manager (--stage memory-update)
    IO->>ST: status done
    IO->>U: done, merge branch orch/run into your branch when ready
```

Messages a child can send its parent instead of `done`: `blocked <reason>`, `question <qa-path>`, `handoff <path>`;
the parent can answer a question with `answer <a-path>` — see [herdr.md](../herdr.md).
