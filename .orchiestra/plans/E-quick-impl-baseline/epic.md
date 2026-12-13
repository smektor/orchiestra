---
id: E-quick-impl-baseline
title: Quick implementation flow (/orch-qimpl) and baseline checks
status: approved
created: 2026-12-13
source-run: p-20261213-1401-quick-impl-baseline
supersedes: none
risk: high
tasks: T-001, T-002, T-003, T-004, T-005, T-006, T-007, T-008, T-009, T-010, T-011, T-012, T-013, T-014, T-015, T-016
ui-verify: off
---
# Quick implementation flow (/orch-qimpl) and baseline checks

## Objective
Add `quick` as a third workflow (`q-*` runs, `/orch-qimpl`) for tasks too small for `/orch-plan`: one scout, one task, one worktree, an acceptance-criteria review and a commit on `orch/<run>`. Both `/orch-qimpl` and `/orch-implement` run the post-task checks once on the clean tree, so failures that existed before are not sent into fix cycles.

## Scope
- In: `quick.yaml`; agents quick-orchestrator, quick-scout, quick-reviewer; skill `orch-qimpl`; `scripts/orch-baseline`; `quick` support in orch-state, orch-spawn, orch-worktree, orch-config, doctor.sh; `ORCH_HOME` passthrough in orch-spawn (spawned agents read the parent's config dir, needed to trial the flows from a worktree); `checks.baseline`; baseline stage in `/orch-implement`; context and retries policies; docs.
- Out: changes to existing agents other than implementation-orchestrator; showing quick runs in `orch-findings` or planning's escalation lookup (still `i-*` only; would change planning agents, not requested); baselining post-epic hooks (cost, ui-verify needs an epic); new test harnesses or evals.

## Acceptance criteria (epic level)
- [ ] E-AC-1: `/orch-qimpl` takes a free-text prompt or a markdown plan file, only launches and relays, and creates a `q-*` run that can be resumed — tasks: T-001, T-010, T-012, T-013
- [ ] E-AC-2: a quick run follows the `quick.yaml` order; quick-scout writes research.md and exactly one plan/T-001.md (code-researcher unchanged); the orchestrator validates it inline with at most one re-spawn — tasks: T-008, T-010, T-011
- [ ] E-AC-3: a too-big verdict gates to `/orch-plan` with research.md handed over; a T-001 gate appears only for risk >= medium or `--gate` — tasks: T-010, T-011, T-012, T-013
- [ ] E-AC-4: a quick run baselines the post-task hooks in the T-001 worktree (`logs/baseline-<hook>.log`) and, when failing, offers continue, fix-first or abort — tasks: T-004, T-005, T-010, T-011, T-013
- [ ] E-AC-5: the unchanged task-implementer works from T-001 via its pack; only new check failures go to log-analyzer and fix-agent — tasks: T-009, T-010, T-013
- [ ] E-AC-6: quick-reviewer reports only on T-001's criteria; check and review fixes share one bounded budget, re-review prior ids and end in a limit gate — tasks: T-008, T-010, T-011
- [ ] E-AC-7: a finished quick run is one merge on `orch/<run>` with no epic or final phase; memory-manager runs only when `project.memory-project` is set; a clean run spawns only orchestrator, scout, implementer, reviewer (+ memory) — tasks: T-001, T-002, T-010, T-013
- [ ] E-AC-8: context.yaml has pack entries for the quick agents and state.json records stage, baseline, fix cycles and worktree — tasks: T-001, T-009
- [ ] E-AC-9: `/orch-implement` baselines `orch/<run>` once before the first task (not again on resume), offers the same gate, and ignores matching failures for tasks and the epic without fix cycles — tasks: T-002, T-004, T-005, T-006, T-007, T-014
- [ ] E-AC-10: `checks.baseline` defaults to `true` and `false` turns the baseline off in both flows, implemented by one script — tasks: T-004, T-007, T-010
- [ ] E-AC-11: the new agents render and the docs describe the flow, gates, setting and baseline stage — tasks: T-008, T-010, T-015, T-016

## UI verification
none

## Context
- Orchiestra: bash + jq scripts in `scripts/`, system config in `config/` (agents, workflows, policies, hooks, skills); layered config read with `orch-config`.
- Workflows: `config/workflows/{planning,implementation}.yaml`; gate options in `config/policies/retries.yaml` `ask-user.options.<workflow>.<gate>.<ask>`.
- Run state: `scripts/orch-state` (`:72-101` new); spawns: `scripts/orch-spawn` (`:39-40` workflow label); worktrees: `scripts/orch-worktree` (`:21` pseudo-task `final`).
- Checks run through `config/hooks/hooks.json` → `config/hooks/scripts/run-project-check.sh` (Docker lock + teardown; does not log events).
- Orchestrator pattern: `config/agents/implementation-orchestrator.md`.
- New interface: `orch-baseline run <run> <wt>` (0 clean/disabled, 3 failing) · `decide <run> continue|fix-first|abort [--task T]` · `new-failures <run> --task <T|epic> <id>...` (0 none new, 3 some) · `note <run>`. State under `baseline`.
- Quick task file: `<run dir>/plan/T-001.md`, `epic` = run id; agents get the path through their packs.
- Quick workflow ids: run `q-*`, state task `T-001`, result `results/quick-result.md`, reviews `reviews/T-001-ac[-r<n>].md`.

## Constraints
- Existing agents stay unchanged except implementation-orchestrator.
- Follow existing patterns (orch-* scripts, hooks.json, retries.yaml options, render-agents.sh, config-reference).
- No new test harnesses or evals; verify with `bash -n`, `scripts/doctor.sh`, scratch-project commands and manual trials.
- Worktrees read the main checkout's config (`~/.config/orchiestra` links to it): test worktree config with `ORCH_HOME="$PWD/config"`. In scratch projects unset `ORCH_PROJECT ORCH_RUN ORCH_TASK`.
- Project checks only through `run-project-check.sh`. Quick runs: one task, one worktree, nothing written to `.orchiestra/plans/`.

## Decisions
| # | Decision | Rejected alternatives | Why |
|---|---|---|---|
| ADR-1 | Baseline is one script, `scripts/orch-baseline`, matching by hook id | Prose in both orchestrators; generic `orch-checks` runner | One definition of matching; small change to the working check path. A new failure inside an already failing check is not detected |
| ADR-2 | `quick` is a third workflow reusing implementation and shared agents; doctor gets an explicit allow-list | Quick as a profile of implementation; moving agents to `shared` | Keeps `/orch-implement` risk low and existing agents unchanged |
| ADR-3 | Quick task lives in the run dir; path passed via packs; epic = run id | Throw-away epics in `.orchiestra/plans/` | No plan clutter, no agent changes |
| ADR-4 | `/orch-implement` baselines in pseudo-task worktree `baseline` from `orch/<run>`, removed after | Running in the main tree or the first task's worktree | Clean tree; not counted as a task |
| ADR-5 | Only post-task hooks are baselined; final-checks filter only ids in the baseline | Baselining post-epic hooks | Cost; ui-verify needs an epic |
| ADR-6 | `checks.baseline` is a reserved boolean, default `true` | Top-level `baseline.enabled` | Name given by the user, confirmed by approval |
| ADR-7 | A too-big quick run hands over to `/orch-plan` by referencing its research.md | Changing the planning flow | Planning already copies referenced artifacts |

## Risks
| Risk | Likelihood | Impact | Mitigation (task id) |
|---|---|---|---|
| R-1 unchanged agents ignore the pack's task path | M | M | Pack first line gives the path; trial with fallback (T-009, T-013) |
| R-2 hook-id matching hides a new failure in a failing check | M | M | Documented; gate shows log tails; fix-first (T-005, T-015) |
| R-3 baseline exceeds the Bash tool cap | M | M | Background + poll; idempotent script (T-004, T-007, T-010) |
| R-4 default `true` changes existing runs | M | L | Off switch, documented (T-004, T-015) |
| R-5 doctor allow-list hides mis-wiring | L | L | Explicit exception plus negative check (T-003) |
| R-6 baseline worktree left behind or counted as task | L | M | State key `baseline`, idempotent create (T-002, T-007) |
| R-7 hook events logged twice | L | L | Orchestrator prose says the script logs (T-007) |
| R-8 `checks.baseline` sits in the name → command map | L | L | Reserved key documented (T-004, T-015) |
| R-9 memory note links a non-existent epic note | M | L | Accepted; pack states epic = run id (T-009) |
| R-10 no automated tests | M | H | doctor.sh, bash -n, manual trials (T-013, T-014) |

## Tasks and execution order
| Task | Title | Depends on | Type | Risk | Files |
|---|---|---|---|---|---|
| T-001 | Teach orch-state and orch-spawn the quick workflow | none | infra | high | scripts/orch-state, scripts/orch-spawn |
| T-002 | Add the baseline pseudo-task worktree and run-dir merge title to orch-worktree | T-001 | infra | high | scripts/orch-worktree |
| T-003 | Let orch-config and doctor.sh accept the quick workflow | none | infra | high | scripts/orch-config, scripts/doctor.sh |
| T-004 | Add orch-baseline run and the checks.baseline setting | T-001 | feature | high | scripts/orch-baseline, config/orchiestra.json |
| T-005 | Add orch-baseline decide, new-failures and note | T-004 | feature | high | scripts/orch-baseline |
| T-006 | Add the baseline stage and gate to the implementation workflow | T-005 | config | medium | config/workflows/implementation.yaml, config/policies/retries.yaml |
| T-007 | Teach implementation-orchestrator the baseline | T-002, T-005, T-006 | config | medium | config/agents/implementation-orchestrator.md |
| T-008 | Add the quick-scout and quick-reviewer agents | T-003 | feature | low | config/agents/quick-scout.md, config/agents/quick-reviewer.md |
| T-009 | Add context-pack entries for the quick flow | none | config | low | config/policies/context.yaml |
| T-010 | Add the quick-orchestrator agent | T-005, T-008, T-009 | feature | medium | config/agents/quick-orchestrator.md |
| T-011 | Add the quick workflow graph and its gate options | T-001, T-003, T-010 | config | medium | config/workflows/quick.yaml, config/policies/retries.yaml |
| T-012 | Add the /orch-qimpl launcher skill | T-011 | feature | medium | config/skills/orch-qimpl/SKILL.md, scripts/doctor.sh |
| T-013 | Trial the quick flow end to end and fix what it exposes | T-002, T-012 | test | medium | config/agents/quick-orchestrator.md, config/policies/context.yaml, config/skills/orch-qimpl/SKILL.md |
| T-014 | Trial the baseline in /orch-implement and fix what it exposes | T-007 | test | medium | config/agents/implementation-orchestrator.md, config/workflows/implementation.yaml, scripts/orch-baseline |
| T-015 | Document the quick workflow and baseline in the reference docs | T-007, T-012 | docs | low | docs/config-reference.md, docs/architecture.md, README.md |
| T-016 | Add quick flow docs and show the baseline in the implementation flow docs | T-007, T-012 | docs | low | docs/flows/quick.md, docs/flows/quick.html, docs/flows/implementation.md, docs/flows/implementation.html |

## Changelog
none
