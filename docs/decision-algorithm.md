# Decision algorithm

Orchestrators never decide ad hoc. Every non-trivial choice is a **policy lookup**: read
`orch-config get policies/<name>.yaml`, evaluate rules top to bottom, **first match wins** (except where
`accumulate: true`), act, and log a `decision` event:

```bash
orch-state event <run> decision --stage <stage> --task <T> \
  --data '{"policy":"retries","rule":"fix-cycle","then":{"action":"fix"},"why":"..."}'
```

The one exception is `routing.yaml`: it is **guidance**, not rules — the orchestrator judges the tier only when `routing.judgement` is `on` (§1).

Five policies make up one pipeline. The `when` expression language (comparisons, `and/or/not`, `in [..]`,
`paths any-match|all-match [globs]`) is shared by the rule policies. Two reference forms:
`limits.<key>` = the `limits` block of the same policy file (thresholds live **only** there, so overriding `limits` moves
every rule), and `config.<path>` = the effective `orchiestra.json` (e.g. `config.limits.max-parallel`). Every policy has a
`defaults:` map: an input the orchestrator cannot supply takes its default (e.g. `risk: medium`, `failures: 0`);
an input with neither value nor default makes its comparison false. Never guess a value.

| Policy | Question it answers | Evaluated by | When |
|---|---|---|---|
| `decomposition.yaml` | Is this task too big? How to split? May these run in parallel? | task-designer / task-validator (size), orchestrator (parallelism) | planning; every `dispatch` |
| `routing.yaml` | Which model tier for this spawn? (guidance, judged only when `routing.judgement` is `on`) | task-designer (per task), orchestrators | before every `orch-spawn` (`on`) |
| `review.yaml` | Which reviewers run, and what verdict? | review-orchestrator | `review`, `re-review`, `final-review` |
| `context.yaml` | When to hand off (one token limit) | every agent for itself | stage boundaries / while working |
| `retries.yaml` | After a failure: retry, fix, escalate or ask the user? | orchestrators | `validate`, `final-validate`, any agent failure |

## One decision diagram

```mermaid
flowchart TD
    T["task from plan<br/>files, read-files, ACs, risk"] --> D1{"bigger than standard<br/>or > 2 modules?"}
    D1 -->|"yes: module / layer /<br/>tests|impl / AC clusters"| T2["new smaller tasks<br/>(or, if no cut works, deep)"]
    T2 --> D1
    D1 -->|no| P{"parallelism: ready tasks,<br/>no dep path, disjoint files,<br/>no serial path, batch cap"}
    P --> R{"choose tier<br/>(routing guidance)"}
    R -->|"tier"| S["orch-spawn task-implementer<br/>with context pack (context.packs)"]
    S --> C{"context limit<br/>(default 120k tokens):<br/>worker hands off"}
    C -->|"handoff 1–2 of the chain"| S
    C -->|"3rd handoff (> max-handoffs 2): context-exhausted"| STOP["run stops (blocked)"]
    C -->|done| RV{"review.yaml<br/>base set + matching rules,<br/>cap max-reviewers"}
    RV --> CH["post-task hooks in the task worktree<br/>lint, typecheck, test"]
    CH --> V{"retries.task-validation<br/>first match"}
    V -->|pass| DONE(["merge into orch/run, task done"])
    V -->|"fix and cycles under fix-limit"| FX["fix-agent (cycles +1)<br/>tier judged again"]
    FX --> RV
    V -->|"retry (agent-failure rule-set)"| R
    V -->|"flaky and flaky-reruns under 1"| CH
    V -->|"only minors left: accept-with-notes"| DONE
    V -->|"needs-user, same-failure,<br/>cycles-exhausted, run-is-sick"| AU([ask-user: escalated,<br/>one message, options per ask])
    AU -->|"retry / extra-fix / edited / skip / replan / abort"| V
```

## 1. Routing tiers (`routing.yaml`)

Routing is a **recommendation**, not a rule engine. `routing.yaml` says what each tier is for (`fast`: mechanical or
retrieval work; `standard`: normal feature/bugfix work and most reviews; `deep`: design, ambiguous or cross-cutting,
hard-to-undo work), which signals to weigh (size, complexity, ambiguity, reversibility, prior failures), a default
(`standard` when unsure) and a few examples. The switch `routing.judgement` in `orchiestra.json` selects one of two separate chains:

