# REVIEW-2: verification of fix round 1 (tree at 7b92a64)

This is a read-only pass. Scratch tests were run in a temp git repo: `orch-state new/set/incr/show`; `orch-worktree create/merge/remove` (2 tasks, retry, `final`); `orch-spawn --dry-run`; `render-agents --out`; and `doctor --project`. Herdr JSON shapes were checked with `hc ls --json` and `hc get --json`.

## Status of REVIEW.md findings
| id | status | evidence |
|---|---|---|
| B1 | fixed | `apply-system.sh` step 1b links `scripts/orch-*` into `~/.local/bin` and uninstall removes them. `orch-spawn:191` puts `PATH=$ORCH_REPO/scripts` in the child env. `doctor` warns when a script is missing from PATH. |
| B2 | fixed* | `orch-spawn:148-160` adds `-2`, `-3`… to the name on a live collision, and `--attempt` exists. *The reap helper this relies on is broken; see N1. |
| B3 | partial | The command is `claude --agent orch-{id} --model … --permission-mode {permission_mode}` with `auto`. The rendered tools now apply. Gap: project patches are lost (N4). |
| M1 | fixed | `orch-spawn:133-136` dies without `--output` when a placeholder or comma is present (verified with fix-agent). The orchestrators pass `--output` explicitly. |
| M2 | fixed | Verified: `set approvals.plan false` stores `false`. `jq -e` is gone (`orch-state:57,72`). |
| M3 | fixed | Verified the init: `failures`, `handoffs`, `fix-limit`, `base-ref`, `worktree` and `cycles{validation,final,final-fix,final-limit}`. `retries.yaml:43-45` has defaults, and the new `incr` works. A new counter-name conflict exists; see N3. |
| M4 | fixed | All four child messages are uniform. Every worker says "Never send `blocked context-handoff`", and grep finds no other use. |
| M5 | partial | Each task now gets a worktree, which works in the scratch test. Gaps: worktrees have no dependencies installed (N2), and reaping kills siblings (N1). |
| M6 | fixed | No `..HEAD` remains. The epic diff is `<run-base>..orch/<run>` or `git -C <final> diff <run-base>`. |
| M7 | fixed | Both orchestrators list every routing input. Reviewers are routed under their concrete id with `read-only` = "does not modify product code". The Q&A tier is routed, not hard-coded. |
| M8 | fixed | `task-validator.md:31,33,39`: T1 treats optional keys as optional, T3 checks `verify:` and `## Checks`, and T9 overlap is a `fail`. |
| M9 | fixed | `results/epic-fix-{n}-{task}.json` is used in the workflow, the orchestrator and fix-agent. |
| M10 | fixed | A single options table keyed by gate/ask, restricted to that gate's `next` keys (`impl-orch:118-123`). `extra-fix` raises `tasks.<T>.fix-limit` or `cycles.final-limit`. |
| M11 | fixed | Counters are `cycles.<stage>` re-entries, resume never increments them, `task-gate` is wired (`planning.yaml:152`), and `resets` and `@return` are added. |
| M12 | fixed | `render-agents.sh:12` sets `ORCH_PROJECT=/nonexistent` in system mode, and `apply-system` unsets it. |
| M13 | fixed | `prompt-mode` (`agent`, `file`, `first-message`) is implemented (`orch-spawn:170-180`). argv is built token by token. gemini is marked EXPERIMENTAL. |
| M14 | fixed | A context/handoff section is present in every worker; `fix-agent` and `task-implementer` keep it under Decisions. |
| m1 | fixed | `planning.yaml` header defines blocked/no-report handling, and `implementation.yaml:61` refers to it. |
| m2 | fixed | Handoff files are uniformly `handoffs/<role>[-<task>]-<n>.md` (grep across 19 agents). |
| m3 | fixed | Packs are `packs/<role>-<task>.md` / `<role>.md` / `code-researcher-qa-<n>.md`. |
| m4 | fixed | `E-AC-n` is used in both files. |
| m5 | fixed | Reviewers get `--stage <your stage>`, and re-review reports go to `-r<n>` (`review-orchestrator.md:56-58`). |
| m6 | partial | `SessionEnd` with type `hook` is fixed. The single-logger rule now contradicts itself, so nobody logs hook results; see N5. |
| m7 | fixed | Managed hook groups are identified by the `$LINK/hooks/` command prefix. The `_orchiestra` key is removed. |
| m8 | fixed | `skills list` guards `skills add` (still unverified, because mcptoon is absent here). Only one `.orchiestra-bak` is kept. `--project --uninstall` exists. |
| m9 | fixed | The `test-epic` hook runs `checks.test-epic` and falls back to `checks.test` (`run-project-check.sh:14`). |
| m10 | fixed | `agent-terminal` is recorded from `hc get <name> --json .address`. `resume` shows each task's stage, terminal and worktree. |
| m11 | fixed | Children get `--outlive-parent` by default. |
| m12 | fixed | `log-analyzer` has `shell`. `doctor` checks `next` targets, `limits.*` refs and the project layer. Ran clean: 0 failures. |
| m13 | fixed | `decomposition.yaml:52-77` references `limits.*`. |
| m14 | fixed | `exhausted` goes to `ask-user` (`limit-reached: [continue, abort]`). |
| m15 | open | `pyproject.toml`, `src/` and `.python-version` are still untracked. `pyproject.toml` still contains the personal email. |

