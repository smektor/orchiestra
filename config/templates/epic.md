---
id: E-NNN-slug
title: <short imperative title>
status: draft
created: YYYY-MM-DD
source-run: p-YYYYMMDD-HHMM-slug
supersedes: none
risk: medium
tasks: T-001, T-002
ui-verify: off
---
# <Epic title>

## Objective
<!-- 2–4 sentences: the user-visible outcome and why it matters. -->

## Scope
- In: <what this epic changes>
- Out: <what it explicitly does not change>

## Acceptance criteria (epic level)
<!-- Verified by final-reviewer. Each is testable and references the tasks that satisfy it. -->
- [ ] E-AC-1: <observable behaviour> — tasks: T-001, T-002
- [ ] E-AC-2: <…>

## UI verification
<!-- Optional. Used only when the project configures `checks.ui-verify`. The frontmatter key
     `ui-verify: on|off` decides whether the check runs (`ui-verify: off` or a missing key = skip).
     Body: `none`, or one fenced block with one `agent-browser <subcommand> [args]` line per step,
     each with a `# (E-AC-n)` trailing comment. Credentials only as `{{ui-user}}`/`{{ui-password}}`. -->
none

## Context
<!-- Given to every task-implementer (context.yaml pack). Facts only: relevant modules,
     existing patterns to follow (file:line), interfaces between tasks. <= 40 lines. -->

## Constraints
<!-- Also given to every implementer: conventions, forbidden approaches, compatibility,
     performance budgets, security requirements. -->

## Decisions
<!-- From the approved plan: decision, alternatives rejected, why. Memory-manager stores these. -->
| # | Decision | Rejected alternatives | Why |
|---|---|---|---|

## Risks
| Risk | Likelihood | Impact | Mitigation (task id) |
|---|---|---|---|

## Tasks and execution order
<!-- Mirror of task frontmatter; the task files are authoritative. -->
| Task | Title | Depends on | Type | Risk | Files |
|---|---|---|---|---|---|
| T-001 | | — | | | |

## Changelog
<!-- Planning-session reuse only: what changed vs the previous version and why
     (implementation finding, new requirement). Newest first. -->
