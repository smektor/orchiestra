# Decision algorithm

Orchestrators never decide ad hoc. Every non-trivial choice is a **policy lookup**: read
`orch-config get policies/<name>.yaml`, evaluate rules top to bottom, **first match wins** (except where
`accumulate: true`), act, and log a `decision` event:

```bash
orch-state event <run> decision --stage <stage> --task <T> \
  --data '{"policy":"routing","rule":"high-risk-writers","tier":"deep","why":"..."}'
```

Five policies make up one pipeline. The `when` expression language (comparisons, `and/or/not`, `in [..]`,
`paths any-match|all-match [globs]`) is defined once in the header of `policies/routing.yaml`. Two reference forms:
`limits.<key>` = the `limits` block of the same policy file (thresholds live **only** there, so overriding `limits` moves
every rule), and `config.<path>` = the effective `orchiestra.json` (e.g. `config.limits.max-parallel`). Every policy has a
`defaults:` map: an input the orchestrator cannot supply takes its default (e.g. `risk: medium`, `prior-failures: 0`);
an input with neither value nor default makes its comparison false. Never guess a value.

| Policy | Question it answers | Evaluated by | When |
|---|---|---|---|
| `decomposition.yaml` | Is this task too big? How to split? May these run in parallel? | task-designer / task-validator (size), orchestrator (parallelism) | planning; every `dispatch` |
| `routing.yaml` | Which model tier for this spawn? | both orchestrators | before **every** `orch-spawn` |
| `review.yaml` | Which reviewers run, and what verdict? | review-orchestrator | `review`, `re-review`, `final-review` |
| `context.yaml` | Keep going, wrap up, compact or hand off? | every agent for itself | stage boundaries / every ~10 tool calls |
| `retries.yaml` | After a failure: retry, fix, escalate or ask the user? | orchestrators | `validate`, `final-validate`, any agent failure |

## One decision diagram

```mermaid
flowchart TD
    T["task from plan<br/>files-estimate, read-files, acceptance-count,<br/>modules, layers, type, risk"] --> D1{"decomposition.limits /<br/>rules: split?"}
    D1 -->|"yes: by module / layer /<br/>criteria / test-first"| T2["new smaller tasks<br/>(strategies, merge tiny-chain)"]
    T2 --> D1
    D1 -->|no| P{"parallelism: ready tasks,<br/>no dep path, disjoint files,<br/>no serial path, batch cap"}
    P --> R{"routing.rules<br/>first match, then bounds"}
    R -->|"tier"| S["orch-spawn task-implementer<br/>with context pack (context.packs)"]
    S --> C{"context.thresholds<br/>worker: wrap-up at budget-10,<br/>handoff at budget or 85%"}
    C -->|"handoff, handoffs below 2"| S
    C -->|"handoffs reach 2: context-exhausted"| AU
    C -->|done| RV{"review.yaml<br/>base set + matching rules,<br/>cap max-reviewers"}
    RV --> CH["post-task hooks in the task worktree<br/>lint, typecheck, test"]
    CH --> V{"retries.task-validation<br/>first match"}
    V -->|pass| DONE(["merge into orch/run, task done"])
    V -->|"fix and cycles under fix-limit"| FX["fix-agent (cycles +1)<br/>routing again, with prior-failures"]
    FX --> RV
    V -->|"retry (agent-failure rule-set)"| R
    V -->|"flaky and flaky-reruns under 1"| CH
    V -->|"only minors left: accept-with-notes"| DONE
    V -->|"needs-user, same-failure,<br/>cycles-exhausted, run-is-sick"| AU([ask-user: escalated,<br/>one message, options per ask])
    AU -->|"retry / extra-fix / edited / skip / replan / abort"| V
```

## 1. Routing tiers (`routing.yaml`)

Every spawn gets **all** routing inputs from the orchestrator (`role, agent-tier, previous-tier, risk, type, files-estimate,
cross-module, prior-failures, paths, read-only`); spawns without a task (planning stages, Q&A) use the defaults for the task
fields, and nothing hard-codes `--tier`. `read-only` is *computed*: true unless the role is `task-implementer` or `fix-agent`
(writing its own output files does not count, so every planning agent is read-only). `prior-failures` =
`tasks.<T>.failures` (or `failures.<stage>`); for the fix-agent plus `tasks.<T>.cycles - 1`.

Precedence: explicit `--tier` (user or task frontmatter `tier:`) > this policy > agent default. `escalate` =
one step above `previous-tier` (or the agent tier): fast→standard→deep→deep. After the rule, **bounds** clamp:

