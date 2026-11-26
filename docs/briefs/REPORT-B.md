# REPORT — Slice B (implementation agents + reviewers)

## Files created
- config/agents/: implementation-orchestrator.md (142 lines), task-implementer.md, review-orchestrator.md,
  fix-agent.md, log-analyzer.md, final-reviewer.md
- config/reviewers/: review-architecture.md, review-security.md, review-performance.md,
  review-code-quality.md, review-tests.md (each ~95–100 lines: checklist, severity rubric,
  evidence requirement, "Do not report", output per templates/review-report.md, read-only rules)
- `scripts/doctor.sh` → 0 failures (2 env warnings: mcptoon/apply not run).

## Decisions
- implementation-orchestrator procedure is keyed to slice C's actual stage ids in
  workflows/implementation.yaml (start, dispatch, implement, review, checks, diagnose, validate,
  fix, re-review, task-done, ask-user, final-*, approve-final, memory-update, retrospective);
  the YAML is declared authoritative. Added `flow-improver` to its delegates-to (retrospective stage).
- `orch-state` calls use slice D's syntax (`new implementation <slug> --epic`, `event <run> <type>`,
  `set <run> <jq-path> <json>`). State is only written via `orch-state set`.
- Per-task diff isolation: orchestrator records `tasks.<T>.base-ref` (HEAD at dispatch); reviewers use
  `git diff <base-ref> -- <files-changed>` + read untracked files. No agent commits.
- Epic scope uses literal `{task}=epic`: reports `reviews/epic-<reviewer>.md`, summary
  `reviews/final-summary.md`, fix output `results/epic-fix-<n>.json` (matches workflow).
- Review aggregation: dedupe = same file, line ranges overlap ±3, same problem → keep highest
  severity, list `raised-by`; ids `F-n`; verdict fail iff any open blocker/major (or a missing
  reviewer on risk high). Findings without file:line are moved to "Rejected (no evidence)".