## New findings (regressions from the fixes)

### Blocker
**N1. `orch-reap {run}` after every collect kills siblings that are still working.**
- It is called with no `--task` or `--role` at `implementation-orchestrator.md:55` and `review-orchestrator.md:62`.
- `orch-reap` never checks whether a terminal is busy (`orch-reap:13-15`). It kills and removes every run child, so it takes out other tasks' implementers and reviewers in the same parallel batch.
- Its orchestrator guard does nothing. It reads `.labels["orch.role"]` from `hc ls --json`, but those entries have no `labels` field. Verified: the keys are `address, agent, cwd, name, parent, state, status, turn, where`, while `hc get` does have `labels`. So review-orchestrators get reaped too.
- Fix:
  - Reap by address. Use the `agent-terminal` that `orch-spawn` records, or `--task T --role R`.
  - Skip terminals whose `status` is `working`.
  - Read roles with `hc get <addr> --json`.

**N2. Task worktrees start without dependencies, so most post-task checks fail.**
- `orch-worktree create` is a bare `git worktree add` (`orch-worktree:31-32`). Gitignored `node_modules/`, `.venv/` and build caches don't exist in the new tree.
- Post-task checks and the implementer's own verification run in that worktree (`implementation.yaml` `cwd: worktree`, `run-project-check.sh:12`).
- For any pnpm, npm or Python project, `lint`, `typecheck` and `test` then fail. log-analyzer classifies the failure as `owner: user` (missing dependency install, `log-analyzer.md:41`), which sends every task to ask-user.
- Nothing installs or links dependencies: grep finds no `install`, `node_modules` or `setup` step.
- Fix: add a `checks.setup` step run by `orch-worktree create`, for example `pnpm install --frozen-lockfile --prefer-offline` or `uv sync`. Alternatively, symlink configured dirs (`worktree.link: [node_modules, .venv]`). `project-init` should fill it in.

### Major
**N3. The final phase has conflicting counters and working directories.**
- *Counter.* `implementation-orchestrator.md:126` says "increment `cycles.final`". `retries.yaml:17`, `implementation.yaml` `final-fix.counter` and `state.example.json` all use `cycles.final-fix`. If the orchestrator follows its own prompt, `final-cycles` stays 0. Then `final-fix` (`retries.yaml:129`) matches on every round, and final execution never stops. `orch-state new` also initialises both `final` and `final-fix`.
- *cwd.* The workflow puts `final-checks`, `final-review` and `final-fix` in the `final` worktree (`cwd: final`). The orchestrator instead says:
  - final checks run in "the main tree on `orch/{run}`" (`:101`). That tree is on the user's branch, and git refuses to check out `orch/<run>` there while `_integration` holds it.
  - final review runs in the "main tree" (`:124`), so reviewers read stale files.
  - final fixes use per-task worktrees that merge straight into `orch/<run>` (`:127-131`). The `final` worktree created at the first `final-checks` is then reused (create is idempotent), so re-checks test pre-fix code.
