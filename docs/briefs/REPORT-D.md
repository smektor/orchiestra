# REPORT-D — scripts, runtimes, hooks, skills

## Files created
- config/runtimes/{claude-code,gemini,pi}.json
- config/hooks/hooks.json; config/hooks/scripts/{run-project-check,herdr-label-session,log-event}.sh
- config/skills/{orch-plan,orch-implement}/SKILL.md
- scripts/{lib.sh,orch-config,orch-state,orch-spawn,render-agents.sh,apply-system.sh,project-init.sh,project-override.sh,doctor.sh}

## Tested (temp dirs under /tmp and scratchpad; apply-system.sh only with --dry-run)
orch-config get/explain (json deep-merge incl. null deletion, agent patch merge), orch-state new/event/set/resume,
orch-spawn --dry-run, render-agents (write/--check/--dry-run to temp out dirs), apply-system --dry-run (+ managed-settings jq merge is
idempotent, preserves user hooks), project-init, project-override, run-project-check, doctor.
doctor on the real tree currently fails only because `config/reviewers/*` and some `orchiestra.json` refs from other slices were not yet present
(review-orchestrator delegates-to / review.* reviewers) — re-run once slices merge.

## Decisions
- `ORCH_*` env: orch-spawn wraps the runtime command in `env ORCH_RUN/STAGE/ROLE/WORKFLOW/MODEL/TIER/EPIC/TASK/PROJECT_NAME/PROJECT=…` so runtime hooks
  (herdr-label-session, log-event) work; `hc run --label` already sets labels at launch.
- Prompt file for `{prompt_file}` = effective agent body (patches applied), written to `<run>/prompts/<agent>.md` at spawn time.
- Claude agent files: frontmatter `name, description, model, tools`; generated comment placed right after frontmatter (frontmatter must be first).
- Herdr templates: `command` = runtime command with model filled and the `--…{prompt_file}` flag removed (template body is the instructions); only for system layer.
- Agents pinned to another runtime via `runtime.per-agent` are skipped when rendering for a runtime.
- Orch-spawn tier: explicit `--tier` > agent frontmatter default (the orchestrator applies policies/routing.yaml itself and passes `--tier`).
- Writes outside the repo need `--yes` (or interactive y); render-agents writes under /tmp don't prompt.
- Skill description is read from SKILL.md frontmatter for `mcptoon skills add --desc`.
- project-init also gitignores `.orchiestra/runs/` (state is local) besides `local/`.
- Hook scripts locate `scripts/` via `readlink -f` so they work through the ~/.config/orchiestra symlink.

