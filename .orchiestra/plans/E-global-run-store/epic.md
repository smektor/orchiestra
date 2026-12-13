---
id: E-global-run-store
title: Move run data to a global per-machine run store
status: approved
created: 2026-12-07
source-run: p-20261207-1402-global-run-store
supersedes: none
risk: high
tasks: T-001, T-002, T-003, T-004, T-005, T-006, T-007
---
# Global per-machine run store

## Objective
Run data moves to `${XDG_STATE_HOME:-~/.local/state}/orchiestra/projects/<project.name>/runs/`, so run history survives repo deletion, moves, re-clones and re-branching. Each project's `.orchiestra/runs` becomes a symlink to that folder, so agents, skills, hooks and scripts keep using `.orchiestra/runs/...`. Each run records its provenance, a copy of its plans and, for implementation runs, its code change. Existing runs on this machine are migrated last.

## Scope
- In: store/link helpers, required `project.name`, `run.json`, plan copies, `diff.patch`, doctor and project setup, write permission for the store if needed, per-checkout run auto-pick, docs, `orch-migrate-runs` and the migration of existing runs.
- Out: worktrees (stay in `~/.cache`), Basic Memory, a configurable store root, a separate end-of-run command, adding `run.json` to older runs (Q-8), test files or test harnesses.

## Acceptance criteria (epic level)
- [ ] E-AC-1 (FR-1, FR-2, FR-9): a new run is stored under the store folder keyed by `project.name` only, and is readable and writable through `<project>/.orchiestra/runs/<run>` — tasks: T-001, T-004
- [ ] E-AC-2 (FR-3, FR-4, FR-5): with `project.name` unset, empty, containing `/`, `.` or `..`, `orch-state new` fails and writes nothing; `doctor.sh` reports it; project setup asks for a name — tasks: T-001, T-003
- [ ] E-AC-3 (FR-10, FR-11, FR-13): a missing link is recreated at `orch-state new` and `orch-spawn`; a real `runs` directory refuses the run and names `orch-migrate-runs`; `git status` never lists the link — tasks: T-001
- [ ] E-AC-4 (FR-6, FR-7, FR-8): each new run has `run.json` (end date set at a final status) and `plans/`; finished implementation runs have a patch that applies to the recorded commit — tasks: T-002
- [ ] E-AC-5 (FR-12): docs, the init templates and the setup skill describe the new location and the required name — tasks: T-003, T-006
- [ ] E-AC-6 (FR-14, FR-15): existing real `runs` directories under `~/Documents/code` are moved into the store without overwriting anything, and every move and skip is reported — tasks: T-007
- [ ] E-AC-7 (NFR-2): spawned agents and launcher-like sessions write through the link with no permission denial — tasks: T-004
- [ ] E-AC-8 (Q-9): skills that auto-pick a run consider only runs started from the current project path — tasks: T-005

## Context
- Bash scripts in `scripts/`; shared helpers in `scripts/lib.sh` (`die`, `find_project`, `repo_name`, `$ORCH_REPO`). Only `jq`, `git` and `hc` are used.
- `scripts/orch-state` resolves `sdir` from `paths.state` (`.orchiestra/runs`) and `rdir()` = `$proj/$sdir/<run>`; `new` and `set` are `case` branches.
- `scripts/orch-spawn` computes `rundir="$proj/$sdir/$RUN"` after reading config.
- Effective config: `ORCH_PROJECT=<proj> "$ORCH_REPO/scripts/orch-config" get orchiestra.json`.
- XDG dir pattern: `scripts/orch-worktree` (`wtdir`). `scripts/apply-system.sh` links every executable `scripts/orch-*` into `~/.local/bin`.
- Interfaces added by T-001 in `scripts/lib.sh`: `valid_project_name <name>`, `project_name <proj>`, `store_runs_dir <name>`, `ensure_run_link <proj> <sdir>`.
- `run.json` (T-002): `{"project-path","start","end","repos":[{"path","remotes":{},"branch","commit"}]}`.
- Command added by T-007: `orch-migrate-runs [--dry-run] [root…]`, default root `~/Documents/code`.

