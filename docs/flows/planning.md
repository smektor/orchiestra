# Planning flow

Source of truth: [`config/workflows/planning.yaml`](../../config/workflows/planning.yaml), driven by
`orch-planning-orchestrator` (entry point: skill `/orch-plan`). Outcome keys below are exactly the
`next:` keys in the YAML. `blocked` / missing output from an agent never appears as an edge: it goes to
`policies/retries.yaml` rule-set `agent-failure` (retry · escalate-tier · ask-user).

## Stage graph

Rectangles = agent stages, hexagons = user gates, stadium = inline/terminal. Dashed = join children of `discovery`.

```mermaid
flowchart TD
    intake["intake<br/>planning-orchestrator (inline)"]
    discovery{{"discovery (join)<br/>parallel: requirements + code-research"}}
    requirements["requirements<br/>requirements-analyst"]
    code_research["code-research<br/>code-researcher"]
    clarify{{"clarify<br/>gate: user"}}
    architect["architect<br/>planning-architect"]
    approve_plan{{"approve-plan<br/>gate: user<br/>skip-if not approval.plan"}}
    design_tasks["design-tasks<br/>task-designer"]
    validate_tasks["validate-tasks<br/>task-validator"]
    revise_tasks["revise-tasks<br/>task-designer (revision)"]
    ask_user{{"ask-user<br/>gate: user"}}
    approve_tasks{{"approve-tasks<br/>gate: user<br/>skip-if not approval.tasks"}}
    publish["publish<br/>planning-orchestrator (inline)"]
    memory_update["memory-update<br/>memory-manager"]
    end_([end])

    intake -->|new| discovery
    intake -->|reuse| discovery
    intake -->|fail| end_

    discovery -.-> requirements
    discovery -.-> code_research
    requirements -.->|"ok / questions"| discovery
    code_research -.->|ok| discovery

    discovery -->|ok| architect
    discovery -->|questions| clarify
    discovery -->|fail| end_
    discovery -->|"exhausted (retries:clarification = 2)"| architect

    clarify -->|answered| discovery
    clarify -->|abort| end_

    architect -->|ok| approve_plan
    architect -->|questions| clarify
    architect -->|"exhausted (retries:plan-gate = 3)"| approve_plan

    approve_plan -->|approved| design_tasks
    approve_plan -->|rejected| architect
    approve_plan -->|abort| end_

    design_tasks -->|ok| validate_tasks
    validate_tasks -->|pass| approve_tasks
    validate_tasks -->|fail| revise_tasks
    revise_tasks -->|ok| validate_tasks
    revise_tasks -->|"exhausted (retries:task-validation = 2)"| ask_user

    ask_user -->|accept-as-is| approve_tasks
    ask_user -->|edited| validate_tasks
    ask_user -->|replan| architect
    ask_user -->|abort| end_

    approve_tasks -->|approved| publish
    approve_tasks -->|rejected| revise_tasks
    approve_tasks -->|replan| architect
    approve_tasks -->|abort| end_

    publish -->|ok| memory_update
    publish -->|fail| end_
    memory_update -->|ok| end_
    memory_update -->|fail| end_
```

**Service (not a stage):** `code-researcher` may be spawned at any time for `architect`, `design-tasks`,
`revise-tasks`, `validate-tasks` (max 3 per stage) through the Q&A file protocol
`runs/<run>/qa/<n>.q.md → <n>.a.md`.

**Reuse mode:** `intake` sets `mode=reuse` when an existing epic is given; the graph is identical, but every
stage also receives `.orchiestra/plans/<epic>/` and architect/designer produce a changelog.

## Stage table

Paths are relative to `.orchiestra/runs/<run>/` unless they start with `.orchiestra/`. `resume` = behaviour when
a run is resumed on that stage.

