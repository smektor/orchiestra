# REVIEW-3: verification of fix round 2 (tree at 18cb7a5)

Scratch test, run with `XDG_CACHE_HOME` set to a temp dir:
- A git repo with a gitignored `deps/` directory, `checks.setup` and `worktree.link: [deps]`.
- A project patch (`tier: deep` plus a marker line) applied to task-implementer.
- `orch-state new`; `orch-worktree create T-001` and `final`; `merge`.
- `orch-spawn --dry-run` for task, final and epic.
- A bare `orch-reap` call (refused); `doctor --project` (0 failures).

Herdr JSON was checked with `hc get --json`: `.status.state` and `.labels` exist.

## N1–N10
| id | status | evidence |
|---|---|---|
| N1 | fixed | A bare `orch-reap <run>` is refused (verified). Reaping goes by `--terminal` address, or `--task` [`--role`]. Labels and status come from `hc get` (`.status.state` and `.labels` are real fields). It skips `working` terminals, orchestrators and other runs. All 3 callers reap by address. |
| N2 | fixed* | `orch-worktree create` runs `checks.setup` (verified: it ran, with a `hook` event `setup`) and symlinks `worktree.link` (verified). project-init detects pnpm, npm or uv. Exit 4 leads to ask-user `setup-failed`. *See R2 and R3. |
| N3 | fixed | There is a single counter, `cycles.final-fix`: `orch-state` no longer creates `cycles.final`, and grep finds no remaining uses. Everything in the final phase runs in the `final` worktree (`impl-orch:47-51,144-151`). `orch-spawn --task final\|epic` uses `.final.worktree` (verified for `--task final`). |
| N4 | partial | In `agent` mode, `orch-spawn` passes the effective agent through `--agents '<json>'`. The project patch marker is present (verified). The model is a new conflict; see R4. |
| N5 | fixed | The orchestrator is the single `hook` logger (`impl-orch:117`, `run-project-check.sh:6`). `orch-worktree` logs `setup`. |
| N6 | fixed | Branches are `orch-task/<run>/<T>` everywhere; grep finds no `orch/{run}/{T}`. |
| N7 | fixed | Every file now uses `>= max-handoffs-per-task` ("reached"). |
| N8 | fixed | When a branch is reused, `base-ref` = `merge-base(orch/<run>, branch)` (`orch-worktree:38-39`). |
| N9 | fixed | Worktrees live under `<worktree.dir>/<project>/<run>/<T>`, outside the project (verified with `git worktree list`). `find_project` from a worktree still resolves the main tree (verified with `ORCH_PROJECT` unset). |
| N10 | fixed | The merge lock is stamped with a pid, and a lock whose owner is dead is cleared (`orch-worktree:70-77`). |

## New findings / regression sweep

### Blocker
**R1. `review-orchestrator` can't be spawned.** This was already in the tree before fix round 1, and I missed it in REVIEW and REVIEW-2.
- `orch-spawn:26` sets `[[ "$agent" == review-* ]] && sub=reviewers`, so `review-orchestrator` is looked up in `reviewers/`.
- Verified: `orch-spawn review-orchestrator … --task epic` fails with "not found in any layer: reviewers/review-orchestrator.md".
- Every `review`, `re-review` and `final-review` stage dies at spawn.
- Fix: choose the directory by which file exists (`orch-config path agents/$agent.md || … reviewers/…`), or match `review-*` except `review-orchestrator`. `doctor` should dry-run spawn every agent id.

### Major
**R2. `orch-worktree merge` commits `worktree.link` symlinks and setup leftovers into `orch/<run>`.**
- `merge` runs `git add -A` (`orch-worktree:65`).
- A directory pattern such as `node_modules/` or `deps/` does not ignore a symlink with that name. Most `.gitignore` files use the trailing-slash form.
- Verified: the merge commit contains `deps` (the symlink) and `.setup-ran` (a test file created by setup).
- The user would then merge a symlink pointing into their own checkout.
- Fix: write the link paths, and any configured setup outputs, into the worktree's `info/exclude` at `create` time. Alternatively, `git add -A -- . ':!<link>'…`. Also refuse to commit symlinks that point outside the worktree.

**R3. A retry after a setup failure skips setup.**
- `create` stops early on an existing worktree (`orch-worktree:31-34`).
- When setup fails, the worktree is kept and the script exits 4. `ask-user` → `retry` then calls `create` again, which returns 0 without re-running `checks.setup`.
- The task then runs without dependencies, which is the same failure as N2.
- Fix: keep a `.orch-setup-ok` marker (or a state field) and re-run setup whenever it is missing.

**R4. The routed tier may be ignored. (Not verified against Claude Code.)**
- The inline agent JSON takes `model` from the effective frontmatter tier (`render-agents.sh --emit-json`).
- Verified: with the patch, the JSON has `"model":"opus"`, while `orch-spawn` passes `--model haiku` and the label `orch.model=haiku`.
- If the agent's `model` overrides `--model`, routing escalation and downgrades (`routing.yaml`) have no effect, and the labels are wrong.
- Fix: emit the routed model, by passing `$model` from `orch-spawn` to `--emit-json`, or omit `model` from the inline JSON.

### Minor
- **r1. Two projects with the same name share a worktree root.** Worktrees are keyed by `project.name` (`orch-worktree:25-27`), so two checkouts of one project share `<dir>/<name>/`. The run ids differ, so collisions are unlikely, but the shared root is confusing. Keying by the main tree's path hash would remove it.
- **r2. `--emit-json` can fail on a runtime-pinned agent.** An agent pinned to another runtime via `runtime.per-agent` is skipped before the emit check, so `--emit-json` dies with "agent not found" (`render-agents.sh` loop). This only matters when the call passes `--runtime` explicitly.
- **r3. The full agent prompt goes in argv.** It is passed on the command line (`--agents '<json>'`), so `hc get` and `ps` show it. That is harmless but noisy, and a file path would avoid it (`--agents` accepts a file only with `--print`).
- **m15 is still open.** `pyproject.toml`, `src/` and `.python-version` are untracked, and `pyproject.toml` contains the personal email.

## Verdict
Round 2 closed N1–N10. N4 is partial because of R4. R1 blocks every review stage and is a one-line fix. R2 and R3 are small script fixes in `orch-worktree`. R4 needs a one-line decision. After that, run one real `max-parallel: 1` epic on a small repo.
