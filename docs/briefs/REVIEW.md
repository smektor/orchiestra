# REVIEW — integrated orchiestra config (slices A–D)

Scope: whole tree vs `overview.md` + `docs/architecture.md`. Read-only; tests ran only in the scratchpad
(`orch-state new/set/event/resume`, `orch-spawn --dry-run`, `orch-config explain`). Checked against the real
`hc --help` / `claude --help` on this machine. Note: `docs/architecture.md:175` and `config/orchiestra.json`
were edited during the review (`post-epic: [build, test-epic]`, JSON reformatted). See m9.

## Blockers (a real run fails)

**B1. Agents call `orch-config` / `orch-state` / `orch-spawn` by bare name, but nothing puts them on PATH.**
Evidence: `which orch-config` returns nothing. `apply-system.sh` (steps 1–4) never links `scripts/`. `orch-spawn:49` tells
every child "Read config only via 'orch-config get'". All agents and SKILLs use bare names. Only the hook scripts have a
fallback (`log-event.sh:8`, `run-project-check.sh:7`).
Fix: `apply-system.sh` symlinks `scripts/orch-*` into `~/.local/bin` (behind `--yes`). Also add
`PATH=$ORCH_REPO/scripts:$PATH` to the env prefix in `orch-spawn:60`, so children work even before apply.

**B2. Re-spawns hit herdr's unique-name rule.** `hc run --help`: `--name` must be "unique among live
terminals". Interactive `claude` stays alive after it runs `hc send … done`. `orch-spawn:37-44` builds the same name for the
same agent+task: `orch-<HHMM>-<agent>-<task>`. Collisions that are certain to happen: `re-review` (a second
`review-orchestrator` plus the same reviewers for that task), the 2nd and 3rd Q&A `code-researcher` in one task
(`task-implementer.md:34`), any `retry`, the `extra-fix` cycle, and the handoff re-spawn. `hc run` then fails, and
`orch-spawn:67` dies with "hc run failed". This happens on every task with the default `fix-cycles-per-task: 1` that fails review.
Fix: add `--attempt N`, or a stage+counter suffix, to the name. The orchestrator should also `hc kill`/`hc rm` a child after collecting its
report. Alternatively, run children with `--rm` and a runtime mode that exits after one turn.

**B3. Spawned sessions are neither the rendered agents nor non-interactive.** `runtimes/claude-code.json:3` →
`claude --model M --append-system-prompt-file P "<task>"`. There is no `--agent orch-<id>`, so the rendered `tools:` scoping
(`render-agents.sh:64`) never applies. There is also no `--permission-mode` or `--allowedTools`. Every child needs Bash (for `hc send` and `orch-config`)
and Edit, so it stops at the first permission prompt in a background terminal nobody watches. `hc wait` reports it
blocked, and the run stalls.
Fix: make the command `claude --agent orch-{id} --model {model} --permission-mode acceptEdits --allowedTools {tools} …`
(add an `{id}`/`{tools}` substitution in `orch-spawn:54`). Document the permission mode in `runtimes/*.json`.

## Major

**M1. The "write your result to X" line from `orch-spawn` is often wrong.** It comes from frontmatter `outputs` (`orch-spawn:34`).
Only `{run,task,epic}` are substituted, and multi-output lists are pasted verbatim. Cases:
- final review: `review-orchestrator.md:11` `{task}-summary.md` → `reviews/epic-summary.md`, but the workflow and agent expect
  `reviews/final-summary.md` (`implementation.yaml:292`, `review-orchestrator.md:26`).
- Q&A: `code-researcher.md:8` → "write to results/research.md, qa/{n}.a.md". A Q&A answer can overwrite the planning
  `research.md`.
- `fix-agent.md:11` (`{cycle}` and both paths), `log-analyzer.md` (`{hook}`), `flow-improver.md` (`{date}-{slug}`).

Fix: add `--output <path>` to `orch-spawn`, required whenever the frontmatter has a placeholder other than run/task/epic or a comma.
Orchestrators always pass the stage's `outputs` from the workflow.

**M2. `orch-state set/event` turn `false`/`null` into strings.** `orch-state:57` and `:50` use `jq -e .`, which exits 1 for
false and null. Verified: `set R approvals.plan false` → `"false"`, `set R tasks.T-001.result null` → `"null"`, and
`--data false` → `"false"`. Fix: `jq . <<<"$val" >/dev/null 2>&1` (without `-e`).

