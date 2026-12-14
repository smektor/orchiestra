---
id: E-project-registry
title: Add a global project registry and the orch-projects command
status: approved
created: 2026-12-14
source-run: p-20261214-0933-project-registry
supersedes: none
risk: medium
tasks: T-001, T-002, T-003, T-004, T-005
ui-verify: off
---
# Global project registry, phase 1

## Objective
Each project's checkouts on this machine are recorded in a small `project.json` next to its run history in the store. A new `orch-projects` command lists registered projects, shows one, and prunes checkouts that no longer exist. A registry problem never blocks setup or a run.

## Scope
- In: `project.json` per project; registration from `project-init.sh` and `orch-state new`; `scripts/orch-projects` (`list`, `show <name>`, `prune [--dry-run]`); `doctor.sh` PATH check; docs.
- Out: other subcommands or registration points; migration or backfill (a checkout appears after its next setup or run); any change to `runs/`; new test or eval files (user preference); explaining files other than `orchiestra.json`; flagging reused folders or renamed projects.

## Acceptance criteria (epic level)
- [ ] E-AC-1: after `project-init.sh` and after `orch-state new`, the checkout's canonical main-tree path is listed once in `projects/<project.name>/project.json`, whose only keys are `version`, `name`, `checkouts[].path`, `checkouts[].last-seen` — tasks: T-001, T-002
- [ ] E-AC-2: parallel registrations leave valid JSON with every path, and a broken or unwritable record only produces a warning while both commands still succeed (`orch-state new` stdout stays the run id) — tasks: T-001, T-002
- [ ] E-AC-3: `orch-projects list` shows every registered project with its checkouts (exists/missing) and its newest run with status, or `no runs` — tasks: T-003
- [ ] E-AC-4: `orch-projects show <name>` shows checkouts, all runs newest first and `orch-config explain orchiestra.json` for each existing path; `list` and `show` write nothing — tasks: T-003
- [ ] E-AC-5: `orch-projects prune` removes only missing paths from the registry, reports each, supports `--dry-run`, and never touches `runs/` — tasks: T-004
- [ ] E-AC-6: `doctor.sh` checks `orch-projects`, and README, architecture and project-setup docs describe the command and the registry — tasks: T-005

## UI verification
none

## Context
- Store root: `${XDG_STATE_HOME:-~/.local/state}/orchiestra/projects/<project.name>/`, today holding only `runs/`. It is derived only in `scripts/lib.sh` (`store_runs_dir`, `lib.sh:51`).
- `scripts/lib.sh`: `find_project` (`:9-22`, maps a linked worktree to the main tree), `valid_project_name` (`:45`), `project_name` (`:47-50`, `die`s; callers need `|| exit 1`).
- Call sites: `scripts/orch-state` `new` (ends with `echo "$run"`; stdout is the run id and callers parse it), `scripts/project-init.sh` (`valid_project_name "$pn"` block after the config is written).
- Record format: `{"version":1,"name":"<name>","checkouts":[{"path":"/abs/canonical","last-seen":"YYYY-MM-DDTHH:MM:SSZ"}]}`.
- Interfaces from T-001 (in `lib.sh`): `store_projects_dir`, `store_project_dir <name>`, `registry_valid <file>`, `registry_lock <name>`, `registry_write <name>` (JSON on stdin), `register_checkout <dir>`.
- Patterns: atomic update `scripts/orch-state:33`; `flock` on an fd `config/hooks/scripts/run-project-check.sh:28-33`; script header, `usage`, `--dry-run` `scripts/orch-migrate-runs`; tolerant iteration over runs `scripts/orch-metrics:15-22`.
- `apply-system.sh` links every executable `scripts/orch-*` into `~/.local/bin`.

## Constraints
- Bash + jq only; `set -euo pipefail`; `--help`; idempotent; `--dry-run` for commands that write outside the repo (`docs/architecture.md` §12).
- No new test or eval harness and no test files. Verify with the one-off commands in each task; this replaces the test budget of `decomposition.yaml`.
- Verify commands are bash (the login shell is zsh: run them with `bash`). Run them from the worktree root against throwaway folders, with `ORCH_HOME="$PWD/config"` and `scripts/…` paths, not the installed commands. Never run `install.sh` or `apply-system.sh` without `--dry-run`.
- A project name passes `valid_project_name` before any path is built from it.
- An unparsable or unreadable `project.json` is never overwritten or deleted.
- Writers lock the project's store folder (no lock files) and replace the file atomically; readers take no lock and create nothing.
- Nothing under `runs/` is created, changed or removed by the registry code.