- *Spawn lookup.* `orch-spawn:145` looks up `.tasks[T].worktree`, but `orch-worktree` stores the final worktree under `.final`. Verified: `--task final` spawns in the main project tree.
- Fix:
  - Use one model: `final` worktree, `cycles.final-fix`.
  - Make `orch-spawn` read `.final.worktree` when the task is `final` or `epic`.
  - Rewrite `impl-orch` steps 5 and 11 to match.

**N4. Project agent overrides are silently ignored.**
- In `agent` prompt-mode, `orch-spawn` neither writes nor passes the effective (`orch-config get`) prompt (`orch-spawn:178,197`). `claude --agent orch-<id>` loads whatever rendered file it finds.
- Project `*.patch.md` and full overrides only take effect after `apply-system --project`. Even then, task-level agents run with cwd = the task worktree. There `<proj>/.claude/agents` exists only if those rendered files were committed on the branch.
- Otherwise the system agent is used without any warning.
- Fix: pass the effective agent via `--agents '<json>'` built in `orch-spawn`, or render the effective agents into the worktree at `create`. Also add a `doctor` check comparing project renders with the effective config.

**N5. No component logs hook results.**
- `implementation-orchestrator.md:99` says "The hook script logs its own `hook` event — do not log it twice".
- `run-project-check.sh:6` says "Does NOT log events: the orchestrator is the single logger".
- Result: no `hook` events are written. That breaks `same-failure` and `flaky-reruns` (`retries.yaml` inputs derived from events) and the flow-improver metrics.
- Fix: delete the sentence in the orchestrator prompt; the orchestrator is the logger.

### Minor
- **N6. Branch name mismatch.** `implementation-orchestrator.md:35` and `implementation.yaml:14` say the task branch is `orch/{run}/{T}`. The script and `architecture.md:285` use `orch-task/<run>/<T>`; git can't hold both `orch/<run>` and `orch/<run>/<T>`.
- **N7. Handoff limit off by one between orchestrators.** `planning-orchestrator.md:101` says the counter "exceeds" `max-handoffs-per-task`. `implementation-orchestrator.md:57` says "≥", and `retries.yaml:11` says "reached".
- **N8. Retry after a merge conflict records the wrong base-ref.**
  - `merge` has already committed in the task branch. `remove` keeps that unmerged branch (`orch-worktree:70-71`).
  - `create` reuses the branch (`:31`) but records `base-ref` as the current `orch/<run>` tip (`:29,33`).
  - The task diff then includes reversed changes from other tasks.
  - Fix: use `base-ref = merge-base`, or recreate the branch on `retry`.
- **N9. Worktrees are nested inside the project.** They live under `<proj>/.orchiestra/worktrees/`; the scratch test showed four copies of `b.txt`, including `_integration` and `final`. Tools run from the main tree that don't honour `.gitignore` will see duplicate sources: jest haste-map collisions, pytest `conftest` discovery, IDE indexing. Consider a location outside the project, such as `${XDG_CACHE_HOME}/orchiestra/worktrees/<project>/<run>/<T>`.
- **N10. The merge lock can go stale.** It is an `mkdir` lock (`orch-worktree:52-54`). If a merge is killed (SIGKILL, or a terminal reaped by N1), the lock stays, and later merges fail after 120 s with "merge lock busy". The lock should record its pid and be cleared when that pid is dead.

## Suggested order
N1 → N2 → N3 → N5 → N4 → then the minors. With N1 and N2 fixed, a test run with `max-parallel: 1` on a small JS repo is the next useful check.
