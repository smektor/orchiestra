# REPORT — Slice A (planning + shared agents)

## Files created
- config/agents/planning-orchestrator.md (~170 lines)
- config/agents/requirements-analyst.md, code-researcher.md, planning-architect.md,
  task-designer.md, task-validator.md (planning)
- config/agents/memory-manager.md, flow-improver.md (workflow: shared)
`scripts/doctor.sh`: all 8 agents `ok`, `workflows/planning.yaml refs checked` ok.

## Decisions
- Aligned to slice C's `workflows/planning.yaml` as found on disk: stage ids (intake,
  discovery[requirements, code-research], clarify, architect, approve-plan, design-tasks,
  validate-tasks, revise-tasks, ask-user, approve-tasks, publish, memory-update), run
  input dir `input/`, `skip-if`, `max-cycles` (`retries:<id>`), `resume:` modes, outcomes
  `questions` / `pass|fail`, memory output `results/memory.md`.
- Aligned to slice D's `orch-state` CLI (`new <wf> <slug> --epic`, `event <run> <type> --stage --data`,
  `set <run> <jq-path> <json>`, `resume`).
- Drafts live in `.orchiestra/runs/{run}/draft/{epic}/`; only `publish` (after task
  approval) writes `.orchiestra/plans/{epic}/`. Keeps reuse safe: the existing epic is untouched
  until the updated one is approved.
- Reuse: same graph; agents get the existing epic + implementation run states as
  reassessment inputs; designer keeps ids, marks `superseded`, never edits `done` tasks,
  writes `changelog.md` (appended at publish).
- Run-scoped artifacts: requirements.md (frontmatter `risk`, `blocking-questions`),
  research.md (frontmatter `files-estimate`, `cross-module` → routing inputs), plan.md,
  validation-<n>.json, revisions.md, feedback/{clarify,plan,tasks}-<n>.md, handoffs/.
- Q&A protocol defined in code-researcher.md: `qa/<n>.q.md` (3-digit, noclobber),
  askers with `delegate` spawn `code-researcher --stage qa --tier fast`, others
  `hc send <parent> "question <path>"`; max 3 per stage (planning.yaml `services`).
- task-validator: 12 fixed checks (T1–T9 per task, E1–E3 epic), `fail` vs `warn`,
  PASS iff zero fails, JSON validated with `jq empty`.
- memory-manager: explicit store / never-store lists, folders decisions/conventions/
  architecture/gotchas, ≤10 writes per run, contradiction → supersede, memory unavailable → `skipped` (never blocks).
- flow-improver: 8 metrics via jq over events.jsonl; fixed pattern thresholds; needs ≥3
  finished runs for a proposal; one proposal = one target file; dedupes against open proposals.
- Every agent has `shell` (needed for `hc send` and `orch-config get`), so under routing's
  definition (`read-only` = no write and no shell) no planning agent is read-only.

## Contract issues
1. §4 says child reports `hc send <parent> "done <path>"`; agents also need `blocked`,
   plus I added two orchestrator-specific messages: `"question <qa-path>"` (Q&A routing) and
   `"handoff <path>"` (orchestrator self-restart). Slice D's orch-plan skill should
   handle `handoff` by restarting the orchestrator on the run.
2. planning.yaml comment shows validation JSON as `tasks: {T: [findings]}`; I use
   `tasks: {T: {result, findings: [...]}}` + `epic-findings` + `summary`. Orchestrator only
   reads `verdict`, so nothing breaks; C may want to update the comment.
3. planning.yaml has no outcome for architect `status: needs-answers` (blocking questions
   left after discovery). Orchestrator routes it through the `clarify` gate (logged as a
   decision); C could add `architect.next.questions: clarify` to make it explicit.
4. Agents without `write` in §3's examples still must write their output file;
   I gave every agent `write` (scoped by its "Never" section to its outputs).
5. Agent-failure counter for non-task stages: I use `failures.<stage>` in state.json as
   `prior-failures`; routing.yaml documents `tasks.<T>.failures` only (task-scoped).
6. `orch-state` has no `list` command; orchestrator finds resumable runs via
   `ls .orchiestra/runs/` + `state.json .status`.

## Open questions
- Should `approve-plan`/`approve-tasks` feedback counts be bounded by a distinct
  `retries.yaml` limit for tasks-gate rejections (plan-gate exists as `retries:plan-gate`)?
