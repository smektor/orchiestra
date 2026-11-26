# REPORT — Slice C (workflows, policies, templates, global settings)

## Files created
- config/orchiestra.json — exactly §6 + `"checks": {}`; documented via a `"$comment"` object (JSON has no comments).
- config/workflows/planning.yaml, implementation.yaml
- config/policies/routing.yaml, decomposition.yaml, context.yaml, retries.yaml, review.yaml
- config/templates/epic.md, task.md, review-report.md, handoff.md, state.example.json
Checked with PyYAML: all YAML parses; every `agent:` is a §3 id; every `next` target exists; no unreachable stages.

## Decisions
- One expression language for all `when`s, defined in the routing.yaml header (==, !=, <, <=, >, >=, and/or/not, `in [..]`,
  `paths any-match|all-match [globs]`). A comparison with an unknown input is false, so the rule does not match.
- routing: `escalate` goes one tier above `previous-tier`. Per-role `bounds` (min/max tier) are applied after the
  rules: orchestrators are capped at standard; architect and final-reviewer are always deep.
- decomposition: max 8 changed files, max 7 acceptance criteria, max 2 modules, max 2 layers.
  est-tokens = 20k + 8k per changed file + 3k per read file, and must stay ≤ 40% of the window.
  Split strategies: module, layer, criteria, test-first. A `merge` rule handles tasks that are too small.
  Parallelism: tasks need no dependency path, disjoint files and no shared `serial-paths` (lockfiles, migrations, CI).
  High-risk, migration and retried tasks run alone.
- context: orchestrators compact at 50% and hand off at 70%. Workers wrap up at budget−10, hand off at budget, and always
  hand off at 85%. There is a proxy estimate for when the runtime does not show context usage. Context packs are defined
  per role, each with an `include`, `memory` query and `never` list.
- retries: separate rule-sets: agent-failure, task-validation, final-validation, planning. Each run gets 1 agent retry
  and 1 flaky re-run (no cycle used). A repeated identical failure leads to ask-user. When only minor findings are left
  after the cycles, the result is `accept-with-notes`. The run pauses after 2 escalated tasks. ask-user has a fixed
  message template and a fixed option list for each case.
- review: reviewer sets accumulate (base list from orchiestra.json, then add/remove by path globs, risk, type and diff
  size), capped by `priority`. Final scope = final-reviewer + review.final-reviewers. Includes rules for aggregation,
  dedupe and verdict (any blocker/major → fail).
- implementation stage order follows overview.md: implement → review → checks (post-task hooks) → [diagnose] → validate → fix → re-review → checks → validate.
- Final review is done by review-orchestrator (scope: epic), which spawns final-reviewer + the configured final reviewers.
- Planning reuse is a mode set at `intake`, not a separate set of stages. It adds the existing epic as input and produces a changelog.
- I added a `retrospective` stage (flow-improver) at the end of implementation. It only writes proposals and never blocks.

## Contract issues (conservative reading chosen)
1. §7 does not say what `parallel` means. I use it two ways: `parallel: [stage ids]` on a join stage, where the children
   carry `join: <id>`; and parallel `per: task` instances, which decomposition.yaml controls.
2. I added stage keys that §7 does not list: `join, skip-if, skip-outcome, inputs, outputs, resume, scope, services`,
   and `next.exhausted` (taken when `max-cycles` is exceeded). doctor.sh (slice D) should accept these keys.
3. §8 shows a single `rules` list. retries.yaml uses `rule-sets.<name>.{rules,default}`, and decomposition.yaml adds the
   sections `limits/strategies/merge/parallelism`. routing.yaml and review.yaml keep a top-level `rules`.
