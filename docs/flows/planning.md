# Planning flow

Source of truth: [`config/workflows/planning.yaml`](../../config/workflows/planning.yaml), driven by
`orch-planning-orchestrator` (spawned by the launcher skill `/orch-plan`, which relays gates to the user). Interactive version with a worked example:
[`planning.html`](planning.html). Outcome keys below are exactly the `next:` keys of
the YAML. The header of that file also defines the **rules shared by both workflows**:

- `blocked`, a crash, no report within `retries.yaml` `report-timeout-min`, `handoff` and `question` are **never graph
  edges**. They are handled by the orchestrator: `retries.yaml` rule-set `agent-failure` returns `retry`
  (same-stage re-run, `tier: same|escalate`, not a counted re-entry) or `ask-user`. A `handoff <path>` re-spawns the
  same agent (`--from-handoff`) with the handoff in its pack; the parent runs `orch-state handoff <run> <agent>`, and once one worker chain hands off more than
  `orchiestra.json context.max-handoffs` (2) times the failure kind becomes
  `context-exhausted` → ask `task-too-big`.
- Counters live in `state.json` (`cycles.<stage>`, `failures.<stage>`), start at 0 and move only with
  `orch-state incr` on a real re-entry — never on resume or on a same-stage retry. `max-cycles` = maximum number of
  **re**-entries; entering once more takes `next.exhausted`.
- `end` terminates the run; `end-status: {outcome: status}` sets the final status (`aborted`, `failed`, default `done`).

## Stage graph

Rectangles = agent stages, hexagons = user gates, stadium = terminal. Dashed = join children of `discovery`.
`@return` (ask-user `retry` / `continue`) re-enters the stage stored in `escalation.stage`.

```mermaid
flowchart TD
    intake["intake<br/>planning-orchestrator (inline)"]
    discovery{{"discovery (join)<br/>parallel: requirements + code-research<br/>max-cycles retries:clarification"}}
    requirements["requirements<br/>requirements-analyst"]
    code_research["code-research<br/>code-researcher"]
    clarify{{"clarify<br/>gate: user"}}
    architect["architect<br/>planning-architect<br/>max-cycles retries:plan-gate"]
    approve_plan{{"approve-plan<br/>gate: user<br/>skip-if not approval.plan"}}
    design_tasks["design-tasks<br/>task-designer"]
    validate_tasks["validate-tasks<br/>task-validator"]
    revise_tasks["revise-tasks<br/>task-designer (from validation JSON)<br/>max-cycles retries:task-validation"]
    approve_tasks{{"approve-tasks<br/>gate: user, skip-if not approval.tasks<br/>max-cycles retries:task-gate"}}
    rework_tasks["rework-tasks<br/>task-designer (from user feedback)<br/>resets cycles.revise-tasks"]
    ask_user{{"ask-user<br/>gate: user (escalation.ask)"}}
    ret(["@return: re-enter escalation.stage"])
    publish["publish<br/>planning-orchestrator (inline)"]
    memory_update["memory-update<br/>memory-manager"]
    end_([end])

    intake -->|new| discovery
    intake -->|reuse| discovery
    intake -->|"fail (status failed)"| end_

    discovery -.-> requirements
    discovery -.-> code_research
    requirements -.->|"ok / questions"| discovery
    code_research -.->|ok| discovery
    discovery -->|ok| architect
    discovery -->|questions| clarify
    discovery -->|exhausted| ask_user

    clarify -->|answered| discovery
    clarify -->|"abort (status aborted)"| end_

    architect -->|ok| approve_plan
    architect -->|questions| clarify
    architect -->|exhausted| ask_user

    approve_plan -->|approved| design_tasks
    approve_plan -->|rejected| architect
    approve_plan -->|abort| end_

    design_tasks -->|ok| validate_tasks
    validate_tasks -->|pass| approve_tasks
    validate_tasks -->|fail| revise_tasks
    revise_tasks -->|ok| validate_tasks
    revise_tasks -->|exhausted| ask_user

    approve_tasks -->|approved| publish
    approve_tasks -->|rejected| rework_tasks
    approve_tasks -->|replan| architect
    approve_tasks -->|abort| end_
    approve_tasks -->|exhausted| ask_user
    rework_tasks -->|ok| validate_tasks

    ask_user -->|retry| ret
    ask_user -->|continue| ret
    ask_user -->|accept-as-is| approve_tasks
    ask_user -->|edited| validate_tasks
    ask_user -->|replan| architect
    ask_user -->|abort| end_

    publish -->|ok| memory_update
    publish -->|fail| ask_user
    memory_update -->|ok| end_
    memory_update -->|fail| end_
```