## Constraints
- C-1: the project connects to the store by a symlink at `.orchiestra/runs`. C-2: plans are copied into runs, never moved. C-3: migration is the last task. C-4: `paths.state` keeps its value and means the in-project link location.
- No new config keys. The store holds only run files and patches (NFR-1).
- Smallest change that fully solves the task. Do NOT add test files, test directories or harnesses (user requirement; this overrides any default to write tests). Each AC is verified by running its command once against throwaway directories; record the commands in the result's `tests-run`.
- Agent sessions have `ORCH_PROJECT`, `ORCH_RUN` and the installed scripts on PATH. In verification always override `ORCH_PROJECT`, `ORCH_RUN`, `XDG_STATE_HOME`, `ORCH_HOME` and call scripts by their worktree path, or you will act on the real project.

## Decisions
| # | Decision | Rejected alternatives | Why |
|---|---|---|---|
| ADR-1 | Link-centric store; store path derived in `lib.sh`, not configurable | Scripts write to the store directly | One path scheme, fewer edits |
| ADR-2 | `project.name` is required and is one path component; no folder-name fallback; same name = shared history | Key by path | History must survive moves |
| ADR-3 | Run end = `orch-state set <run> status done|aborted|replan|failed` | New `orch-state end` command | A missed call would lose data |
| ADR-4 | The link is ignored through `.git/info/exclude`; templates use the slashless pattern | Trailing-slash pattern | It does not match a symlink |
| ADR-5 | Migration is a reusable command with dry run, no overwrite, atomic rename (copy + verify across filesystems) | One-off manual move | Safety and reporting |
| V-1 | T-004 checks writes with headless `claude -p` (`auto` for spawned agents, `acceptEdits` for a launcher), not with an `orch-spawn` agent and an interactive session as plan P-1 describes. NFR-2 is therefore checked by proxy; approving this epic accepts that | The P-1 method | An unattended implementer cannot drive an interactive session; a headless call is repeatable and reports denials in `permission_denials` |

## Risks
| Risk | Likelihood | Impact | Mitigation (task id) |
|---|---|---|---|
| R-1 writes through the link are prompted or denied | M | H | T-004 |
| The T-004 proxy (V-1) misses a prompt that only a spawned agent or interactive session shows | L | M | T-004; if seen later, apply the T-004 fix for that case |
| R-2 dangling or missing link breaks writes | M | M | T-001 (`ensure_run_link` creates the target) |
| R-3 migration moves the live run of this epic | M | H | T-007 (atomic rename, live runs refused across filesystems) |
| R-4 checkouts sharing a name pick each other's runs | M | M | T-005 |
| R-5 run-id collision across checkouts | L | L | existing "run exists" refusal |
| R-6 new behaviour applies only after merge; skipped projects then refuse runs | M | M | T-001 message, T-006 docs, T-007 report |
| R-7 njusy has a run stuck at `running`, so njusy is skipped (Q-10) | H | L | T-007 report |
| R-8 old installed scripts run in a migrated project before merge | L | L | the link already exists |
| Runs without `run.json` (older, migrated) are no longer auto-picked; they must be named | H | L | T-005, T-006 docs |
| T-007 moves real data during implementation, before its code review | M | H | T-007 (fixture checks and dry run first) |

## Tasks and execution order
| Task | Title | Depends on | Type | Risk | Files |
|---|---|---|---|---|---|
| T-001 | Add the run store, link and name guard | none | feature | high | 5 |
| T-002 | Record run provenance, plan copies and diff patch | T-001 | feature | medium | 1 |
| T-003 | Flag and ask for project.name | T-001 | feature | high | 5 |
| T-004 | Verify and, if needed, allow writes to the store | T-001, T-003 | infra | high | 3 |
| T-005 | Auto-pick only runs of the current project path | T-002 | feature | medium | 3 |
| T-006 | Document the run store | T-001, T-002, T-003, T-004, T-005 | docs | low | 9 |
| T-007 | Migrate existing runs into the store | T-001, T-002, T-003, T-004, T-005, T-006 | migration | high | 1 |

## Changelog
