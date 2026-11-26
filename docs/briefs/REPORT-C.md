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