- Re-review = scope `fixed-findings` (C's term): only reviewers in `raised-by`, appended as a
  `## Revision <n>` section in the same summary.
- fix-agent per-item status uses C's vocabulary `fixed | not-fixed | disputed`; design changes →
  `not-fixed` with `reason: "needs-user: …"`.
- log-analyzer owner rules (first match): flaky → user (env/secrets/tooling) → fix (local, in changed
  files) → implementer (approach wrong) → user (unknown, low confidence). Never invents file:line.
- Handoff names follow context.yaml: `handoffs/<role>[-<task>]-<n>.md`.
- Tiers: log-analyzer fast, final-reviewer deep, all others standard (routing may escalate).

## Contract issues
1. Reviewers are "read-only" but must write their report: given `capabilities: read, write, shell`
   with a prompt rule "write only your own report; read-only shell". A runtime could not enforce
   this; consider a `write-scope` frontmatter key or letting review-orchestrator write reports.
2. Pack path conflict inside slice C: workflows/implementation.yaml says `packs/{task}.md`,
   policies/context.yaml says `packs/<role>[-<task>].md`. I used `packs/{task}.md` (workflow). C/E should pick one.
3. `templates/review-report.md` did not exist when I finished. My agents assume it contains:
   frontmatter `reviewer, task, run, verdict, counts`; per finding `id, severity, location (file:line),
   title, evidence, recommendation`; a checklist trace line. Slice C should match or I adjust.
4. Architecture §10 lists `results/`, `reviews/`, `handoffs/` but not `packs/`, `logs/`, `analysis/`
   run subdirs (used by the workflow and by me) — add them to §10.
5. `delegates-to:` is empty for leaf agents (written as `delegates-to:` with no value); doctor accepts it.

## Open questions
- Should a task's changes be committed after `task-done` (cleaner per-task diffs, safer parallelism)?
  Currently nothing commits; parallel tasks rely on disjoint file sets only.
- Should security review be auto-tiered `deep` for `risk: high` in routing.yaml (I left it to policy)?

## Fix round 1
- **Decision 1 (worktree per task)**: fixed. The orchestrator has a "Task isolation" section and now:
  - calls `orch-worktree create` at dispatch,
  - calls `merge` then `remove` at task-done, and routes merge exit 3 to ask-user (keeping the worktree),
  - reuses an existing worktree on resume.
  Implementer, review-orchestrator, reviewers, fix-agent and post-task checks all run with `--cwd <worktree>`, and run-dir paths are passed as absolute paths. final-fix creates a fresh worktree per task from the `orch/<run>` tip, then merges it. Implementer and fix-agent never commit, and the orchestrator never merges `orch/<run>` into the user's branch.
- **Decision 3 / M4**: fixed. Every agent may send only `done | blocked | question | handoff`. Handoffs are sent as `handoff <path>`, and the orchestrator counts `tasks.<T>.handoffs` against `max-handoffs-per-task`, which leads to `context-exhausted`. The implementer no longer spawns code-researcher: it writes `qa/<n>.q.md` and sends `question <path>`, and the orchestrator routes the researcher and replies `answer <a-path>`. Its `delegate` capability is removed.
- **Decision 4**: fixed. The orchestrator now has a "Counters" section: `failures, cycles, handoffs, fix-limit`, `cycles.<stage>` and `cycles.final-limit`. Counters start at 0, increment only on a real re-entry and never on resume, and `extra-fix` adds 1 to `fix-limit`.
- **M6**: fixed. The epic diff is `git diff <run-base>..orch/<run>` in review-orchestrator, final-reviewer and the reviewers.
- **M7**: fixed. The orchestrator and review-orchestrator pass every routing input, and `role` is the concrete reviewer id. `read-only` now means "does not modify product code". No spawn hard-codes `--tier` any more (log-analyzer is routed too).
- **M9**: fixed. final-fix output is `results/epic-fix-<n>-<task>.json` in fix-agent and the orchestrator.
- **M10**: fixed. ask-user offers only the options that retries.yaml's options table lists for the ask/gate **and** that are keys of that gate's `next`.
- **M14**: fixed. A "Context" section (compact → handoff → `handoff <path>`) is added to log-analyzer, final-reviewer, review-orchestrator and all 5 reviewers.
- **m4**: fixed (`E-AC-n`). **m5**: fixed. Reviewers get the caller's `--stage` (review / re-review / final-review), and re-review reports go to `reviews/<task>-<reviewer>-r<n>.md` with a `## Revision r<n>` section in the summary.
- **m12**: fixed (log-analyzer has `shell`). **--output**: every spawn in my agents passes `--output` with the stage's workflow output path. **Reaping**: `orch-reap <run>` runs after every collect (orchestrator and review-orchestrator).
- **m3**: the pack path is now `packs/task-implementer-<task>.md`, per C's `packs/<role>-<task>.md`.
- Also: the hook script logs its own `hook` event, so the orchestrator no longer logs it twice (m6). For the hooks themselves, `hooks.json` `run` is authoritative.
- `scripts/doctor.sh`: 0 failures.

### Requests (to D)
1. `orch-spawn --output` must accept a glob-style pattern for log-analyzer (`analysis/<task>-*.json`, one spawn writes one JSON per log), or say which form to use instead.
2. When cwd is a worktree, `orch-state`/`orch-config` must resolve the project and run dir to the **main** tree. The worktree has its own `.orchiestra/` checkout. Suggestion: `orch-spawn` exports `ORCH_PROJECT=<main tree>`.
3. I assume `orch-worktree create` is idempotent (it reuses an existing worktree on resume) and that `remove` is safe to call after `skip`.

## Fix round 2
- **Decision 1 (reaping)**: fixed.
  - implementation-orchestrator: after each collect it runs `orch-reap {run} --terminal <addr>`, using the address recorded in `tasks.<T>.agent-terminal` or the one returned by that spawn. task-done also reaps the task's terminal.
  - review-orchestrator: it records every reviewer's address and reaps by `--terminal <addr>...`.
  - Both prompts forbid a bare `orch-reap {run}`.
- **Decision 4 (final phase)**: fixed.
  - Steps 5 and 11 are rewritten. final-checks creates the `final` worktree (`orch-worktree create {run} final`) if it doesn't exist yet. final-checks, final-diagnose, final-review and final-fix all run with cwd = final.
  - final-fix increments `cycles.final-fix` and spawns fix-agents one after another in `final` (`--task final`, output `results/epic-fix-<n>-<T>.json`). It creates no task worktrees.
  - `integrate` = `orch-worktree merge {run} final` + `remove` after approve-final.
  - `cycles.final` is removed everywhere.
  - The epic diff in review-orchestrator, final-reviewer and all reviewers is now `git diff <run-base>` inside the final worktree (merged tasks + uncommitted fixes).
  - fix-agent says its cwd is the task worktree in `fix` and the final worktree in `final-fix`.
- **Decision 2/3 (N9 location, setup)**: fixed. Agents no longer hard-code `.orchiestra/worktrees/...`. They use `tasks.<T>.worktree` / `orch-worktree path` (location `<worktree.dir>/<project>/<run>/<T>`). `create` exit 4 (setup failed) → ask-user (`worktree`).
- **Decision 6**: fixed. The sentence "hook script logs its own event" is deleted. The orchestrator is the single `hook` logger (except `setup`, which orch-worktree logs).
- **N6**: fixed. The task branch is `orch-task/{run}/{T}` in implementation-orchestrator and task-implementer.
- **Decision 7**: fixed. The orchestrator now uses the exact wording "context-exhausted when the handoff count is `>= max-handoffs-per-task` (i.e. reached)".
- Also: merge is now its own step (exit 3 → ask-user `merge-conflict`, other errors → `merge-failed`), matching C's `merge` stage. `edited` at final-ask-user means the user fixed it in the final worktree.
- `scripts/doctor.sh`: 0 failures. The 7 warnings are all environment ones (system layer not applied, so scripts aren't on PATH yet).
