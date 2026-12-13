---
id: E-flock-docker-checks
title: Run Docker-using checks under a machine-wide lock
status: approved
created: 2026-12-10
source-run: p-20261210-1934-flock-docker-checks
supersedes: none
risk: medium
tasks: T-001, T-002, T-003, T-004
---
# Run Docker-using checks under a machine-wide lock

## Objective
Only one Docker-using check runs on the machine at a time, so parallel Orchiestra runs no longer clash on ports and containers. After such a check, the containers and networks it created are removed, and no volume or user data is ever deleted. Agents are refused direct container start/stop commands.

## Scope
- In: `run-project-check.sh` (lock, owned compose project name, teardown), `docker-lock.*` settings, `doctor.sh` warning, a `PreToolUse` Bash refusal hook and its install, four agent prompts, docs.
- Out (deferred, with the plan's reason):
  - "Volumes included" in FR-3 teardown: dropped on purpose by plan feedback; `down` never gets `-v`. Leftover volumes are cleaned by hand (documented).
  - `checks.setup` and `/orch-project-setup` running Docker: not in any FR; docs say `setup` must not start containers.
  - Extra cleanup after a killed check (a re-run of the same task's check or manual cleanup removes the leftovers).
  - A pre-check for foreign containers/ports; snapshot/diff teardown; indirect Docker use through project scripts.
  - Changes to target projects (files, ports, `.env`); a runtime hook for Gemini/pi; a test harness or test files.

## Acceptance criteria (epic level)
- [ ] E-AC-1 (FR-1): two locked checks on one machine run one after the other, and the lock is free after the holder fails or is killed with SIGKILL. — tasks: T-001
- [ ] E-AC-2 (FR-2): the wait is bounded by `docker-lock.wait-min` (default 30); a timeout exits 75 with a message naming the lock file, and agents treat it as an environment failure. — tasks: T-001, T-003
- [ ] E-AC-3 (FR-3, as amended): after a locked check, `docker compose -p orch-<run>-<task> down --remove-orphans` runs without `-v`, the check's exit code is kept, and a teardown failure only warns. — tasks: T-001
- [ ] E-AC-4 (FR-4): checks not listed in `docker-lock.checks`, and worktrees without a compose file, never wait for or take the lock. — tasks: T-001
- [ ] E-AC-5 (FR-5): in Orchiestra sessions, agent `docker`/compose start and stop commands are refused, and agent prompts route Docker-dependent checks through `run-project-check.sh`. — tasks: T-002, T-003
- [ ] E-AC-6 (FR-6): `apply-system.sh` installs the refusal hook, a second run changes nothing, and `--check` exits 0. — tasks: T-002
- [ ] E-AC-7 (FR-7): docs describe every `docker-lock.*` key, waiting and exit 75, teardown, manual volume cleanup, refused commands and limits. — tasks: T-004

## Context
- Checks run only through `config/hooks/scripts/run-project-check.sh <name> [WORKDIR]` (18 lines): it reads `checks.<name>` from the effective `orchiestra.json`; `test-epic` falls back to `checks.test`.
- Settings are layered and deep-merged: `config/orchiestra.json` (system) < user < project `.orchiestra/orchiestra.json` < local; arrays are replaced; a `null` deletes a key. Read them with `scripts/orch-config get orchiestra.json`.
- `orch-config` reads the system layer from `$ORCH_HOME`, else `~/.config/orchiestra` (a symlink to the MAIN checkout's `config/`). In a worktree, set `ORCH_HOME="$PWD/config"` to see your own edits.
- `orch-spawn` exports `ORCH_RUN`, `ORCH_ROLE`, `ORCH_TASK`, `ORCH_PROJECT` to agent sessions (`scripts/orch-spawn:109-110`).
- Runtime hooks: entries with `runtime-hook` in `config/hooks/hooks.json`, merged into `~/.claude/settings.json` by `scripts/apply-system.sh:33-42`; session gating pattern `config/hooks/scripts/context-limit.sh:7-9`.
- Interfaces between tasks:
  - T-001: `docker-lock.checks|wait-min|file|compose-files`; exit 75; stderr `docker lock wait timed out after <N> min (lock: <path>)`; stdout `waiting for docker lock …`; teardown warnings start `docker-teardown:`; compose project `orch-<run>-<task>`.
  - T-002: hook id `docker-guard`, script `config/hooks/scripts/docker-guard.sh`, optional `matcher` field in `hooks.json`.

## Constraints
- Bash + jq only; no new dependency beyond `flock` and Docker Compose. Keep the change small.
- No test harness or test files: verify with the commands in each task, in temporary directories.
- Never pass `-v`/`--volumes` to `down`, and never remove volumes, images or containers of any project other than `orch-<run>-<task>`.
- Target projects are not modified; `COMPOSE_PROJECT_NAME` is set only in the environment of the check process.
- Settings live in the config layers. Do not write to the real `~/.claude/settings.json` or `~/.config` while implementing; use a temporary `HOME`.

## Decisions
| # | Decision | Rejected alternatives | Why |
|---|---|---|---|
| ADR-1 | Lock file defaults to `~/.cache/orchiestra/docker.lock` (`docker-lock.file`); one OS user per machine | `${XDG_RUNTIME_DIR:-/tmp}/…` | The variable is missing in some sessions, which would split the lock |
| ADR-2 | Locked checks run with `COMPOSE_PROJECT_NAME=orch-<run>-<task>`; afterwards, inside the lock, `down --remove-orphans` without `-v` | `down -v` guarded by pre-existence; snapshot/diff of resource IDs | `-v` on a reusable name can delete user data; snapshot/diff was rejected by the user as too complex |
| ADR-3 | The script's fd holds the lock across command and teardown; the command runs with the fd closed; nested calls skip via `ORCH_DOCKER_LOCK_HELD`; timeout exits 75 | Lock held by the command process | Kernel releases on any exit; no background child keeps the lock; no self-deadlock |
| ADR-4 | Agent Docker start/stop commands are refused by a `PreToolUse` Bash hook gated on `ORCH_ROLE`; `hooks.json` may carry `matcher` | Wrapping the commands; prompt instructions only | The clarify answer requires refusal |

## Risks
| Risk | Likelihood | Impact | Mitigation (task id) |
|---|---|---|---|
| R-1 `PreToolUse` deny semantics unverified (auto mode, subagents) | M | H | Spike first (T-002); fallback exit 2 + stderr |
| R-2 Leftover volumes accumulate | M | M | Accepted; manual cleanup documented (T-004) |
| R-3 Hook timeout (≤900 s) and Bash cap (600 s) are shorter than the lock wait | H | M | Orchestrator and agent rules (T-003) |
| R-4 A project's own `-p` or `container_name:` bypasses the name | L | M | Documented limit (T-004) |
| R-5 `down` misses services in non-default profiles | M | M | Live check in T-001 |
| R-6 Silent lock wait exceeds the parent's `report-timeout-min` | M | M | 30 min default, "waiting" line (T-001), docs (T-004) |
| R-7 Command matcher false positives/negatives | M | L | Over-refusal accepted (T-002) |
| R-8 Gemini/pi get no runtime hook | H | L | Prompt instructions (T-003), documented (T-004) |
| R-9 Nested deadlock / background children holding the lock | L | M | Env bypass and closed fd (T-001) |
| R-10 `checks.setup` or indirect Docker use runs outside the lock | M | L | Deferred; documented (T-004) |

## Tasks and execution order
| Task | Title | Depends on | Type | Risk | Files |
|---|---|---|---|---|---|
| T-001 | Lock Docker-using checks and tear down their compose project | — | feature | high | 3 |
| T-002 | Refuse agent container start/stop commands | — | feature | high | 3 |
| T-003 | Tell agents and the orchestrator how to run Docker checks | T-001, T-002 | feature | medium | 4 |
| T-004 | Document the Docker lock and the guard | T-001, T-002, T-003 | docs | low | 5 |

## Changelog
