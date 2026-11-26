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

`orch-<HHMM-slug>-<agent>[-<task>][-<n>]`, lowercase `a-z0-9-_`, max 32 chars. The `<wf>-YYYYMMDD-` prefix of the run id is
dropped and the run tail truncated first; the full run id is always in the `orch.run` label. Names are unique among live
terminals: a name that is already live gets `-2`, `-3`, … automatically, or pass `--attempt N` (suffix `-N`) / `--name`.
`orch-reap` frees a name by removing the finished terminal.

## Runtime command and permissions

Spawned agents are real Claude Code sessions started with their rendered agent and **permission mode `auto`**:

```bash
claude --agent orch-<id> --model <haiku|sonnet|opus> --permission-mode auto "<task text>"
```

The command comes from `runtimes/<runtime>.json` (`command`, `permission-mode`, `prompt-mode: agent`); override the
permission mode per agent (frontmatter `permission-mode:`, patchable) or per project (`.orchiestra/runtimes/claude-code.json`).
The rendered agent carries the prompt and tools, so there is no `--append-system-prompt-file`. Runtimes with
`prompt-mode: file | first-message` (pi, gemini) get the effective prompt from `runs/<run>/prompts/<agent>.md` instead.

## Spawning

```bash
orch-spawn <agent-id> --run <run> --stage <stage> [--epic E] [--task T] [--tier fast|standard|deep] [--runtime R]
           [--output PATH] [--cwd DIR] [--attempt N] [--name N] [--no-outlive] [--dry-run] "<task text>"
```

| Flag | Behaviour |
|---|---|
| `--tier` | explicit > routing-policy decision (the orchestrator passes it) > agent default; the runtime map turns it into a model |
| `--output PATH` | the result file the child must write. **Required** when the agent's `outputs` has placeholders other than `{run} {task} {epic}` or several paths. Relative paths resolve against the **main** project root (never a worktree). `*` in the path (e.g. `analysis/T-001-*.json`) means the child writes one file per item |
| `--cwd DIR` | the child's working directory; default = `tasks.<T>.worktree` from state when `--task` has one, else the project root |
| `--attempt N` | name suffix `-N`; live-name collisions get `-2`, `-3` automatically |
| `--no-outlive` | children get `hc run --outlive-parent` by default so they survive an orchestrator restart / handoff; this turns it off |
| `--dry-run` | print the exact `hc run --bg …` command and the prompt file |

Children always get `ORCH_PROJECT=<main project tree>` (also when `cwd` is a task worktree, so `orch-state` /
`orch-config` use the main tree's `.orchiestra/`), and `<repo>/scripts` on `PATH`. `apply-system.sh` also links
`scripts/orch-*` into `~/.local/bin`. After a spawn, `orch-spawn` records the terminal address in
`tasks.<T>.agent-terminal` and in the `spawn` event. The task text always ends with the reporting instruction (below).

## Reaping finished children

Parents collect with `hc wait --children any|all`, read the report, then free the terminal:

```bash
orch-reap <run> [--task T] [--role R] [--all]   # hc kill + hc rm for matching labelled terminals of the run
```

It never touches the caller's own terminal and, unless `--all`, never `*-orchestrator` roles. Both orchestrators and the
review-orchestrator call it after every collect, which also frees the herdr name for a re-spawn.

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

One vocabulary. A child writes its result file, then sends exactly one message to `orch.parent` with `hc send <parent> "<text>"`:

| Message | Direction | Meaning | Parent's action |
|---|---|---|---|
| `done <path>` | child → parent | result written to `<path>` | log `report`, continue the stage |
| `blocked <reason>` | child → parent | cannot continue | `retries.yaml` rule-set `agent-failure`: `retry` (same tier or escalated) or ask-user |
| `question <qa-path>` | child → parent | needs an answer (`qa/<n>.q.md`) | route the tier, spawn `code-researcher` with `--output qa/<n>.a.md`, then reply `answer` |
| `handoff <path>` | child → parent | context exhausted, handoff written | count `handoffs`; below 2 re-spawn the same agent with the handoff in its pack, at 2 it is `context-exhausted` → ask `task-too-big` |
| `answer <a-path>` | parent → child | reply to a `question` | the asker reads the answer and continues |

Nothing ever sends `blocked context-handoff`: the parent decides `context-exhausted` from its own handoff count.
Agents that lost `delegate` (implementer, architect, designer) ask via `question` instead of spawning the researcher.
Parents collect with `hc wait --children any` (next report) or `--children all`. No message within
`retries.yaml` `report-timeout-min` (15/30/45 min for fast/standard/deep) is failure kind `no-report`. A task whose recorded
`agent-terminal` is still alive is collected on resume, never re-spawned.

File names: handoffs `handoffs/<role>[-<task>]-<n>.md`; packs `packs/<role>-<task>.md`, `packs/<role>.md`,
`packs/code-researcher-qa-<n>.md`; Q&A `qa/<n>.q.md` / `qa/<n>.a.md`.

## State and counters

Event types in `events.jsonl` (`{ts, run, type, stage, task, agent, terminal, data}`): `stage-enter, stage-exit, spawn,
report, decision, hook, approval, error, subagent, compaction`, written with `orch-state event`. The runtime hooks
`log-session-start` / `log-session-end` add `hook` events for labelled sessions; the **orchestrator** logs check results
(`run-project-check.sh` itself does not log).

Counters live in `state.json` and start at 0: `tasks.<T>.{failures,cycles,handoffs,fix-limit}`, `cycles.<stage>`,
`failures.<stage>`, `handoffs.<stage>`, `cycles.final-fix`, `cycles.final-limit`. They move **only** with

```bash
orch-state incr <run> tasks.T-001.cycles        # +1; optional amount: orch-state incr <run> <path> 2
```

and only on a real re-entry — never on resume, never on a same-stage retry. `orch-state resume <run>` prints the run stage,
per-task status / stage / counters / terminal / worktree and pending tasks, and never increments anything.
`orch-state new implementation` also creates branch `orch/<run>` and records `run-base`; see
[flows/implementation.md](flows/implementation.md) for the worktree model (`orch-worktree create|merge|remove|path`).