- Who triggers flow-improver (skill command, post-epic hook, manual)? Not in any workflow yet.
- Not referenced yet: templates/handoff.md, epic.md, task.md (slice C, not on disk when I
  finished) — task-designer/validator read them via `orch-config get` and use their keys verbatim.

## Fix round 1
- **Decision 3 / M4 (planning side) — fixed.** Child→parent vocabulary is exactly `done | blocked |
  question | handoff` in every slice-A agent (shared Context section + orchestrator §4.5). The orchestrator
  counts `handoffs.<stage>`; above context.yaml `max-handoffs-per-task` it is `context-exhausted` →
  retries.yaml `agent-failure`. Nothing sends `blocked context-handoff`.
- **M7 — fixed.** The orchestrator supplies every routing input (role, agent-tier, previous-tier, risk, type,
  files-estimate, cross-module, prior-failures, read-only, paths). `read-only: true` for all planning
  agents (they don't modify product code). No hard-coded `--tier fast` remains. Q&A goes
  `question <qa-path>` → orchestrator routes and spawns code-researcher → `answer <a-path>` to the asker.
  Architect/designer lost `delegate` (no longer needed); delegating agents (slice B) must route too.
- **M8 — fixed.** T9 overlap → `fail`. T3 checks each AC's `verify:` + `## Checks`. T1 exempts optional
  keys (depends-on, read-files, Checks, test-first, reviewers/tier default). task-designer now follows
  `templates/task.md`/`epic.md` exactly (sections, keys, enums, `E-AC-n`, disjoint files or a dep edge).
- **M11 — fixed (agent side).** Counters `cycles.<stage>`, `failures.<stage>`, `handoffs.<stage>` live in state,
  are initialised to 0 before being read, are never incremented on resume or on a same-stage retry, and
  `max-cycles` = max re-entries. Gate budgets come from the re-entered stage's `max-cycles` (C wires task-gate).
- **M14 — fixed.** Identical "Context" section (wrap-up / handoff per context.yaml, read handoff first) in
  requirements-analyst, code-researcher, planning-architect, task-designer, task-validator,
  memory-manager, flow-improver.
- **m1 — fixed.** `blocked`/no-report/crash are never routed through the graph. retries.yaml `agent-failure`
  `then.action` (`retry` with `tier: same|escalate`, or `ask-user`) is applied as a same-stage re-run (not a
  re-entry). The term `escalate-tier` was removed.
- **m2/m3 — fixed.** Handoffs are `handoffs/<role>-<n>.md` (orchestrator: `planning-orchestrator-<n>.md`). Packs are
  `packs/<role>.md` for stage-scoped planning agents, and `packs/code-researcher-qa-<n>.md` for Q&A.
- **--output — fixed.** Every spawn passes `--output` (stage `outputs` substituted; the primary file for
  multi-output stages; Q&A → `qa/<n>.a.md`, so `research.md` is never overwritten). Removed inline `#`
  comments from frontmatter `outputs`. Children are reaped (`hc rm`/`orch-reap`) after collection.
- doctor.sh: all 8 slice-A agents `ok`.

### Requests (other slices)
- C: `planning.yaml`: put `max-cycles: retries:task-gate` on the stage that `approve-tasks.rejected` re-enters,
  using a counter distinct from `task-validation` (e.g. route rejected → a `revise-after-gate` stage, or
  document `cycles.approve-tasks`). Also give each gate its options table, and fix context.yaml's header, which still says
  `blocked context-handoff` (line 20).
- D: `orch-state new planning` should initialise `cycles:{}`, `failures:{}`, `handoffs:{}`. The orchestrator
  sets missing keys to 0 itself, but defaults in state are safer.

## Fix round 2
- **Decision 1 / N1 — fixed.** `planning-orchestrator.md` §4 step 7: after collecting a report it reaps only that
  child, by its recorded address: `orch-reap <run> --terminal <addr>`. A bare `orch-reap <run>` is explicitly
  forbidden, because discovery siblings may still be working. This also covers Q&A researcher spawns. No other slice-A agent reaps.
- **Decision 7 / N7 — fixed.** `planning-orchestrator.md:101`: "context-exhausted when the handoff count is
  `>= max-handoffs-per-task`" (reached), matching retries.yaml/context.yaml wording.
- Other N-findings are not assigned to A. No slice-A file mentions `cycles.final`, hook logging or worktrees.
