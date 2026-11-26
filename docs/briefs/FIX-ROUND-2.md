# Fix round 2 — from docs/briefs/REVIEW-2.md (N1–N10)
Same rules as before. Append "Fix round 2" to your REPORT and hc send the parent `done fix2 <slice>`.

## Owner decisions (binding)
1. **Reaping (N1):** `orch-reap <run> --terminal <addr>...` or `--task T [--role R]`. It reads roles and status via `hc get <addr> --json`,
   never kills a terminal whose status is `working`, and never kills orchestrators unless `--all`. Orchestrators always reap by the
   address they recorded (`tasks.<T>.agent-terminal`, or the address of the spawn they just collected). Never call a bare `orch-reap <run>`.
2. **Worktree dependencies (N2):** `orchiestra.json` gets `"checks": {"setup": null, ...}` and `"worktree": {"dir": "${XDG_CACHE_HOME:-~/.cache}/orchiestra/worktrees", "link": []}`.
   `project-init` detects setup: pnpm-lock → `pnpm install --frozen-lockfile --prefer-offline`; package-lock → `npm ci --prefer-offline`;
   uv.lock → `uv sync --frozen`; otherwise null. `orch-worktree create` runs `checks.setup` in the new worktree (logged as a `hook` event
   with id `setup`) and then symlinks each `worktree.link` path from the main tree. A setup failure exits 4, which routes to ask-user.
3. **Worktree location (N9):** `<worktree.dir>/<project-name>/<run>/<T>` (also `_integration` and `final`), outside the project tree.
4. **Final phase (N3), one model:** the `final` worktree is created at the first `final-checks`. final-checks, final-review and final-fix all run
   in it with cwd = final. Final fixes edit the final worktree directly, with no per-task worktrees; `orch-worktree merge <run> final` commits and
   merges into `orch/<run>`. The only counter is `cycles.final-fix`, and `cycles.final` is removed everywhere. `orch-spawn --task final|epic`
   resolves cwd from `.final.worktree`.
5. **Effective agents (N4):** for prompt-mode `agent`, `orch-spawn` builds the effective agent (`orch-config get agents/<id>.md`,
   rendered for the runtime) and passes it inline: `claude --agents '<json>' --agent orch-<id>`. Project patches then apply even in
   worktrees and without a project render. doctor warns if project renders are stale.
6. **Hook logging (N5):** the orchestrator is the single logger of `hook` events, except for `setup`, which `orch-worktree` logs.
7. **Handoff limit (N7):** context-exhausted when the handoff count is `>= max-handoffs-per-task` (i.e. reached). Use this exact wording everywhere.

## Assignments
- **D (scripts):** decisions 1, 2 (`project-init` detection + `orch-worktree` setup/link), 3, 4 (`orch-spawn` final cwd; `orch-state new` drops `cycles.final`), 5,
  N8 (`base-ref` = merge-base when the branch is reused, or recreate on retry; your choice, documented), N10 (lock records its pid; clear stale locks).
- **C (workflows/policies/templates/orchiestra.json):** decision 2 keys in `orchiestra.json` (with `$comment`), decision 4 in
  `implementation.yaml` + `state.example.json` + `retries.yaml`, N6 (`orch-task/<run>/<T>` at `implementation.yaml:14`), decision 7 in
  `retries.yaml`/`context.yaml`, setup failure (exit 4) → ask-user option.
- **B (implementation agents):** decision 1 at `implementation-orchestrator.md:55` + `review-orchestrator.md:62`, decision 4 (rewrite impl-orch steps 5 and 11),
  decision 6 (delete the "hook script logs its own event" sentence), N6 (`impl-orch:35`), decision 7 (`:57`).
- **A (planning agents):** decision 1 for any reap calls, decision 7 (`planning-orchestrator.md:101`).