**Which options a gate offers** comes from one table, `retries.yaml` → `ask-user.options.planning.<gate>.<ask>`
(always a subset of the gate's `next` keys). `ask-user` is reached with an `escalation.ask`:

| ask | raised by | options |
|---|---|---|
| `limit-reached` | discovery or architect exhausted | continue, abort |
| `validation-exhausted` | revise-tasks exhausted (default 1 re-entry → 2 revisions per loop) | accept-as-is, edited, continue, replan, abort |
| `task-gate-exhausted` | approve-tasks rejected 3 times | continue, replan, abort |
| `agent-failed` · `run-paused` | `agent-failure` rules | retry, abort |
| `task-too-big` | context-exhausted | replan, abort |
| `publish-failed` | publish failed | retry, abort |

`continue` sets `cycles.<escalation.stage>-limit = count + 1` and re-enters that stage; `retry` re-spawns without
resetting `failures` (the orchestrator may step up the tier); `edited` means the user changed the draft by hand.

**Service (not a stage):** `code-researcher` answers Q&A for `requirements, architect, design-tasks, rework-tasks,
revise-tasks, validate-tasks` (max 3 per stage; the 4th question is answered "decide yourself, record the assumption").
Protocol: asker writes `qa/<n>.q.md` and sends `question <qa-path>` → the orchestrator routes the tier, spawns
`code-researcher` with pack `packs/code-researcher-qa-<n>.md` and `--output qa/<n>.a.md` → sends the asker
`answer <a-path>`.

**Reuse mode:** `intake` sets `mode=reuse` when an existing epic is given; the graph is identical but every stage also
receives `.orchiestra/plans/<epic>/` and architect/designer produce a changelog.

## Stage table

Paths relative to `.orchiestra/runs/<run>/` unless they start with `.orchiestra/`. Each spawn passes
`--output <primary output>` (see [herdr.md](../herdr.md)).

| Stage | Agent / gate | Inputs | Outputs | Outcomes → next | Resume |
|---|---|---|---|---|---|
| `intake` | planning-orchestrator (inline) | user request, artifacts, optional epic id | `input/request.md` | new/reuse→discovery · fail→end | rerun |
| `discovery` | join of `requirements` + `code-research` | — | — | ok→architect · questions→clarify · exhausted→ask-user | collect |
| `requirements` | requirements-analyst (child) | `input/`, existing epic, `feedback/clarify-*.md` | `results/requirements.md` (`questions` if ≥ 1 blocking question) | ok/questions→discovery | collect |
| `code-research` | code-researcher (child) | `input/request.md`, BaseMemory, codebase | `results/research.md` | ok→discovery | collect |
| `clarify` | gate: user | blocking questions | `feedback/clarify-{n}.md` | answered→discovery · abort→end | ask |
| `architect` | planning-architect | requirements, research, `feedback/plan-*.md`, existing epic | `results/plan.md` | ok→approve-plan · questions→clarify · exhausted→ask-user | rerun |
| `approve-plan` | gate: user (skipped if `approval.plan` false) | plan Summary, Risks, Open questions | approval event | approved→design-tasks · rejected→architect · abort→end | ask |
| `design-tasks` | task-designer | plan.md, `templates/epic.md`, `templates/task.md`, decomposition.yaml | `draft/<epic>/epic.md`, `draft/<epic>/tasks/T-NNN.md` | ok→validate-tasks | rerun |
| `validate-tasks` | task-validator | `draft/<epic>/`, decomposition.yaml | `results/validation-{n}.json`, `n = cycles.revise-tasks + cycles.rework-tasks + 1` | pass→approve-tasks · fail→revise-tasks | rerun |
| `revise-tasks` | task-designer (revision) | draft, latest validation JSON | draft in place + `draft/<epic>/revisions.md` | ok→validate-tasks · exhausted→ask-user | rerun |
| `approve-tasks` | gate: user (skipped if `approval.tasks` false); counter `cycles.approve-tasks` | epic objectives, task table, validator verdict | approval event, `feedback/tasks-{n}.md` on rejection | approved→publish · rejected→rework-tasks · replan→architect · abort→end · exhausted→ask-user | ask |
| `rework-tasks` | task-designer (from user feedback); `resets: cycles.revise-tasks` | draft, `feedback/tasks-{n}.md` | draft in place + `revisions.md` | ok→validate-tasks | rerun |
| `ask-user` | gate: user | `escalation` (stage, ask, evidence) | decision | retry/continue→@return · accept-as-is→approve-tasks · edited→validate-tasks · replan→architect · abort→end | ask |
| `publish` | planning-orchestrator (inline) | draft | `.orchiestra/plans/<epic>/epic.md`, `tasks/T-NNN.md` (status `approved`), `changelog.md` (reuse) | ok→memory-update · fail→ask-user | rerun (idempotent) |
| `memory-update` | memory-manager | plan epic.md, plan.md, research.md, approval events | `results/memory.md` | ok/fail→end (never blocks) | rerun |

Context files: handoffs `handoffs/<role>[-<task>]-<n>.md` (orchestrator: `planning-orchestrator-<n>.md`), packs
`packs/<role>.md` (stage-scoped planning agents) and `packs/code-researcher-qa-<n>.md`.

## Typical run (sequence)

New epic, plan approved first time, one validation revision, tasks rejected once by the user.

```mermaid
sequenceDiagram
    autonumber
    actor U as User
    participant PO as planning-orchestrator (t1)
    participant ST as orch-state / events.jsonl
    participant H as herdr (hc)
    participant RA as requirements-analyst
    participant CR as code-researcher
    participant AR as planning-architect
    participant TD as task-designer
    participant TV as task-validator
    participant MM as memory-manager

    U->>PO: /orch-plan "add OAuth login"
    PO->>ST: orch-state new planning oauth, prints p-YYYYMMDD-HHMM-oauth
    PO->>H: hc label t1 orch.workflow=planning orch.role=planning-orchestrator
    PO->>ST: stage-enter intake, write input/request.md, stage-exit new
    PO->>ST: stage-enter discovery
    PO->>ST: decision routing for each spawn (judged tier + why)
    par spawn children
        PO->>H: orch-spawn requirements-analyst --output results/requirements.md
        PO->>H: orch-spawn code-researcher --output results/research.md
    end
    Note over H: hc run --bg --outlive-parent with labels orch.*, claude --agent orch-requirements-analyst --permission-mode auto
    PO->>ST: event spawn x2 (name, model, tier, terminal)
    PO->>H: hc wait --children all
    RA-->>PO: hc send t1 "done .orchiestra/runs/run/results/requirements.md"
    CR-->>PO: hc send t1 "done .../results/research.md"
    PO->>H: orch-reap run --terminal addr, once per collected child (never a bare run)
    PO->>ST: event report x2, stage-exit discovery ok
    PO->>H: orch-spawn planning-architect --stage architect (tier deep, its default)
    AR-->>PO: hc send t1 "question .../qa/1.q.md"
    PO->>H: orch-spawn code-researcher --output qa/1.a.md
    CR-->>PO: hc send t1 "done .../qa/1.a.md"
    PO-->>AR: hc send AR "answer .../qa/1.a.md"
    AR-->>PO: hc send t1 "done .../results/plan.md"
    PO->>U: gate approve-plan (Summary, Risks, Open questions)
    U-->>PO: approve
    PO->>ST: event approval, stage-exit approved
    PO->>H: orch-spawn task-designer --stage design-tasks
    TD-->>PO: done draft/epic/
    PO->>H: orch-spawn task-validator --stage validate-tasks
    TV-->>PO: done results/validation-1.json (FAIL)
    PO->>H: orch-spawn task-designer --stage revise-tasks
    TD-->>PO: done draft/epic/revisions.md
    PO->>H: orch-spawn task-validator, validation-2.json is PASS
    PO->>U: gate approve-tasks (task table + verdict)
    U-->>PO: rejected with feedback
    PO->>ST: write feedback/tasks-1.md, then orch-state incr cycles.approve-tasks on the re-entry
    PO->>H: orch-spawn task-designer --stage rework-tasks (resets cycles.revise-tasks)
    TD-->>PO: done draft/epic/revisions.md
    PO->>H: validate-tasks again, PASS
    PO->>U: gate approve-tasks
    U-->>PO: approved
    PO->>PO: publish: copy draft to .orchiestra/plans/epic/ (status approved)
    PO->>H: orch-spawn memory-manager --stage memory-update
    MM-->>PO: done results/memory.md
    PO->>ST: stage-exit, status done
    PO->>U: epic path, next: /orch-implement epic-id
```

Event types written (`events.jsonl`): `stage-enter`, `stage-exit`, `spawn`, `report`, `decision`, `approval`, and when
relevant `error`, `subagent`, `compaction`, `hook`. See [herdr.md](../herdr.md).
