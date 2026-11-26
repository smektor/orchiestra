# Orchiestra on herdr

Every agent session runs as a herdr terminal (`hc`) and carries labels. Orchestrators delegate with
`scripts/orch-spawn`, never with the runtime's in-process subagent tool (exception: short read-only lookups,
< ~5 tool calls, logged as `subagent` events).

## Label schema

Keys are fixed; empty values are omitted.

| Label | Value |
|---|---|
| `orch` | `1` — marks every orchiestra session |
| `orch.project` | `project.name` (or the directory name) |
| `orch.workflow` | `planning` \| `implementation` |
| `orch.run` | run id, e.g. `i-20261126-1810-auth` |
| `orch.stage` | stage id from the workflow YAML |
| `orch.role` | agent id, e.g. `task-implementer`, `review-security` |
| `orch.epic`, `orch.task` | epic id, task id (`T-001`) |
| `orch.model`, `orch.tier` | resolved model and tier |
| `orch.parent` | terminal id of the spawning orchestrator (`$HC_TERMINAL_ID`) |

Labels are set at spawn (`hc run --label …`). Inside the session the `herdr-label-session` runtime hook
(SessionStart) re-applies them from the `ORCH_*` environment (`ORCH_RUN, ORCH_STAGE, ORCH_ROLE, ORCH_WORKFLOW,
ORCH_MODEL, ORCH_TIER, ORCH_EPIC, ORCH_TASK, ORCH_PROJECT_NAME`), so sessions started by the skills are labelled too
(`/orch-plan` and `/orch-implement` run `hc label $HC_TERMINAL_ID …` themselves).

## Naming

`orch-<run-tail>-<agent>[-<task>]`, lowercase `a-z0-9-_`, max 32 chars. The `<wf>-YYYYMMDD-` prefix of the run id is
dropped and the run tail truncated first; the full run id is always in the `orch.run` label. Override with
`orch-spawn --name`.

## Spawning

```bash
orch-spawn <agent-id> --run <run> --stage <stage> [--epic E] [--task T] \
           [--tier fast|standard|deep] [--runtime R] [--name N] [--dry-run] "<task text>"
```

Tier: explicit `--tier` > routing policy decision (the orchestrator passes it) > agent default; the runtime map turns
it into a model. `--dry-run` prints the exact `hc run --bg …` command and the prompt file
(`runs/<run>/prompts/<agent>.md`). The task text always ends with the reporting instruction below.

## Filtering and tracking sessions

```bash
hc ls --label orch=1                                  # all orchiestra sessions
hc ls --label orch.run=i-20261126-1810-auth           # one run
hc ls --label orch.run=$RUN --label orch.role=task-implementer
hc ls --label orch.parent=$HC_TERMINAL_ID             # my children
hc ls --all --label orch.run=$RUN                     # include finished
# machine-readable: --label filters server-side; the JSON is {"terminals":[{address,name,parent,state,status,...}]}
hc ls --json --label orch.run=$RUN | jq -r '.terminals[] | [.address,.name,.parent,.state,.status] | @tsv'
# labels are not in `ls --json`; read them per terminal with `get`
hc get t93 | jq '.labels'
for t in $(hc ls --json --label orch=1 | jq -r '.terminals[].address'); do
  hc get "$t" | jq -c '{t:.address, run:.labels["orch.run"], role:.labels["orch.role"], task:.labels["orch.task"], tier:.labels["orch.tier"]}'
done
```

The authoritative record of a run is not herdr but `<project>/.orchiestra/runs/<run>/state.json` and `events.jsonl`
(`orch-state show <run> --events 20`, `orch-state resume <run>`); `tasks.<T>.agent-terminal` links a task to its terminal.

## Parent ↔ child messages

A child writes its result file, then sends exactly one message to `orch.parent` (`hc send <parent> "<text>"`):

| Message | Meaning | Parent's action |
|---|---|---|
| `done <path>` | result written to `<path>` | log `report` event, continue the stage |
| `blocked <reason>` | cannot continue | `retries.yaml` rule-set `agent-failure` (retry with escalated tier, or ask the user) |
| `question <qa-path>` | agent needs an answer (`runs/<run>/qa/<n>.q.md`) | spawn `code-researcher` in Q&A mode → `<n>.a.md`; forward to the asker |
| `handoff <path>` | context exhausted; handoff file written | re-spawn the same agent with that handoff in its context pack (max 2 per task) |

Parents collect with `hc wait --children any` (next report) or `--children all`. No report within
`retries.yaml` `report-timeout-min` (15/30/45 min for fast/standard/deep) counts as failure kind `no-report`.
A task whose recorded `agent-terminal` is still alive is collected on resume, never re-spawned.

## State events written alongside

`stage-enter, stage-exit, spawn, report, decision, hook, approval, error, subagent, compaction` — one JSON line each in
`events.jsonl` (`{ts, run, type, stage, task, agent, terminal, data}`), written with `orch-state event`.
The runtime hooks `log-session-start` / `log-session-stop` add `hook` / `report` events for every labelled session.
