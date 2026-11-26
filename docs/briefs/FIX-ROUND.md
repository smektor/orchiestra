# Fix round 1 — from docs/briefs/REVIEW.md

Same rules as `_common.md`: edit only the files your slice owns, no commits, no sub-agents.
When done, append a "Fix round 1" section to your REPORT (per finding: fixed / not-fixed + why) and `hc send` the parent.

## Owner decisions (binding)
1. **Task isolation = one git worktree per task.** Interface (slice D implements, others reference it):
   - `orch-state new implementation …` creates the integration branch `orch/<run>` from HEAD in the main tree.
     It records `run-base` (that sha) in state.
   - `scripts/orch-worktree create <run> <task>` creates `.orchiestra/worktrees/<run>/<task>` on branch `orch/<run>/<task>` from the
     current `orch/<run>` tip. It records `tasks.<T>.base-ref` and `tasks.<T>.worktree`.
   - `orch-worktree merge <run> <task>`: the SCRIPT commits (`<T>: <title>`) in the task worktree and merges the result into `orch/<run>`.
     A merge conflict exits 3, which routes to ask-user.
   - `orch-worktree remove <run> <task>`. Agents still never commit; only this script does.
   - Task-level implementer, reviewers, fix-agent and post-task checks all run with cwd = the task worktree (`orch-spawn --cwd`).
     The epic diff is `git diff <run-base>..orch/<run>` (this fixes M6).
   - Parallelism stays as in decomposition.yaml (disjoint files and serial-paths still apply, because the merges must stay conflict-free).
   - The user merges `orch/<run>` into their branch after final approval.
2. **Spawned agents use permission mode `auto`**, set per runtime as the `permission-mode` key (overridable per project and per agent).
   The Claude command becomes `claude --agent orch-{id} --model {model} --permission-mode {permission_mode} "<task>"`.
   `--agent` exists (verified), and the rendered agent carries the prompt and tools.
3. **One message vocabulary**, child → parent: `done <path>` | `blocked <reason>` | `question <qa-path>` | `handoff <path>`.
   `context-exhausted` is decided by the parent from the handoff count. Never send `blocked context-handoff`.
4. **Counters live in state and start at 0:** `tasks.<T>.{failures,cycles,handoffs,fix-limit}`, `cycles.<stage>`, `cycles.final-limit`.
   A counter increments only on a real re-entry; resume never increments it. `max-cycles` = maximum number of *re*-entries.

## Assignments
- **D (t96, scripts/runtimes/hooks):** B1 (apply-system links `scripts/orch-*` into ~/.local/bin; orch-spawn env adds PATH), B2 (`--attempt`/auto
  suffix on collisions: if the name is live, append `-2`, `-3`…; add `orch-spawn --kill-after-report` guidance → `hc rm`/`hc kill` helper
  `orch-reap <run>`), B3 + decision 2 (`{id}`, `{permission_mode}`, `prompt-mode` substitution), M1 (`--output <path>`, required when
  outputs has a placeholder/comma), M2, M3 (init per decision 4 + run-base), M12, M13 (prompt-mode file|first-message, no word-splitting —
  build argv as array from JSON), worktree script per decision 1, m6 (SessionEnd, type `hook`, single logger), m7 (command-prefix marker),
  m8, m10 (record agent-terminal in state from hc output; resume shows per-task stages), m11 (`--outlive-parent` default for children of
  orchestrators), m12 doctor (project layer, next-target and limit-ref validation).
- **C (t95, workflows/policies/templates/orchiestra.json):** decision 1 in implementation.yaml (worktree create at dispatch, merge at
  task-done, conflict → ask-user) and decomposition.yaml; M3 (input defaults), M5 via decision 1, M6 (epic diff), M10 (one gate→options table,
  subset of `next`; fix-limit/final-limit), M11 (counters per decision 4, wire task-gate, reference `limits`), m1, m2 (one handoff filename:
  `handoffs/<role>[-<task>]-<n>.md`), m3 (`packs/<role>-<task>.md`), m4 (`E-AC-n`), m9 (`checks.test-epic`; hooks.json `run` authoritative),
  m13, m14 (plan-gate exhausted → ask-user continue/abort), `end-status` key, routing: `read-only` = role does not modify product code (M7).
- **A (t93, planning + shared agents):** decision 3 (M4 planning side), M7 (pass every routing input; no hard-coded `--tier fast` → route Q&A
  via routing), M8 (T9 fail, T3 → `## Checks`/`verify:`, T1 optional keys), M11 (planning-orchestrator counts via state counters), M14 (shared
  "Context" section for planning workers + memory-manager + flow-improver), m2/m3 names per C, m1 blocked handling, use `--output`.
- **B (t94, implementation agents + reviewers):** decision 1 (orchestrator calls orch-worktree; cwd per task), decision 3 (M4), M6, M7
  (reviewer role = concrete reviewer id; full routing inputs), M9 (`results/epic-fix-{n}-{task}.json`), M10 (use C's options table),
  M14 (Context section for log-analyzer, reviewers, final-reviewer), m4, m5 (correct `--stage`, `-r<n>` re-review report suffix),
  m12 (log-analyzer `shell`), use `--output`, reap children after collecting (`orch-reap`).
- Cross-slice names you depend on are fixed above. If you need a new interface from another slice, write it under
  "Requests" in your REPORT instead of editing their files.