- `max-tier`: orchestrators (planning, implementation, review) are never above `standard`.
- `min-tier`: `planning-architect` and `final-reviewer` ≥ `deep`; `review-security`, `task-validator` ≥ `standard`.

Rules in order: `repeated-failure` (prior-failures ≥ 2 → deep) · `retry-escalates` (== 1 → escalate) ·
`architect-deep` (planning-architect, final-reviewer) · `high-risk-writers` (risk high and implementer/fix-agent/
review-architecture/review-security → deep) · `security-paths` (auth, security, crypto, secret, token,
permissions, middleware globs) · `migrations` (type migration/infra) · `large-cross-module` (implementer,
cross-module and files ≥ 6) · `cheap-lookups` (read-only code-researcher/log-analyzer, not cross-module → fast) ·
`trivial-tasks` (docs/config, low risk, ≤ 3 files → fast) · `light-reviews` (quality/tests/performance reviewers,
low risk, ≤ 3 files → fast) · `memory-and-flow` (standard). Default: agent default. The tier maps to a model through
`runtimes/<runtime>.json` (`claude-code`: haiku / sonnet / opus).

## 2. Split / merge / parallelism (`decomposition.yaml`)

`estimate`: `est-tokens = 20000 + 8000 × files-estimate + 3000 × read-files` (window assumed 200 000).

Hard **limits** (violation = validator FAIL finding `size`): max-files 8, max-acceptance 7, max-modules 2,
max-layers 2, max-context-fraction 0.40 (= 80 000 tokens), min-acceptance 1.

Split rules (first match; `default: split: no`; each compares against `limits.*`): `over-context` (est-tokens >
`limits.max-context-fraction` × window → by module) · `independent-modules` (≥ 2 → module) · `many-layers` (layers >
max-layers → layer) · `too-many-files` (files > max-files → module) · `too-many-modules` (modules > max-modules → module) ·
`too-many-criteria` (criteria > max-acceptance → criteria) · `risky-and-big` (high risk and > 4 files → test-first) ·
`bugfix-without-repro` (bugfix, no test-first, medium/high risk → test-first).
`strategies` define the cuts (module: one task per module, shared contract first; layer: data→service→api→ui→infra
chain; criteria: clusters of ≤ 4 criteria; test-first: failing-test task then implementation task).
`merge: tiny-chain`: ≤ 1 file and ≤ 2 criteria folds into the task it depends on (same module, limits still hold).

**Parallelism** (at `dispatch`): ready tasks, sorted by id, fill a batch greedily; a task joins only if **all**
`require` hold — no dependency path in either direction, disjoint file sets (globs count as everything they can
match), no serial path (lockfiles, `package.json`, `pyproject.toml`, migrations, `schema.*`, `.github/**`,
`Dockerfile`, …), and batch size ≤ `config.limits.max-parallel` (3). Each task has its own git worktree, so edits and checks no longer
collide; the requirements remain because every task is merged into `orch/<run>` at `merge`, and disjoint files / no serial
paths keep those merges conflict-free. Then accumulating caps, lowest wins:
`high-risk-alone` 1 (merged alone so a conflict or revert never involves other tasks) · `migrations-alone` 1 ·
`retry-alone` (prior-failures ≥ 1) 1; default `config.limits.max-parallel`.

## 3. Compaction / handoff (`context.yaml`)

`used-pct` comes from the runtime if shown, else estimated (chars × 0.25 + 1 500/tool call + 4 000/whole-file
read, ÷ window) taking the higher value. First match wins:

| Kind | Rule | Action |
|---|---|---|
| orchestrator | used ≥ 70 | `handoff` (fresh session from state.json) |
| orchestrator | used ≥ 50 | `compact` (write `handoffs/<role>-<n>.md`, log `compaction`, re-read only the handoff) |
| worker | used ≥ 85 | `handoff` |
| worker | used ≥ budget and progress ≠ complete | `handoff` |
| worker | used ≥ budget − 10 | `wrap-up` |
| any | otherwise | `continue` |

`budget` = agent frontmatter `context-budget` (implementer 60); defaults `budget 60, kind worker, task-progress partial`.
`handoff` means: write `handoffs/<role>[-<task>]-<n>.md`, send `handoff <path>` to the parent (never `blocked …`) and stop.
The **parent** counts it (`tasks.<T>.handoffs` / `handoffs.<stage>`) and decides: below `max-handoffs-per-task` (2) it
re-spawns the same agent with the handoff in its pack; a handoff count `>= max-handoffs-per-task` (i.e. reached) is failure kind
`context-exhausted` → `retries` ask `task-too-big`. Orchestrators have no parent agent: they write the handoff, end the
session and are resumed through `orch-state resume` + the handoff (skill entry point). Handoff ≤ 80 lines, Q&A answer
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