4. §10 state.json: I added `tasks.<T>.failures`, `tasks.<T>.base-ref` (slice B's orchestrator uses it) and
   `cycles: {validation, final}` (slice A's orchestrator uses `.cycles.validation`).
5. New run dirs not listed in §10: `packs/, logs/, analysis/, feedback/, qa/, draft/, input/` (slices A/B use them too).
6. Order mismatch: implementation-orchestrator.md (slice B) runs checks BEFORE review, but overview.md and my graph run
   review → checks. The agent says the graph is authoritative. Running checks first is cheaper (no review of a red
   build); consider swapping both if the owner agrees.
7. Task status vocabulary: my graph uses `escalated/skipped`, matching slice B. Slice B's prompt step 9 does not use
   `review/checks/fixing`; these are informational only.

## Open questions
- Should `approval.final=false` also skip `final-ask-user`? Currently no: escalations always reach the user.
- Should the token-estimate constants be tuned per runtime (Gemini's window is larger)? They are currently fixed in decomposition.yaml.

## Fix round 1
Validated with PyYAML: all files parse. Every `agent:` is a §3 id, every `next` target exists (or is `end`/`@return`),
every `retries:` limit ref exists, every `max-cycles` stage has `exhausted`, every `end-status` key leads to `end`,
every user gate has an options table, and every option is a key of that gate's `next`. No unreachable stages.
- **Decision 1 (worktrees): fixed.** In implementation.yaml, dispatch runs `orch-worktree create`. A `cwd: worktree` key is set on
  implement/review/checks/diagnose/fix/re-review. A new `merge` stage (gate script `orch-worktree merge`; exit 3 → ask-user
  `merge-conflict`) runs before `task-done`, and task-done runs `orch-worktree remove`. Epic stages use worktree `final`, then
  `integrate` merges it, and the user merges `orch/<run>`. decomposition.yaml parallelism rationale now says why disjoint files still matter.
- **M3: fixed.** Every policy has a `defaults:` map, and retries inputs default to 0/none. fix-limit/final-limit fall back to `config.limits.*`.
- **M5: fixed** by decision 1. **M6: fixed.** The epic diff is `git diff <run-base>..orch/<run>` (after a final-fix, the final worktree vs run-base).
  The task diff is `git diff <base-ref>` + untracked, run in the worktree (context.yaml packs, review.yaml `paths`).
- **M7 (routing side): fixed.** `read-only` = role not in [task-implementer, fix-agent]. All inputs have defaults. For fix-agent, prior-failures
  = failures + cycles−1.
- **M10: fixed.** One table, `retries.yaml ask-user.options.<workflow>.<gate>.<ask>`, covers all 7 user gates and is a subset of `next`. It adds
  `tasks.<T>.fix-limit` / `cycles.final-limit` (extra-fix += 1) and `continue` (sets `cycles.<stage>-limit`).
- **M11: fixed.** Counters follow decision 4, as documented in the planning.yaml header. `max-cycles` = re-entries. `counter:` is used for loop counters
  (fix, final-fix). task-gate is wired: `approve-tasks` has `max-cycles: retries:task-gate` (counter `cycles.approve-tasks`), and
  `rejected` → new stage `rework-tasks`, which resets `cycles.revise-tasks`, so gate rejections never consume the validation budget
  (also covers slice A's request). The planning rule-set with hard-coded 2/3 was removed; limits are now re-entries (task-validation 1 =
  2 revisions per loop). Agent-failure rules reference `limits.*`, and the `cycles` input was renamed to `fix-cycles`.
- **M4 (context side) + A's request: fixed.** The context.yaml header uses `handoff <path>`; the parent counts handoffs and decides context-exhausted.
- **m1: fixed.** blocked/no-report/handoff/question are never graph edges in either workflow (rules are in the planning.yaml header).
  `retry` = same-stage re-run (not a re-entry). `escalate-tier` was removed, and `implement.blocked` was removed.
- **m2/m3: fixed.** One handoff name form, `handoffs/<role>[-<task>]-<n>.md`. Packs are `packs/<role>-<task>.md` or `packs/<role>.md`, and
  Q&A packs are `packs/code-researcher-qa-<n>.md` (matching A).
- **m4: already `E-AC-n`** in epic.md. B owns final-reviewer.md.
- **m9: fixed.** In the orchiestra.json `$comment`, hooks.json `run` is authoritative and an unconfigured check exits 0 "skipping". See Requests.
- **m13: fixed.** decomposition rules reference `limits.*`, and a `too-many-modules` rule was added (max-modules was unused).
- **m14: fixed.** discovery/architect `exhausted` → ask-user `limit-reached` [continue, abort].
- **`end-status`: fixed.** It is now a stage key `{outcome: status}`.
- Templates: state.example.json follows decision 4 + worktree (run-base, branch, per-task worktree/handoffs/fix-limit,
  cycles.final-fix/final-limit, failures/handoffs maps, escalation). The handoff and review-report templates give their file names (`-r<n>`).
  task.md lists required vs optional keys (M8 T1).
- **Not fixed by C:** architecture.md:267 still says `packs/{task}.md`, and §7 doesn't list the new stage keys (slice E/owner).

### Requests
- D: `orch-state new` should initialise `run-base`, `branch`, `cycles: {final-fix:0, final-limit:<limits.final-review-cycles>}`,
  `failures:{}`, `handoffs:{}`, `escalation:null`, and per task `{cycles:0,failures:0,handoffs:0,fix-limit:<limits.fix-cycles-per-task>,
  base-ref:null,worktree:null}`.
- D: `orch-worktree merge` must be idempotent (already merged → 0), and a merge with no changes (worktree `final`) → 0.
  It also needs to accept the pseudo-task `final`.
- D: hooks.json `test-epic` should run `run-project-check.sh test-epic` with a fallback to `checks.test` when `checks.test-epic` is
  absent. Today it always runs `checks.test`, so a project cannot set an epic-specific test command.
- D (doctor): accept the stage keys `cwd, counter, resets, end-status, run, scope, join, services, skip-outcome`, the `next` target
  `@return`, and `retries:<key>` limits. Validate that ask-user options ⊆ `next` (the python check above can serve as the spec).
- A/B: read gate options only from `retries.yaml ask-user.options`, and set `escalation.ask` to the ask names listed in the workflow comments.

## Fix round 2
Re-validated: YAML/JSON parse; agent ids, `next` targets, `end-status`, `exhausted` and gate options ⊆ `next`
all hold; `scripts/doctor.sh` → 0 failures (warnings only: scripts not yet on PATH).
- **Decision 2 — fixed.** `orchiestra.json`: `checks.setup: null` and `worktree: {dir: "${XDG_CACHE_HOME:-~/.cache}/orchiestra/worktrees", link: []}`,
  both documented in `$comment` (detection rules, `setup` hook event logged by orch-worktree, exit 4).
- **Setup failure (exit 4) → ask-user — fixed.** New outcome `setup-failed` on `dispatch` and `implement` → ask-user ask `setup-failed`
  [retry, skip, abort]; on `final-checks` → final-ask-user ask `setup-failed` [edited, abort]. Options table updated in retries.yaml.
- **Decision 3 — fixed.** implementation.yaml header: worktrees at `<worktree.dir>/<project-name>/<run>/<T>` (+ `_integration`, `final`), outside
  the project; state.example.json path updated.
- **Decision 4 — fixed.** implementation.yaml header + stages: one final model (`final` worktree created at the first final-checks, recorded
  under state `.final`, all final stages incl. final-fix run in it, fixes edit it directly, `integrate` merges it). Only counter
  `cycles.final-fix` (limit `cycles.final-limit`); grep finds no `cycles.final` in config/. state.example.json gains `.final {worktree,
  base-ref, merge-commit}`; retries.yaml already used `cycles.final-fix`.
- **Decision 6 — fixed (C side).** implementation.yaml header: orchestrator is the only `hook` event logger, except `setup` (orch-worktree).
- **Decision 7 — fixed.** Wording "handoff count >= max-handoffs-per-task (i.e. reached)" in retries.yaml, context.yaml (header + limit comment)
  and planning.yaml header.
- **N6 — fixed.** Task branch `orch-task/<run>/<T>` in implementation.yaml header (with the reason).
