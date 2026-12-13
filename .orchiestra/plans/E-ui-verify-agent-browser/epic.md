---
id: E-ui-verify-agent-browser
title: Add an optional ui-verify browser check with agent-browser
status: approved
created: 2026-12-11
source-run: p-20261212-1927-ui-verify-post-epic
supersedes: none
risk: high
ui-verify: off
tasks: T-001, T-002, T-003, T-004, T-005, T-006, T-008, T-009, T-010, T-013, T-014, T-011, T-012
---
# Add an optional ui-verify browser check with agent-browser

## Objective
A project with a web UI can opt in to a `ui-verify` check that runs once per epic, after `build` and `test-epic`, in the `final` worktree. For an epic with a non-minor, user-visible UI change the user is asked at plan approval whether to run it; the runner then starts the app, runs the steps from `epic.md` in a real browser through `agent-browser`, saves screenshots and console output as evidence, and fails on a failing step or page error. A failure goes through final diagnosis and the final fix cycle. Projects that do not opt in, and epics with the check off or without steps, are unaffected.

## Scope
- In: a new runner `config/hooks/scripts/ui-verify.sh`; `ui-verify.*` settings; the post-epic hook; the epic-template field and section; architect, approval-gate, designer and validator guidance; final diagnosis, fix, review and approval handling of the evidence; init detection, project setup and doctor; docs.
- Out (deferred, with the plan's reason):
  - OOS-1..6 of the requirements are not delivered.
  - Per-task browser runs: the check is per epic only, so `ORCH_TASK` other than `epic` skips.
  - No test harness or test files (project preference); verification is manual commands.
  - The first final review sees no screenshots, because review runs before final checks (order unchanged).

## Acceptance criteria (epic level)
<!-- Verified by final-reviewer. Each is testable and references the tasks that satisfy it. -->
- [ ] E-AC-1 (FR-1, FR-6, FR-10, NFR-1): `ui-verify` is a post-epic hook running `run-project-check.sh ui-verify`; without `checks.ui-verify` it prints "not configured, skipping" and exits 0; the epic template has `ui-verify: off` and an optional `## UI verification` section defaulting to `none`; task files have no such section. — tasks: T-002
- [ ] E-AC-2 (FR-2, FR-3, FR-4, FR-5): init detects a web UI and offers the option with `None` recommended; project setup writes `checks.ui-verify` and `ui-verify.*`; doctor reports a missing tool or hook/lock entry only for configured projects. — tasks: T-002, T-009, T-010
- [ ] E-AC-3 (FR-8, FR-10, FR-11, C-3): the architect proposes steps only for a configured project and a non-minor, user-visible UI change; designer writes them into `epic.md`; validator checks their shape and that they match the user's answer. — tasks: T-008
- [ ] E-AC-4 (FR-9, FR-10): plan approval asks the yes/no question, never assumes an answer, and records it; `off` is honoured by the runner, also when edited mid-run. — tasks: T-003, T-013
- [ ] E-AC-5 (FR-12, FR-13, C-5): the runner skips without starting anything when off or without steps; otherwise it starts the app itself, waits for health, and stops it on every exit path. — tasks: T-003, T-004
- [ ] E-AC-6 (FR-14): a failing step, an error-level console message or a page error fails the check; the browser session is closed on pass, failure and SIGTERM. — tasks: T-001, T-005
- [ ] E-AC-7 (FR-7, FR-16, C-4, C-6): the check runs under the Docker lock in compose projects; a failure goes to final diagnosis and the single final fix cycle at epic scope, and environment failures go to the user. — tasks: T-002, T-004, T-014
- [ ] E-AC-8 (FR-15): screenshots, console and error output are saved under `<run>/evidence/ui-verify/epic/`, given to log-analyzer, final fix and final-reviewer, and the path is shown at final approval. — tasks: T-005, T-014
- [ ] E-AC-9 (NFR-2): credentials live only in the local layer, `epic.md` references them as placeholders, and their values appear in no log or runner output. — tasks: T-006, T-009
- [ ] E-AC-10 (FR-11, NFR-3): steps are never run through a shell; shell metacharacters, unlisted subcommands, rejected flags and `--session` are refused. — tasks: T-001, T-003, T-005
- [ ] E-AC-11 (NFR-4): the app can be started either as a compose service or as a command. — tasks: T-004
- [ ] E-AC-12 (NFR-5): the hook allows 900 s and the orchestrator runs it in the background when it can exceed the Bash cap. — tasks: T-002, T-014
- [ ] E-AC-13 (FR-17, C-7): docs describe the settings, the post-epic hook, the question and off switch, the step format, installation and the Docker notes, and every post-epic check list includes the optional `ui-verify`, except the two check diagrams kept unchanged by C-9 (`docs/project-setup.md`, the project-setup skill). — tasks: T-011, T-012

## UI verification
none

## Context
- Checks run only through `config/hooks/scripts/run-project-check.sh <name> [WORKDIR]`: reads `checks.<name>` from the effective `orchiestra.json` of `$ORCH_PROJECT` (line 15-18), unset → exit 0; locked checks run under `ORCH_DOCKER_LOCK_HELD=1` and `COMPOSE_PROJECT_NAME=orch-<run>-<task>` (lines 21-44), then `docker compose down`.
- A hook id's command is decided only by `config/hooks/hooks.json` `run`; post-epic hooks run in the `final` worktree with `ORCH_RUN`, `ORCH_TASK=epic`.
- Settings are layered and deep-merged: system `config/orchiestra.json` < user < project `.orchiestra/orchiestra.json` < local; arrays are replaced; `null` values are dropped from the effective result. Read with `scripts/orch-config get orchiestra.json`.
- The local layer is gitignored and exists only in the main tree: read config from `$ORCH_PROJECT`, not from a worktree.
- `orch-config` reads the system layer from `$ORCH_HOME`, else `~/.config/orchiestra` (symlink to the MAIN checkout's `config/`). In a worktree set `ORCH_HOME="$PWD/config"` and `ORCH_USER_HOME=/nonexistent`.
- Agent sessions export `ORCH_RUN`, `ORCH_TASK`, `ORCH_EPIC`, `ORCH_PROJECT`; unset them in fixtures.
- Run files: `<project>/.orchiestra/runs/<run>/state.json` (`.epic`); `<run>/plans/` is a copy of the epic folder (`scripts/orch-state:50-53`), so its epic file is `<run>/plans/epic.md`.
- Interfaces between tasks:
  - T-001: `.orchiestra/plans/E-ui-verify-agent-browser/agent-browser-cli.md` (CLI facts, `## Allow-list`, `## Rejected flags`).
  - T-002: keys `ui-verify.{base-url,health-url,start.compose-service,start.command,health-timeout-s,credentials.{user,password}}`; epic.md `ui-verify: on|off` (missing = off) and `## UI verification`.
  - T-003..T-006: runner `ui-verify.sh`, no arguments, cwd = worktree. Exit 0 pass or skip, 1 verification/config failure, 2 internal, 69 environment failure with first line `ui-verify: environment failure: <reason>`.
  - T-008/T-013: plan.md `ui-verify: proposed|none`; `feedback/ui-verify.md` holds `ui-verify: on|off`.

## Constraints
- Bash + jq, plus `curl`, `setsid` and (opt-in only) `agent-browser`. No new test harness or test files: verify with the commands in each task, in temporary directories.
- Steps are data: never pass step text to a shell or `eval`.
- Credential values never appear in task files, committed files, logs or runner output.
- Docker: never pass `-v` to `down`; never touch another compose project, volumes or images.
- Do not write to the real `~/.claude` or `~/.config` while implementing; use a temporary `HOME`. The only exception is installing `agent-browser` in T-001.
- Projects that do not configure `checks.ui-verify` see no behaviour change and no new doctor output.
- Reuse the existing Docker lock; add no second mechanism.
- Judgement about when to verify is agent guidance text, not a rule engine; the check diagrams in `docs/project-setup.md` and the project-setup skill stay as they are.

## Decisions
<!-- From the approved plan: decision, alternatives rejected, why. Memory-manager stores these. -->
| # | Decision | Rejected alternatives | Why |
|---|---|---|---|
| ADR-1 | Settings live in a top-level `ui-verify` key with system-default nulls; credentials only in the local layer, referenced by placeholders | Flags in the `checks.ui-verify` command string; `.env` | Documentable and editable by setup; `.env` is not in worktrees unless linked |
| ADR-2 | `ui-verify` runs once per pass as a post-epic hook, with no lock-skip probe | Per-task hook with `docker-lock.skip-probe` | One run per epic verifies the whole change and makes the probe needless |
| ADR-3 | Steps live in `epic.md`, one `agent-browser` command line each, validated and tokenised without a shell; the runner forces `--session` | Shell snippets | No injection through plan files |
| ADR-4 | The runner owns the app it starts: refuses if health already answers, stops its process group or compose project on every exit path | Relying on the lock teardown; agents starting the app | Non-compose projects have no teardown; avoids verifying a foreign app |
| ADR-5 | Evidence lives in `<run>/evidence/ui-verify/epic/`, given to log-analyzer, final fix and final-reviewer; path shown at final approval | Per-task folders | One run per epic |
| ADR-6 | The yes/no answer is an extra required answer at plan approval | A new gate or gate option; editing at publish time | Fewest stops; gate options stay unchanged |
| ADR-7 | Post-epic diagnosis and fix work at epic scope | Attributing the failure to one task | The check covers the merged epic |

## Risks
| Risk | Likelihood | Impact | Mitigation (task id) |
|---|---|---|---|
| R-1 `agent-browser` CLI differs from the assumed one | H | H | Spike first (T-001) |
| R-2 Orphaned app or browser processes hold ports | M | H | Process-group kill, own compose project, traps (T-004, T-005) |
| R-3 The yes/no answer is lost in relay and the check silently stays off | M | H | Ask again without an answer; validator compares (T-013, T-008) |
| R-4 Credential leakage | M | H | Placeholders, redaction, local layer only (T-006, T-009) |
| R-5 Final fix cycle is shared with build and test-epic | M | M | Accepted; extra fix can be requested |
| R-6 log-analyzer misattributes an epic failure | M | M | Epic files-changed and environment rule (T-014) |
| R-7 Layers that replace `hooks.post-epic` / `docker-lock.checks` miss `ui-verify` | M | M | Doctor warning (T-010), docs (T-011) |
| R-8 Lock wait + app start + steps exceed the Bash cap | M | M | Hook timeout 900 s (T-002), orchestrator note (T-014) |
| R-9 Final reviewer does not see screenshots on the first pass | L | M | Accepted; documented (T-011) |
| R-10 An epic with the check off still waits for the lock once | L | M | Accepted; documented (T-011) |
| R-11 Health URL already up from another stack | L | M | Fail before start as environment failure (T-004) |
| R-12 No test harness; verification is manual | M | L | Verification commands per task |

## Tasks and execution order
| Task | Title | Depends on | Type | Risk | Files |
|---|---|---|---|---|---|
| T-001 | Confirm the agent-browser CLI contract | — | docs | low | 1 |
| T-002 | Add ui-verify settings, post-epic hook and epic template field | — | config | medium | 4 |
| T-003 | Add the ui-verify runner: epic lookup, skip rules, step validation | T-001, T-002 | feature | low | 1 |
| T-004 | Start, health-check and stop the app in the runner | T-003 | feature | high | 1 |
| T-005 | Run the steps in the browser, save evidence, clean up | T-001, T-004 | feature | low | 1 |
| T-006 | Substitute and redact UI credentials | T-005 | feature | high | 1 |
| T-008 | Teach planning agents the epic UI verification section | T-002, T-003 | feature | medium | 4 |
| T-009 | Offer ui-verify in project init and setup | T-001, T-002 | feature | high | 2 |
| T-010 | Check ui-verify prerequisites in doctor | T-002 | feature | medium | 1 |
| T-013 | Ask about browser verification at plan approval | T-008 | feature | high | 3 |
| T-014 | Teach implementation agents the epic run and evidence | T-005, T-008 | feature | medium | 5 |
| T-011 | Document ui-verify settings, setup and behaviour | T-006, T-008, T-009, T-010, T-013, T-014 | docs | low | 3 |
| T-012 | Add ui-verify to the post-epic check lists | T-011 | docs | low | 6 |

T-007 (skip probe) is superseded and not executed.

## Changelog
<!-- Planning-session reuse only: what changed vs the previous version and why
     (implementation finding, new requirement). Newest first. -->
- 2026-12-12 (p-20261212-1927-ui-verify-post-epic): `ui-verify` moved from a per-task hook to a post-epic hook with a yes/no question at plan approval. Added T-013, T-014; changed T-002..T-006, T-008..T-012; superseded T-007.