- `agent-failure` (blocked / crash / no-report / context-exhausted, never a graph edge): `run-is-sick`
  (`run-escalations` or `consecutive-task-failures` ≥ `limits.max-escalated-tasks` → ask-user `run-paused`) →
  `context-too-small` (context-exhausted → `task-too-big`) → `crash-once` (crash/no-report, failures ≤ agent-retries →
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
Semantics: `retry` resets nothing (failures stay, so routing escalates); `extra-fix` adds exactly 1 to `fix-limit` (or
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

Task "OAuth login": `type: feature`, `risk: high`, files-estimate 7 (`src/auth/*` ×4, `src/api/routes/*` ×3),
read-files 5, 5 acceptance criteria, 2 modules, 2 layers, 0 independent modules.

1. **Split?** `est-tokens = 20000 + 8000×7 + 3000×5 = 91 000` > `limits.max-context-fraction` 0.40 × 200 000 = 80 000 → rule `over-context` matches
   first → `split: yes, by: module`. Strategy `module`: shared contract first. Result: **T-001** `src/auth`
   (4 files, 3 read: 20000 + 32000 + 9000 = 61 000 ✓ ≤ 80 000) and **T-002** `src/api` (3 files, 2 read: 50 000 ✓),
   T-002 `depends-on: T-001`. Both are under every limit (files ≤ 8, modules 1).
2. **Parallel?** T-002 depends on T-001 → `require` fails → batch of one. T-001 runs in worktree
   `<worktree.dir>/<project>/<run>/T-001` (default `~/.cache/orchiestra/worktrees`, outside the project; `checks.setup` runs
   there first) and is merged into `orch/<run>` before T-002's worktree is created from the new tip.
3. **Tier for T-001** (implementer, risk high, paths `src/auth/**`, prior-failures 0): `repeated-failure` ✗,
   `retry-escalates` ✗, `architect-deep` ✗, **`high-risk-writers` ✓ → deep** (opus). `high-risk-alone`: batch-cap 1.
4. **Tier for T-002** (risk medium, `src/api/routes/*`): no rule matches (no security-path glob, files < 6) →
   default → agent tier `standard` (sonnet).
5. **Reviewers for T-001** (180 lines changed, 1 module): base `[code-quality, tests]`; `security-paths` ✓
   (`**/auth/**`) +security; `high-risk` ✓ +security (already), +architecture → 4 reviewers = `max-reviewers.task`
   (4) → none dropped. Routing for `review-security` and `review-architecture` is deep (`high-risk-writers`).

## Worked example 2 — failure, fix cycle, escalation

T-002 (medium risk, standard tier, 2 files, lines-changed 120, `src/api/routes/login.ts`), limits: `fix-limit` 1.

1. Reviewers: base `[code-quality, tests]` + `security-paths` (`**/api/**`, `**/routes/**`) → `[code-quality, tests,
   security]` (3 ≤ cap 4). `review-security` reports 1 **major** with `file:line` evidence → verdict **fail**.
2. `checks` (lint, typecheck, test) all exit 0. `validate` → `task-validation`: `pass` ✗ (verdict fail) →
   `implementer-failed` ✗ → `needs-user` ✗ → `flaky` ✗ → `same-failure-again` ✗ → **`fix-cycle` ✓** (cycles 0 < 1) → `fix`.
3. `orch-state incr tasks.T-002.cycles` (now 1); `fix-agent` routing: prior-failures = failures 0 + (cycles 1 − 1) = 0
   → default `standard`. It returns
   `fixed`, `re-review` (scope `fixed-findings`) runs only `review-security`; the major is still open; checks pass.
4. `validate` again with `fix-cycles` 1: `same-failure-again` ✗ (no failing check repeated) → `fix-cycle` ✗ (1 < 1 false) → `only-minors-left` ✗ (open-majors 1) → default
   **ask-user `cycles-exhausted`**. Task `escalated`, run `waiting-user`, options `[extra-fix, edited, skip, replan, abort]`.
5. User answers `extra-fix` → `tasks.T-002.fix-limit` becomes 2, logged as `approval`; `cycles` → 2. Routing for the
   fix-agent: prior-failures = failures 0 + (cycles 2 − 1) = 1 → **`retry-escalates`** → one step above `standard` = **deep**. The fix succeeds,
   re-review passes, checks pass → `pass` → `task-done`. Had it failed again, `fix-cycles` 2 ≥ `fix-limit` 2 would reach
   `cycles-exhausted` again — the user, not the loop, decides.