## Decisions
| # | Decision | Rejected alternatives | Why |
|---|---|---|---|
| 1 | A thin `projects/<name>/project.json` beside `runs/` holds `{version,name,checkouts}` only; run status and config are read live | Derive projects from `run.json` `project-path` | Init without runs would register nothing; runs without `run.json` would be invisible; `prune` would have nothing to edit |
| 2 | Helpers in `lib.sh`, one new `orch-projects` script for read and prune | A public `orch-projects register` subcommand called by both sites | Exceeds `list/show/prune`; couples call sites to the installed command |
| 3 | Registration is best-effort: called in a subshell, any failure becomes a stderr warning | Fail the command | The registry must never block work |
| 4 | Writers `flock` the store folder and use `mktemp`/`mv`; readers take no lock; without `flock` write unlocked with a warning | Lock files | No extra files in the store; `list`/`show` stay read-only |
| 5 | A checkout is identified by the `pwd -P` of its main tree; linked worktrees are never registered | Logical path | One checkout, one entry |
| 6 | `prune` edits only the registry; a record left with no paths is deleted, the folder and `runs/` stay | Delete the project folder | Run history is never touched |
| 7 | "Last run" is per project (checkouts share history), ordered by the run id's `YYYYMMDD-HHMM` part | Plain id sort | A plain sort groups by workflow letter |
| 8 | `prune` has no prompt and takes no project argument, but has `--dry-run` | Confirmation prompt | Scripts convention §12 |
| 9 | The session grant stays `runs/`-only; widen it to `projects/<name>/` only if a probe shows registration refused | Widen up front | Registration is done by bash scripts and degrades to a warning |

## Risks
| Risk | Likelihood | Impact | Mitigation (task id) |
|---|---|---|---|
| R-1: a failure in registration aborts `orch-state new` or init; `set -e` is also off inside a subshell used with `\|\|`, so unchecked errors run on | M | H | Subshell plus explicit error checks (T-001, T-002) |
| R-2: agent or launcher sessions are not granted `projects/<name>/`, so the write is refused | M | L | Real-store probe from the implementer session (T-002 AC-4). The launcher path cannot be probed unattended (nested `claude -p` is denied): after merge the user may run one headless `acceptEdits` probe from their own shell. Failure degrades to a warning |
| R-3: no `flock` (macOS), a concurrent update can be lost | L | L | Atomic `mv`, warning; the next run re-adds the path (T-001) |
| R-4: wrong "last run" from a plain sort | M | L | Sort on the timestamp part (T-003 AC-1) |
| R-5: `orch-config explain` silently succeeds for a missing path | H | L | Check the path first, print `missing` (T-003 AC-2) |
| R-6: `prune` removes a temporarily unmounted checkout | L | L | Registry-only edit, `--dry-run`, re-added by the next run (T-004) |
| R-7: worktree edits tested against the main checkout's installed scripts | M | M | `scripts/…` paths and `ORCH_HOME` (Constraints) |

## Tasks and execution order
| Task | Title | Depends on | Type | Risk | Files |
|---|---|---|---|---|---|
| T-001 | Add the registry helpers to lib.sh | none | feature | high | scripts/lib.sh |
| T-002 | Register checkouts from project-init.sh and orch-state new | T-001 | feature | medium | scripts/orch-state, scripts/project-init.sh |
| T-003 | Add orch-projects with list and show | T-001 | feature | high | scripts/orch-projects |
| T-004 | Add orch-projects prune | T-003 | feature | high | scripts/orch-projects |
| T-005 | Check orch-projects in doctor.sh and document the registry | T-002, T-004 | docs | medium | scripts/doctor.sh, README.md, docs/architecture.md, docs/project-setup.md |

## Changelog
none