## Contract issues
- §9 requires `"_orchiestra": true` in Claude settings hook groups; Claude Code's settings schema may reject/ignore unknown keys — unverified; if it warns, switch the marker to a command-path match (`…/.config/orchiestra/hooks/`).
- §4 doesn't say how ORCH_* env reaches spawned sessions; resolved with `env` prefix (above).
- §5 lacks per-runtime `prompt-mode`; I added optional `prompt-mode`, `settings-file`, `_note` keys (ignored by consumers that don't know them).
- §10 events `--stage` defaults to the current state stage.
- `$ORCH_PROJECT` is used as a project *directory* override by the scripts (not the project name; that is ORCH_PROJECT_NAME).

## Open questions
- `gemini` and `pi` are not installed here: their `command`/flags/model ids are unverified best guesses (flagged in `_note`).
- `mcptoon` binary not on PATH in this shell: skill registration only dry-run tested; real `mcptoon skills add` flags follow the brief.
- npm/pnpm absent here, so run-project-check was only verified to propagate exit codes (127).

## Fix round 1
Tested in a temp git repo (worktree create/merge/remove, counters, spawn dry-runs); apply-system only via --dry-run.
- **B1 fixed**: apply-system links `scripts/orch-*` into `~/.local/bin` (`ORCH_BIN_DIR` overrides; `--uninstall` removes them); orch-spawn env adds `PATH=<repo>/scripts:$PATH`. doctor warns if not on PATH.
- **B2 fixed**: names unique among live terminals (auto `-2`,`-3`…; `--attempt N`); new `scripts/orch-reap <run> [--task T] [--role R] [--all]` (hc kill+rm; skips caller and orchestrators unless --all). Orchestrators should call it after collecting a report.
- **B3 + decision 2 fixed**: claude-code `command` = `claude --agent orch-{id} --model {model} --permission-mode {permission_mode}`, `permission-mode: auto`, `prompt-mode: agent`; per-agent override via agent frontmatter `permission-mode:` (patchable per project), per-project via runtimes json layer. Placeholders `{id} {model} {permission_mode} {prompt_file} {tier}`.
- **M1 fixed**: `--output <path>` (required when `outputs` has other placeholders or a comma); relative paths resolve against the MAIN project root (not the worktree). `*` in the path ⇒ child writes one file per item (B request 1).
- **M2 fixed** (`jq .` without -e: false/null stay JSON). **M3 fixed + decision 4**: state init has `run-base, branch, tasks.<T>.{status,cycles,failures,handoffs,fix-limit,tier,agent-terminal,base-ref,worktree,result}`, `cycles:{validation,final,final-limit}` (implementation) / `cycles:{}`, plus `failures:{}`, `handoffs:{}` for all runs (A request). New `orch-state incr <run> <path> [n]` — the only way counters should move; resume/`stage-enter` never increment. Task-scoped `stage-enter` no longer overwrites the run stage.
- **M12 fixed**: system render/apply run with the project layer hidden. **M13 fixed**: `prompt-mode agent|file|first-message`; argv built as an array (template split before substitution, so paths with spaces survive); gemini marked EXPERIMENTAL; herdr templates drop `--agent`, fill `{permission_mode}` (still launched without ORCH_* env/labels — template users label manually).
- **Decision 1 done**: `orch-state new implementation` creates branch `orch/<run>` (not checked out) + records `run-base`; `scripts/orch-worktree create|merge|remove|path`. create is idempotent (reuse on resume); merge commits `<T>: <title>` then `--no-ff` merges into `orch/<run>` via a `_integration` worktree under a lock, exit 3 on conflict (merge aborted, `error` event logged); remove is safe when nothing exists / task was skipped (unmerged branch kept with a note). orch-spawn defaults `--cwd` to `tasks.<T>.worktree`. `run-project-check.sh <name> [WORKDIR]` runs checks in the worktree. `find_project` maps a linked worktree back to the main tree, and children always get `ORCH_PROJECT=<main tree>` (B request 2). project-init gitignores `.orchiestra/worktrees/`.
- **m6 fixed**: `session-end` → Claude `SessionEnd`, logged as type `hook`; run-project-check no longer logs (orchestrator is the single logger). **m7 fixed**: no `_orchiestra` marker; managed hook groups identified by command prefix `~/.config/orchiestra/hooks/`. **m8 fixed**: skill add skipped if already registered / failure tolerated, single rolling settings backup written only on change, `--project DIR --uninstall` removes generated project agents. **m10 fixed**: agent-terminal recorded (`hc get <name> --json`.address) and in the spawn event; resume shows per-task status/counters/last stage/terminal/worktree. **m11 fixed**: `--outlive-parent` default (`--no-outlive` to disable). **m12 doctor fixed**: project layer (json, agents, patches), workflow `next`/`entry` targets (`end`, `@return` allowed), `limits.*` refs, effective reviewers, PATH checks.

### Contract issue
- Git cannot hold refs `orch/<run>` and `orch/<run>/<task>` together (directory/file conflict). Integration branch stays `orch/<run>`; task branches are `orch-task/<run>/<task>`. Others only call `orch-worktree`, so this should be invisible.

### Notes / requests
- Worktrees only contain committed files: project-layer `.claude/agents` rendered but uncommitted won't exist there (system agents in ~/.claude/agents still work). Plans/state are always read from the main tree via absolute paths.
- Not fixed: herdr templates lack labels (needs herdr-side support); m9/m13 config-level items belong to C.
- Callers (A/B/C) should use `orch-state incr` for all counters.

## Fix round 2 (requests from C)
- `orch-state new implementation` now initialises `cycles:{validation:0,final:0,final-fix:0,final-limit:<limits.final-review-cycles>}`, `failures:{}`, `handoffs:{}`, `escalation:null`, `run-base`, `branch`, and per task `{cycles:0,failures:0,handoffs:0,fix-limit:<limits.fix-cycles-per-task>,base-ref:null,worktree:null,…}` (verified). NOTE: this supersedes decision 4's "fix-limit starts at 0": it starts at the configured limit, as C requested. Planning runs: `cycles:{}`, `failures:{}`, `handoffs:{}`, `escalation:null`.
- `orch-worktree`: accepts pseudo-task `final` (state recorded under `.final.{base-ref,worktree,merge-commit}`, not `.tasks`); `merge` is idempotent (already merged → 0 + sha), no-change → 0, also 0 after `remove` of a merged worktree (uses recorded merge-commit). Conflict still exit 3. Verified.
- hooks.json `test-epic` → `run-project-check.sh test-epic`; script falls back to `checks.test` when `checks.test-epic` is unset (verified).
- doctor: now also validates retries.yaml `ask-user.options.<wf>.<gate>.<ask>` ⊆ the gate's `next` keys (negative-tested with an injected bogus option → FAIL); `@return`/`end` targets and `limits.*` refs accepted; unknown stage keys are not rejected (`cwd, counter, resets, end-status, run, scope, join, services, skip-outcome` all pass). Warns when a user gate has no options entry. Result: 0 failures, 7 warnings (mcptoon missing, system layer not applied, scripts not yet on PATH).

## Fix round 2 (REVIEW-2, N1–N10)
Tested in a temp git repo with `XDG_CACHE_HOME` pointed at the scratchpad (create+setup+link, idempotent create, merge, stale lock, setup failure exit 4, spawn dry-run for `--task final`).
- **N1 fixed (decision 1)**: `orch-reap <run> --terminal <addr>…` or `--task T [--role R]`; a bare run is refused. Roles/run/status come from `hc get <addr> --json` (labels aren't in `hc ls --json`; `hc ls --label` filtering is used only to find addresses). Skips: the caller, `status.state == working` (3 tries, 2s apart), orchestrators unless `--all`, terminals whose `orch.run` ≠ run. Verified it skips a foreign terminal. `orch-spawn` now prints `orch-reap <run> --terminal <addr>`.
- **N2 fixed (decision 2)**: `orch-worktree create` runs `checks.setup` in the new worktree (log `<root>/<T>.setup.log`, `hook` event `{id:"setup",exit,log}`; exit 4 on failure, worktree kept) and then symlinks `worktree.link` paths from the main tree; skipped on idempotent re-create. `project-init` detects setup: pnpm-lock → `pnpm install --frozen-lockfile --prefer-offline`, package-lock → `npm ci --prefer-offline`, uv.lock → `uv sync --frozen`, else unset (absent key ≙ null).
- **N9 fixed (decision 3)**: worktrees live at `<worktree.dir>/<project-name>/<run>/<T>` (also `_integration`, `final`, lock); default dir `${XDG_CACHE_HOME:-~/.cache}/orchiestra/worktrees` if `orchiestra.json` has no `worktree.dir`; `${XDG_CACHE_HOME:-~/.cache}`, `$HOME` and `~` are expanded by the script. project-init still gitignores `.orchiestra/worktrees/` (harmless).
- **N3 fixed (decision 4)**: `orch-spawn --task final|epic` takes cwd from `.final.worktree`; `orch-state new` no longer creates `cycles.final` (only `validation`, `final-fix`, `final-limit`).
- **N4 fixed (decision 5)**: runtime key `inline-agents-flag` (`--agents` for claude-code). For prompt-mode `agent`, `orch-spawn` passes the effective agent inline (`render-agents.sh --emit-json <id>` → `{"orch-<id>": {description, model, tools[], prompt}}`, project layer honoured) next to `--agent orch-<id>`. UNVERIFIED: that an inline `--agents` entry takes precedence over a rendered `~/.claude/agents/orch-<id>.md` of the same name (not tested to avoid a model call; if it doesn't, rename the inline key). doctor warns when project renders (`<proj>/.claude/agents/orch-*.md`) are stale.
- **N5 / decision 6**: `run-project-check.sh` stays non-logging (orchestrator logs hook results); `orch-worktree` logs only `setup`.
- **N8 fixed (choice: merge-base)**: when `create` reuses an existing task branch (retry after a merge conflict) it records `base-ref = merge-base(orch/<run>, branch)` instead of the current tip, and keeps the committed work.
- **N10 fixed**: merge lock stores its pid; a lock whose pid is dead is cleared with a message; lock removed on exit.
- N6/N7 are not D's. Config keys `worktree.dir/link` and `checks.setup` defaults are C's (scripts fall back to defaults when absent).
- doctor: 0 failures, same 7 environment warnings.