**M3. State is not initialised for the counters the policies read.** `orch-state:38` creates tasks without `failures`
or `base-ref`, and creates no `cycles:{validation,final}` (compare `templates/state.example.json`). Policies say "unknown input → comparison false"
(`routing.yaml:22`), and `retries.yaml` declares no defaults. Consequences:
- `crash-once`, `blocked-once` and `give-up` (`retries.yaml:148-163`) never match, so the default `retry, tier: same` is taken on every failure. That is an unbounded loop.
- `final-fix: final-cycles < final-limit` (`:211`) is never taken.

Fix: initialise `failures:0, base-ref:null, cycles:{validation:0,final:0}`, and add defaults `[0]` to the `retries.yaml` inputs.

**M4. Two incompatible handoff messages.** `context.yaml:20`, `task-implementer.md:54` and `fix-agent.md:47-48` send
`blocked context-handoff <path>`. Architecture §4 (`architecture.md:136`), both SKILLs (`:23`) and both orchestrators
expect `handoff <path>`. The orchestrators classify `blocked …` as `agent-blocked`, so `retries.yaml` escalates the tier or gives up
instead of re-spawning with the handoff pack. Fix: use `handoff <path>` everywhere. `context-exhausted` comes only from
`handoffs >= max-handoffs-per-task`.

**M5. Parallel tasks share one working tree, so their checks contaminate each other.** `decomposition.yaml:106-141` allows 3
concurrent tasks. Post-task `lint/typecheck/test` (`hooks.json:3-5`) run project-wide while sibling tasks are half-edited.
The implementer also runs checks mid-change (`task-implementer.md:44`). Failures get attributed to the wrong task, and
log-analyzer `owner` becomes noise. This also violates overview §3, "Each task has an isolated execution context".
Fix: one `git worktree` per task (base-ref = branch point, merged at task-done), or run `checks` serially only after all tasks in the batch
are idle. The simplest option is `limits.max-parallel: 1` until worktrees exist.

**M6. Epic diffs use `<first base-ref>..HEAD`, but nothing ever commits.** `context.yaml:250` (final-reviewer pack) and
`review.yaml:271` (epic `paths`) both do this, and `implementation-orchestrator.md:142` says "never commit". HEAD never moves, so the
diff is empty: in epic scope `paths` is `[]`, and `security-paths`/`data-and-hot-paths` never fire. `final-reviewer.md:24` correctly
uses `git diff {base-ref} -- <files>`. Fix: use `git diff <first base-ref>` (working tree) plus untracked files in both places.

**M7. Routing rules can't fire because inputs are missing.**
- `implementation-orchestrator.md:53` supplies `role, risk, files-estimate, cross-module, prior-failures, read-only`, but not
  `type, paths, agent-tier, previous-tier`. With the bracket defaults (`routing.yaml:11,16`), `security-paths`, `migrations` and
  `trivial-tasks` are dead.
- `review-orchestrator.md:69` routes reviewers as role `reviewer`, which no rule names (rules use `review-security` etc.).
- `read-only` = "no write and no shell" (`routing.yaml:15`), and every agent has write+shell, so `cheap-lookups` is dead.
- Q&A spawns hard-code `--tier fast` (`task-implementer.md:34`, `task-designer.md:53`), which bypasses routing.

Fix: list every routing input in both orchestrators, use the concrete reviewer id, and redefine `read-only` as "role
does not modify product code".

**M8. A validated plan can fail at implementation start.** Validator T9 says overlapping `files` with no dependency edge is a
`warn` (`task-validator.md:41`). `implementation.yaml:180` and `implementation-orchestrator.md:45` make the same condition a
`start` failure. Also, T3 requires a `Verification` section (`task-validator.md:35`) that `templates/task.md` doesn't have (it has
`Checks`). T1 requires every section to be non-empty, but `Checks` defaults to `none` and `read-files` can be empty.
Fix: T9 → `fail`, T3 → check `## Checks` or the per-AC `verify:`, and T1 should exempt optional keys.

**M9. Final-fix outputs overwrite each other.** "One fix-agent per affected task, sequential" (`implementation.yaml:302`,
`implementation-orchestrator.md:94-96`), but every one of them writes `results/epic-fix-{n}.json` (`fix-agent.md:11,20-21`).
Fix: `results/epic-fix-{n}-{task}.json`.

**M10. ask-user options don't match the gate edges.**
- `retries.yaml:241-248` per-ask options vs `implementation-orchestrator.md:89` ("the options of that stage's `next`").
- `final-ask-user.next` = `extra-fix, accept, replan, abort` (`implementation.yaml:311`), while `cycles-exhausted` offers
  `edited, skip`, which have no edge there. `accept` is never offered.
