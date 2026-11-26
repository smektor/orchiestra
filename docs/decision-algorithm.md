# Decision algorithm

Orchestrators never decide ad hoc. Every non-trivial choice is a **policy lookup**: read
`orch-config get policies/<name>.yaml`, evaluate rules top to bottom, **first match wins** (except where
`accumulate: true`), act, and log a `decision` event:

```bash
orch-state event <run> decision --stage <stage> --task <T> \
  --data '{"policy":"routing","rule":"high-risk-writers","tier":"deep","why":"..."}'
```

Five policies make up one pipeline. The `when` expression language (comparisons, `and/or/not`, `in [..]`,
`paths any-match|all-match [globs]`; an unknown input makes a comparison false) is defined once in the header of
`policies/routing.yaml`.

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
    C -->|"handoff, count under 2"| S
    C -->|"3rd handoff"| AU
    C -->|done| RV{"review.yaml<br/>base set + matching rules,<br/>cap max-reviewers"}
    RV --> CH["post-task hooks<br/>lint, typecheck, test"]
    CH --> V{"retries.task-validation<br/>first match"}
    V -->|pass| DONE([task done])
    V -->|"fix and cycles under fix-limit"| FX["fix-agent<br/>routing again, with prior-failures"]
    FX --> RV
    V -->|"retry (agent-failure rule-set)"| R
    V -->|"flaky and flaky-reruns under 1"| CH
    V -->|"only minors left"| DONE
    V -->|"needs-user, same-failure,<br/>cycles-exhausted, run-is-sick"| AU([ask-user: escalated,<br/>one message, options per ask])
    AU -->|"retry / extra-fix / edited / skip / replan / abort"| V
```

## 1. Routing tiers (`routing.yaml`)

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

Split rules (first match; `default: split: no`): `over-context` (est-tokens > 0.40 × window → by module) ·
`independent-modules` (≥ 2 → module) · `many-layers` (≥ 3 → layer) · `too-many-files` (> 8 → module) ·
`too-many-criteria` (> 7 → criteria) · `risky-and-big` (high risk and > 4 files → test-first) ·
`bugfix-without-repro` (bugfix, no test-first, medium/high risk → test-first).
`strategies` define the cuts (module: one task per module, shared contract first; layer: data→service→api→ui→infra
chain; criteria: clusters of ≤ 4 criteria; test-first: failing-test task then implementation task).
`merge: tiny-chain`: ≤ 1 file and ≤ 2 criteria folds into the task it depends on (same module, limits still hold).

**Parallelism** (at `dispatch`): ready tasks, sorted by id, fill a batch greedily; a task joins only if **all**
`require` hold — no dependency path in either direction, disjoint file sets (globs count as everything they can
match), no serial path (lockfiles, `package.json`, `pyproject.toml`, migrations, `schema.*`, `.github/**`,
`Dockerfile`, …), and batch size ≤ `limits.max-parallel` (3). Then accumulating caps, lowest wins:
`high-risk-alone` 1 · `migrations-alone` 1 · `retry-alone` (prior-failures ≥ 1) 1; default `limits.max-parallel`.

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

`budget` = agent frontmatter `context-budget` (implementer 60). Limits: ≤ 2 handoffs per task (3rd →
`retries` `context-exhausted` → ask-user `task-too-big`), handoff ≤ 80 lines, Q&A answer ≤ 60 lines. `packs`
lists exactly what each role's context pack includes and, bindingly, what it must **never** include (e.g.
implementer never sees other tasks' diffs; reviewers never see implementer reasoning or each other's reports).

## 4. Retries and escalation (`retries.yaml`)

Limits: clarification 2, plan-gate 3, task-validation 2, task-gate 3, agent-retries 1, flaky-reruns 1,
max-escalated-tasks 2, report timeout 15/30/45 min (fast/standard/deep). Rule-sets:

- `agent-failure`: `run-is-sick` (≥ 2 escalated tasks or 2 consecutive task failures → ask-user `run-paused`) →
  `crash-once` (crash/no-report, failures < 1 → retry same tier) → `blocked-once` (retry with escalated tier and the
  blocked reason / researcher answer) → `context-too-small` (handoffs ≥ 2 → `task-too-big`) → `give-up`
  (failures ≥ 1 → ask-user `agent-failed`).
- `task-validation` (stage `validate`): `pass` → `implementer-failed` (delegates to agent-failure) → `needs-user`
  (owner user) → `flaky` (rerun checks once, no cycle consumed) → `same-failure-again` (ask-user `fix-ineffective`) →
  `fix-cycle` (cycles < fix-limit) → `only-minors-left` (accept-with-notes) → default ask-user `cycles-exhausted`.
- `final-validation`: pass → needs-user → `final-fix` (final-cycles < final-limit) → only-minors-left → ask-user.
- `planning`: `validation-exhausted` (revise-tasks cycles ≥ 2) · `gate-rejections` (≥ 3 → continue/replan/abort).

Defaults from `orchiestra.json`: `fix-cycles-per-task: 1`, `final-review-cycles: 1`. `ask-user` options per ask
(`environment`, `fix-ineffective`, `cycles-exhausted`, `agent-failed`, `task-too-big`, `run-paused`,
`continue-rescope-abort`) and the single-message template live in the same file. `retry` resets nothing (failures
stay, so routing escalates); `extra-fix` grants exactly one more cycle, logged as an approval event.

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

Aggregation: findings need `file:line` evidence (else dropped); dedupe within 3 lines / same category; higher
severity wins on conflict (the other is marked `disputed`). Verdict: **fail** if ≥ 1 open blocker or major, else
**pass** (minor/nit become follow-ups).

## Worked example 1 — split, route, select reviewers

Task "OAuth login": `type: feature`, `risk: high`, files-estimate 7 (`src/auth/*` ×4, `src/api/routes/*` ×3),
read-files 5, 5 acceptance criteria, 2 modules, 2 layers, 0 independent modules.

1. **Split?** `est-tokens = 20000 + 8000×7 + 3000×5 = 91 000` > 0.40 × 200 000 = 80 000 → rule `over-context` matches
   first → `split: yes, by: module`. Strategy `module`: shared contract first. Result: **T-001** `src/auth`
   (4 files, 3 read: 20000 + 32000 + 9000 = 61 000 ✓ ≤ 80 000) and **T-002** `src/api` (3 files, 2 read: 50 000 ✓),
   T-002 `depends-on: T-001`. Both are under every limit (files ≤ 8, modules 1).
2. **Parallel?** T-002 depends on T-001 → `require` fails → batch of one.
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
3. `fix-agent` routing: prior-failures = failures 0 + cycles 0 = 0 → default `standard`. It returns
   `fixed`, `re-review` (scope `fixed-findings`) runs only `review-security`; the major is still open; checks pass.
4. `validate` again, cycles now 1: `fix-cycle` ✗ (1 < 1 false) → `only-minors-left` ✗ (open-majors 1) → default
   **ask-user `cycles-exhausted`**. Task `escalated`, run `waiting-user`, options `[extra-fix, edited, skip, replan, abort]`.
5. User answers `extra-fix` → one additional cycle logged as `approval`. Routing for the fix-agent: prior-failures =
   failures 0 + cycles 1 = 1 → **`retry-escalates`** → one step above `standard` = **deep**. The fix succeeds,
   re-review passes, checks pass → `pass` → `task-done`. Had it failed again, `cycles` 2 ≥ limit would reach
   `cycles-exhausted` again — the user, not the loop, decides.