| Stage | Agent / gate | Inputs | Outputs | Outcomes → next | Resume |
|---|---|---|---|---|---|
| `intake` | planning-orchestrator (inline) | user request, external artifacts, optional epic id | `input/request.md` | new→discovery · reuse→discovery · fail→end | rerun |
| `discovery` | join of `requirements` + `code-research`; `max-cycles: retries:clarification` | — | — | ok→architect · questions→clarify · fail→end · exhausted→architect | collect |
| `requirements` | requirements-analyst (child of discovery) | `input/`, existing epic (reuse), `feedback/clarify-*.md` | `results/requirements.md` (`questions` when it lists ≥1 "Blocking question") | ok/questions→discovery | collect |
| `code-research` | code-researcher (child of discovery) | `input/request.md`, BaseMemory, codebase | `results/research.md` | ok→discovery | collect |
| `clarify` | gate: user | "Blocking questions" from requirements.md | `feedback/clarify-{n}.md` | answered→discovery · abort→end | ask |
| `architect` | planning-architect; `max-cycles: retries:plan-gate` | requirements.md, research.md, `feedback/plan-*.md`, existing epic | `results/plan.md` (Summary, Options, Decision, Risks, Open questions, Changelog) | ok→approve-plan · questions→clarify · exhausted→approve-plan | rerun |
| `approve-plan` | gate: user (skipped if `approval.plan` false) | plan.md Summary + Risks + Open questions | approval event | approved→design-tasks · rejected→architect · abort→end | ask |
| `design-tasks` | task-designer | plan.md, `templates/epic.md`, `templates/task.md`, `policies/decomposition.yaml` | `draft/<epic>/epic.md`, `draft/<epic>/tasks/T-NNN.md` | ok→validate-tasks | rerun |
| `validate-tasks` | task-validator | `draft/<epic>/`, decomposition.yaml | `results/validation-{n}.json` (`verdict`, per-task findings) | pass→approve-tasks · fail→revise-tasks | rerun |
| `revise-tasks` | task-designer (revision); `max-cycles: retries:task-validation` (counter `state.cycles.validation`) | draft, latest validation JSON, `feedback/tasks-*.md` | draft edited in place + `draft/<epic>/revisions.md` | ok→validate-tasks · exhausted→ask-user | rerun |
| `ask-user` | gate: user | remaining FAIL findings | decision | accept-as-is→approve-tasks · edited→validate-tasks · replan→architect · abort→end | ask |
| `approve-tasks` | gate: user (skipped if `approval.tasks` false) | epic objectives, task table, validator verdict | approval event | approved→publish · rejected→revise-tasks · replan→architect · abort→end | ask |
| `publish` | planning-orchestrator (inline) | draft | `.orchiestra/plans/<epic>/epic.md`, `tasks/T-NNN.md` (status `approved`), `changelog.md` (reuse) | ok→memory-update · fail→end | rerun (idempotent copy) |
| `memory-update` | memory-manager | plan epic.md, plan.md, research.md, approval events | `results/memory.md` | ok→end · fail→end (never blocks) | rerun |

## Typical run (sequence)

New epic, plan approved at first try, one task-validation revision.

```mermaid
sequenceDiagram
    autonumber
    actor U as User
    participant PO as planning-orchestrator (terminal t1)
    participant ST as orch-state / events.jsonl
    participant H as herdr (hc)
    participant RA as requirements-analyst
    participant CR as code-researcher
    participant AR as planning-architect
    participant TD as task-designer
    participant TV as task-validator
    participant MM as memory-manager

    U->>PO: /orch-plan "add OAuth login"
    PO->>ST: orch-state new planning oauth → p-YYYYMMDD-HHMM-oauth
    PO->>H: hc label t1 orch.workflow=planning orch.role=planning-orchestrator
    PO->>ST: stage-enter intake · write input/request.md · stage-exit new
    PO->>ST: stage-enter discovery
    par spawn children
        PO->>H: orch-spawn requirements-analyst → hc run --bg (labels orch.*, orch.parent=t1)
        H-->>RA: session starts (herdr-label-session hook)
        PO->>H: orch-spawn code-researcher → hc run --bg
        H-->>CR: session starts
    end
    PO->>ST: event spawn ×2 (name, model, tier)
    PO->>H: hc wait --children all
    RA-->>PO: hc send t1 "done .orchiestra/runs/<run>/results/requirements.md"
    CR-->>PO: hc send t1 "done …/results/research.md"
    PO->>ST: event report ×2 · stage-exit discovery ok
    PO->>ST: decision (routing: planning-architect → deep)
    PO->>H: orch-spawn planning-architect --stage architect
    AR-->>CR: hc send / qa/1.q.md (optional Q&A)
    AR-->>PO: hc send t1 "done …/results/plan.md"
    PO->>U: gate approve-plan (Summary, Risks, Open questions)
    U-->>PO: approve
    PO->>ST: event approval (approve-plan) · stage-exit approved
    PO->>H: orch-spawn task-designer --stage design-tasks
    TD-->>PO: done draft/<epic>/
    PO->>H: orch-spawn task-validator --stage validate-tasks
    TV-->>PO: done results/validation-1.json (verdict FAIL)
    PO->>H: orch-spawn task-designer --stage revise-tasks (cycles.validation=1)
    TD-->>PO: done draft/<epic>/revisions.md
    PO->>H: orch-spawn task-validator → validation-2.json (PASS)
    PO->>U: gate approve-tasks (task table + verdict)
    U-->>PO: approve
    PO->>ST: event approval (approve-tasks)
    PO->>PO: publish: copy draft → .orchiestra/plans/<epic>/ (status approved)
    PO->>H: orch-spawn memory-manager --stage memory-update
    MM-->>PO: done results/memory.md
    PO->>ST: stage-exit · status done
    PO->>U: epic path + next: /orch-implement <epic-id>
```

Event types written along the way (`events.jsonl`): `stage-enter`, `stage-exit`, `spawn`, `report`, `decision`,
`approval`, optionally `error`, `subagent`, `compaction`. See [herdr.md](../herdr.md) for labels and messages.