- `extra-fix` = "fix-limit + 1 for this task only" (`retries.yaml:252`) has no state key. `fix.max-cycles` reads the global
  `limits.fix-cycles-per-task` (`implementation.yaml:241`), so the granted cycle is immediately `exhausted`, which leads to validate → ask-user again.

Fix: one options table keyed by gate id that is a subset of `next`, plus `tasks.<T>.fix-limit` (and `cycles.final-limit`) in state.

**M11. Planning cycle counting is ambiguous and inconsistent.**
- `planning-orchestrator.md:41-43` counts `stage-enter` events, and resume logs another `stage-enter`, so every resume burns a cycle.
- `max-cycles` counts entries including the first (`planning.yaml:19-22`). So `clarification: 2` allows 1 clarify round, and
  `plan-gate: 3` allows 2 rejections, which contradicts the comments at `retries.yaml:131-132`.
- `task-gate: 3` is never used. `approve-tasks.rejected → revise-tasks` (`planning.yaml:134`) consumes the
  `task-validation: 2` budget instead, which contradicts `retries.yaml:227-229`.
- The `cycles` input means fix cycles in one rule-set and planning counters in another.
- `retries.yaml:224,228` hard-code `2` and `3` instead of referencing `limits`.

Fix: count with state counters (`cycles.<stage>`) that are incremented only on a real re-entry, define max-cycles as *re*-entries, and wire
`task-gate`.

**M12. A system render picks up the project layer from `$PWD`.** `lib.sh:9` defaults `find_project` to `$PWD`.
`render-agents.sh:25` (system mode) and `apply-system.sh:64` don't neutralise it, so running `apply-system.sh` inside a project
writes that project's overrides into `~/.claude/agents`. `doctor.sh:48 --check` then reports false out-of-sync.
Fix: in system mode, `export ORCH_PROJECT=/nonexistent` (or give `layers` a `--system` flag).

**M13. The runtime-neutral path is not wired.** `gemini.json:6` declares `prompt-mode: first-message`, and its `_note` says orch-spawn
"inlines the prompt". `orch-spawn` ignores `prompt-mode` entirely, and the `--prompt-interactive-file` flag is unverified.
`read -ra cmdv` (`orch-spawn:59`) word-splits the command, which breaks project paths containing spaces. The herdr templates
(`render-agents.sh:70-77`) launch without the `ORCH_*` env or labels. Fix: implement `prompt-mode` in orch-spawn (`file` |
`first-message` → prepend the prompt file content to `$full`), and mark gemini as experimental in docs.

**M14. Context hygiene exists only in orchestrators, the implementer and the fix-agent.** `requirements-analyst`, `code-researcher`,
`planning-architect`, `task-designer`, `task-validator`, `log-analyzer`, `memory-manager` and all `reviewers/*` lack any
`context.yaml` threshold or handoff step (grep `handoff|context.yaml`). The architect and final-reviewer on large epics are the most
likely to overflow. Fix: add one shared "Context" section (wrap-up/handoff per `context.yaml`) to every worker.

## Minor
- m1 **Blocked routing contradicts itself.** `planning.yaml:30-32` says `blocked` is never routed by the graph. `implementation.yaml:199` routes
  `blocked: validate` (and its header says "identical rules"). Terms differ: `escalate-tier` (`planning.yaml:32`,
  `planning-orchestrator.md:81`) vs `{action: retry, tier: escalate}`. The `retry` action has no `next` edge in planning stages.
- m2 **Handoff file names come in 3 forms:** `context.yaml:160` `<role>[-<task>]-<n>.md`, `planning-orchestrator.md:134`
  `<NNN>-planning-orchestrator.md`, `implementation-orchestrator.md:117` `implementation-orchestrator-<n>.md`.
- m3 **Context packs collide.** `packs/{task}.md` is the single pack path for implementer, reviewers, fix-agent and log-analyzer
  (`context.yaml:204-205`), but each role's pack content differs. Use `packs/<role>-<task>.md`.
- m4 **Epic AC ids differ:** `EAC-n` (`final-reviewer.md:21`) vs `E-AC-n` (`templates/epic.md:22`).
- m5 **Wrong stage passed to reviewers.** `review-orchestrator.md:44` spawns reviewers with `--stage review` even in `re-review` and `final-review`, so labels and events are wrong.
  Re-review overwrites the original `reviews/{task}-<reviewer>.md`. Use `-r<n>` suffixes.