- `on`: the orchestrator judges every spawn's tier from `routing.yaml`; task and agent frontmatter `tier` are not
  consulted. It logs `{"policy":"routing","tier":"<t>","why":"<one line>"}`.
- `off` (default): no judgement. Task frontmatter `tier` (the task-designer's judgement from `routing.yaml` guidance) > agent frontmatter `tier` > `standard`.
  A retry passes one tier above the failed attempt, logged as a `routing` event.

An explicit `--tier` from the user wins in both modes. A wrong
pick now and then is acceptable — re-run with an explicit `--tier`. The tier maps to a model through
`runtimes/<runtime>.json` (`claude-code`: haiku / sonnet / opus).

## 2. Split / merge / parallelism (`decomposition.yaml`)

Guidance, judged by the task-designer and checked by the task-validator. One task = one agent session.
**Tier**: `fast` — simple work in 1 module and a few files (≈ ≤ 50k implementer tokens) · `standard` — one coherent
change in ≤ 2 modules (≈ ≤ 100k) · `deep` — only when no cut below works, with the reason in Implementation notes.
`risk: high` iff a risk-trigger applies (auth/permissions, money, data delete/migration, public API/CLI contract, concurrency).

**Split order** (bigger than standard or > 2 modules; first cut that fits): module (shared contract first) → layer
(data→service→api→ui) → tests|implementation (failing-test task, then the task that makes them pass) → AC clusters (≤ 4).
**Merge**: a one-file task with its single same-module dependency folds into it when the result stays standard.

**Tests** (per AC, first match; `verify: <level>: <test|command>`): docs/config → `none` · refactor → `existing`
· bugfix → regression test first (integration) · user-visible cross-layer flow + risk high + e2e harness exists →
`e2e` (≤ 1 per flow per epic) · pure logic with ≥ 4 input classes → `unit` · new test infra needed, 1 file, risk low →
`none:cost` · otherwise `integration` through the public entry point. Tests assert behaviour, never mocks or getters.

**Parallelism** (at `dispatch`): ready tasks, sorted by id, fill a batch greedily (each task has its own worktree and is
merged into `orch/<run>` at `merge`). Ready tasks never depend on each other, and overlapping `files` without a
dependency edge are refused at `start`, so dispatch only checks: a task touching a serial path (lockfiles,
`package.json`, `pyproject.toml`, migrations, `schema.*`, `.github/**`, `Dockerfile`, …) runs alone; then accumulating
caps, lowest wins: `high-risk-alone` 1 (merged alone so a conflict or revert never involves other tasks) ·
`migrations-alone` 1 · `retry-alone` (`failures` ≥ 1) 1; default `config.limits.max-parallel` (3).

## 3. Handoff (`context.yaml`)

One limit per agent, in tokens: `orchiestra.json` `context.per-agent.<id>` → `context.handoff-at-tokens` →
**120000**. A project overrides either in `.orchiestra/orchiestra.json`. `orch-spawn` exports it as `ORCH_CONTEXT_LIMIT`.
Agents do not track tokens: the `context-limit` PostToolUse hook measures the real size from the transcript and, at the limit, injects the full handoff procedure (exact path and commands; again every +10k tokens); `log-compaction` (PreCompact) logs a `cli-compaction` event when the runtime auto-compacts anyway (the hook fired too late).

Every agent, orchestrators included, only hands off; nobody compacts. `handoff` means: write `handoffs/<role>[-<task>]-<n>.md`, send `handoff <path>` to the parent (never `blocked …`) and stop.
The **parent** runs `orch-state handoff <run> <agent> [--task T]`: up to `context.max-handoffs` (2) per worker chain it
re-spawns the same agent (`orch-spawn --from-handoff <path>`) with the handoff in its pack; one more handoff stops the run
(state `blocked`, `context-exhausted <agent>`; the orchestrator kills its children and tells the launcher). Orchestrators hand off the same way: their parent is the
launcher (the `orch-plan` / `orch-implement` skill session), which respawns them with `--from-handoff`; not counted. Handoff ≤ 80 lines, Q&A answer
≤ 60 lines. `packs`
lists exactly what each role's context pack (`packs/<role>-<task>.md`, or `packs/<role>.md`, Q&A
`packs/code-researcher-qa-<n>.md`) includes and, bindingly, what it must **never** include (e.g.
implementer never sees other tasks' diffs; reviewers never see implementer reasoning or each other's reports).

## 4. Retries and escalation (`retries.yaml`)

Limits (re-entry counts; `max-cycles` is the maximum number of **re**-entries): clarification 2, plan-gate 3,
task-validation 1 (= at most 2 revisions per validation loop), task-gate 3, agent-retries 1, flaky-reruns 1,
max-escalated-tasks 2, report timeout 15/30/45 min (fast/standard/deep; silence = `no-report`). Input defaults:
`failure-kind none, owner none, result-status ok, verdict none`, all counts 0, `fix-limit = config.limits.fix-cycles-per-task`,
`final-limit = config.limits.final-review-cycles`. Rule-sets (first match wins):

- `agent-failure` (blocked / crash / no-report, never a graph edge): `run-is-sick`
  (`run-escalations` or `consecutive-task-failures` ≥ `limits.max-escalated-tasks` → ask-user `run-paused`) →
  `crash-once` (crash/no-report, failures ≤ agent-retries →
  `retry` same tier) → `blocked-once` (`retry` with escalated tier and the blocked reason / researcher answer) → default
  ask-user `agent-failed`. `retry` is a same-stage re-run and not a counted re-entry.
- `task-validation` (stage `validate`): `pass` → `implementer-failed` (runs `agent-failure`; its `retry` becomes outcome
  `retry`) → `needs-user` (owner user → `environment`) → `flaky` (rerun checks once, no fix cycle consumed) →
  `same-failure-again` (same failure and `fix-cycles ≥ 1` → `fix-ineffective`) → `fix-cycle` (`fix-cycles < fix-limit`) →
  `only-minors-left` (no open blocker/major, not a check failure → accept-with-notes) → default ask-user `cycles-exhausted`.
- `final-validation`: pass → needs-user → `final-fix` (`final-cycles` = `cycles.final-fix` below `final-limit` = `cycles.final-limit`; fixes edit the `final` worktree directly) → only-minors-left → ask-user.

Planning loops no longer have a rule-set: the workflow's `max-cycles: retries:<limit>` plus `next.exhausted` send the run to
`ask-user` with ask `limit-reached`, `validation-exhausted` or `task-gate-exhausted`.

Defaults from `orchiestra.json`: `fix-cycles-per-task: 1`, `final-review-cycles: 1`; they initialise
`tasks.<T>.fix-limit` and `cycles.final-limit`. Which options a user gate offers is a single table,
`retries.yaml` → `ask-user.options.<workflow>.<gate>.<ask>` (always a subset of the gate's `next`; full lists in
[flows/planning.md](flows/planning.md) and [flows/implementation.md](flows/implementation.md)), plus one message template.
Semantics: `retry` resets nothing (failures stay; the orchestrator may step up the tier); `extra-fix` adds exactly 1 to `fix-limit` (or
`cycles.final-limit`), logged as an `approval` event; `continue` sets `cycles.<stage>-limit = count + 1` and re-enters the
stage; `skip` skips the task and its dependants; `edited` re-runs validation after the user changed files.

## 5. Reviewer selection (`review.yaml`, `accumulate: true`)

1. Base set: `scope: task` → `review.task-reviewers` (`review-code-quality`, `review-tests`); `scope: epic` →
   `final-reviewer` + `review.final-reviewers` (architecture, security, performance); `scope: fixed-findings` →
   only reviewers with an open blocker/major (steps 2–4 skipped).
2. Task frontmatter `reviewers:` replaces the set (rules may still add, never remove security).
3. Apply **every** matching rule (`add`, then `remove`): `security-paths` (+security) · `high-risk`
   (+security, +architecture) · `cross-module` (modules ≥ 2 or refactor/migration → +architecture) ·
   `data-and-hot-paths` (+performance) · `big-diff` (lines > 400 → +architecture) · `docs-only` (−tests,
   −performance, −security) · `tests-only` (−performance, +tests) · `tiny-low-risk` (≤ 20 lines docs/config, low
   risk → −tests, −architecture, −performance).