- m6 **Hook routing is miswired.**
  - `hooks.json:12` maps `session-stop` to Claude `Stop`, which fires every turn, and logs it as type `report`. That collides with
    child-report semantics and inflates flow-improver metrics. Use `SessionEnd` and type `hook`.
  - The orchestrator and `run-project-check.sh:14` both log the same `hook` event.
- m7 **`_orchiestra:true` inside Claude hook matcher groups** (`apply-system.sh:34`) is not verified against Claude Code's settings
  schema. Safer: identify managed groups by a command prefix `$LINK/hooks/`.
- m8 **apply-system is not idempotent at step 4.** `mcptoon skills add` on an existing skill may fail under `set -e` (unverified:
  mcptoon isn't on PATH here). Settings backups accumulate on every run. Uninstall leaves project `.claude/agents/orch-*.md`.
- m9 **New `post-epic` id has no check.** The new `test-epic` id (uncommitted edit) has no `checks.test-epic`. The `$comment` in `orchiestra.json` says hook ids without a `checks`
  entry are skipped, which conflicts with `hooks.json`'s `run …check.sh test`. State that `hooks.json.run` is authoritative.
- m10 **Terminal ids are never recorded.** `orch-spawn` never records `agent-terminal` (it only prints the `hc` output), yet `resume: collect` depends on it.
  `orch-state resume` labels `state.stage` as "next stage", which is meaningless while per-task stages run in parallel.
- m11 **hc kills children with their parent.** By default `hc run` children end when their parent program ends (`hc run --help`), so an
  orchestrator handoff/restart kills running workers. Add `--outlive-parent`, or document collect-or-rerun.
- m12 **Remaining wiring and validation gaps.**
  - `log-analyzer.md:7` has `capabilities: read, write` without `shell`, so it can't `hc send` once B3 enforces tools.
  - `doctor.sh` ignores `--project` for its checks (only `$C`) and doesn't validate `next` targets or policy limit refs.
  - `end-status` is referenced (`planning.yaml:8`, `implementation.yaml:271-272`) but is not a key.
- m13 **Thresholds are copied, not referenced.** Literals duplicate `limits` (`decomposition.yaml:49,64,69` = 0.40/8/7), so a project override of `limits`
  silently diverges.
- m14 **Plan rejections can repeat the same plan.** `approve-plan.rejected → architect (exhausted) → approve-plan` re-shows the identical plan indefinitely
  (`planning.yaml:90,98`). Route `exhausted` to a gate that offers continue/abort.
- m15 **A stray Python scaffold contradicts the architecture.** Untracked `pyproject.toml`/`src/orchiestra/` contradict "configuration, not a program; deps bash/jq/hc"
  (`architecture.md:6-8`), and `pyproject.toml` contains a personal email. Delete them or don't commit them.

## Coverage of the user's goals (point 5)
| Goal | Status | Evidence / gap |
|---|---|---|
| System-level apply | Partial | `apply-system.sh` links config, renders agents and templates, merges hooks, registers skills. Gaps: scripts not on PATH (B1), project leak (M12), step 4 idempotency (m8). |
| Per-project override | Done | 3 layers in `orch-config` (verified `explain`), `project-init.sh`, `project-override.sh [--patch]`, `apply-system --project`. Gap: doctor ignores the project layer (m12). |
| Runtime-neutral (any LLM) | Partial | Neutral agent format plus `runtimes/*.json` with tier→model and capability→tool maps. Gaps: `prompt-mode` ignored, gemini unverified (M13), runtime hooks only for claude-code. |
| herdr labels on every agent/subagent | Mostly | `orch-spawn` sets all §4 labels and `ORCH_*` env, and the SessionStart hook relabels. Orchestrator sessions are labelled manually by the SKILL, and the stage label is never updated. In-process subagents can't be labelled (only logged). Name collisions (B2). |
| Predefined delegation/model/split/compaction algorithm | Partial | `routing`/`decomposition`/`context`/`retries`/`review.yaml` are concrete and ordered. Gaps: rules that can't fire (M7), uninitialised inputs (M3), handoff protocol split (M4), cycle-count ambiguity (M11). |
| Self-improvement | Partial | `flow-improver` writes metrics and proposals after each implementation run (`retrospective` stage). Gaps: no planning retrospective, no apply/review path for proposals (manual only), Stop-hook noise skews metrics (m6). |
| Bounded execution / human approval (overview §6) | Partial | Gates and limits exist, but M3 makes agent retries unbounded and M10 makes extra-fix loop. |

## Suggested fix order
B1 → B3 → B2 → M2/M3 → M4 → M1 → M5 (or `max-parallel: 1` for now) → M6–M11 → the rest.