4. Cap at `max-reviewers` (task 4, fixed-findings 4, epic 5), dropping lowest priority first
   (`final-reviewer > security > architecture > tests > code-quality > performance`).

`paths` are the changed files in the task worktree (`git diff --name-only <base-ref>` + untracked); at epic scope
`git diff --name-only <run-base>..orch/<run>`. For routing, `role` of a reviewer is its concrete id (`review-security`).

Aggregation: findings need `file:line` evidence (else dropped); dedupe within 3 lines / same category; higher
severity wins on conflict (the other is marked `disputed`). Verdict: **fail** if ≥ 1 open blocker or major, else
**pass** (minor/nit become follow-ups).

## Worked example 1 — split, route, select reviewers

Task "OAuth login": `type: feature`, `risk: high` (trigger: auth), 9 files (`src/auth/*` ×4 + 1 test,
`src/api/routes/*` ×3 + 1 test), 5 read-files, 5 ACs, 2 modules.

1. **Split?** 9 files, 5 ACs and high risk across 2 modules is more than one standard session → split, first cut
   `module` (shared contract first). Result: **T-001** `src/auth` (5 files, 3 ACs, risk high) and **T-002** `src/api`
   (4 files, 2 ACs, risk medium), T-002 `depends-on: T-001`. Tests: both `integration` (no e2e harness in research).
2. **Parallel?** T-002 depends on T-001, so it is not ready until T-001 is merged → batch of one. T-001 runs in worktree
   `<worktree.dir>/<project>/<run>/T-001` (default `~/.cache/orchiestra/worktrees`, outside the project; `checks.setup` runs
   there first) and is merged into `orch/<run>` before T-002's worktree is created from the new tip.
3. **Tier for T-001**: `standard`, not `deep` — subtle auth work, but one module that fits one agent. `high-risk-alone`: batch-cap 1.
4. **Tier for T-002**: `standard` — ordinary route work in one module.
5. **Reviewers for T-001** (180 lines changed, 1 module): base `[code-quality, tests]`; `security-paths` ✓
   (`**/auth/**`) +security; `high-risk` ✓ +security (already), +architecture → 4 reviewers = `max-reviewers.task`
   (4) → none dropped. The review-orchestrator judges `review-security` deep ("auth diff"), the rest standard.

## Worked example 2 — failure, fix cycle, escalation

T-002 (medium risk, standard tier, 2 files, lines-changed 120, `src/api/routes/login.ts`), limits: `fix-limit` 1.

1. Reviewers: base `[code-quality, tests]` + `security-paths` (`**/api/**`, `**/routes/**`) → `[code-quality, tests,
   security]` (3 ≤ cap 4). `review-security` reports 1 **major** with `file:line` evidence → verdict **fail**.
2. `checks` (lint, typecheck, test) all exit 0. `validate` → `task-validation`: `pass` ✗ (verdict fail) →
   `implementer-failed` ✗ → `needs-user` ✗ → `flaky` ✗ → `same-failure-again` ✗ → **`fix-cycle` ✓** (cycles 0 < 1) → `fix`.
3. `orch-state incr tasks.T-002.cycles` (now 1); `fix-agent` tier: one major finding in a small diff → `standard`. It returns
   `fixed`, `re-review` (scope `fixed-findings`) runs only `review-security`; the major is still open; checks pass.
4. `validate` again with `fix-cycles` 1: `same-failure-again` ✗ (no failing check repeated) → `fix-cycle` ✗ (1 < 1 false) → `only-minors-left` ✗ (open-majors 1) → default
   **ask-user `cycles-exhausted`**. Task `escalated`, run `waiting-user`, options `[extra-fix, edited, skip, replan, abort]`.
5. User answers `extra-fix` → `tasks.T-002.fix-limit` becomes 2, logged as `approval`; `cycles` → 2. The orchestrator
   steps the fix-agent one tier up after the failed fix → **deep** ("same finding survived a standard fix"). The fix succeeds,
   re-review passes, checks pass → `pass` → `task-done`. Had it failed again, `fix-cycles` 2 ≥ `fix-limit` 2 would reach
   `cycles-exhausted` again — the user, not the loop, decides.
