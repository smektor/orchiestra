# Orchiestra on herdr

Every agent session runs as a herdr terminal (`hc`) and carries labels. Orchestrators delegate with
`scripts/orch-spawn`, never with the runtime's in-process subagent tool (exception: short read-only lookups,
< ~5 tool calls, logged as `subagent` events).

## Label schema

Keys are fixed; empty values are omitted.

| Label | Value |
|---|---|
| `orch` | `1` — marks every orchiestra session |
| `orch.project` | `project.name` |
| `orch.workflow` | `planning` \| `implementation` |
| `orch.run` | run id, e.g. `i-20261126-1810-auth` |
| `orch.stage` | stage id from the workflow YAML |
| `orch.role` | agent id, e.g. `task-implementer`, `skill-reviewer` |
| `orch.epic`, `orch.task` | epic id, task id (`T-001`) |
| `orch.model`, `orch.tier` | resolved model and tier |
| `orch.parent` | terminal id of the spawning orchestrator (`$HC_TERMINAL_ID`); stale after the parent's handoff, so children report via `orch-report` |
| `orch.parent-role`, `orch.parent-task` | `$ORCH_ROLE` / `$ORCH_TASK` of the spawner (empty for the launcher); `orch-report` uses them to find the parent's current terminal |

Labels are set at spawn (`hc run --label …`). Inside the session the `herdr-label-session` runtime hook
(SessionStart) re-applies them from the `ORCH_*` environment (`ORCH_RUN, ORCH_STAGE, ORCH_ROLE, ORCH_WORKFLOW,
ORCH_MODEL, ORCH_TIER, ORCH_EPIC, ORCH_TASK, ORCH_PROJECT_NAME`), so orchestrators spawned by the skills are labelled too.
The skill session itself is the **launcher** (`hc label $HC_TERMINAL_ID orch.launcher=1 orch.run=$run`): it spawns the
orchestrator with `orch-spawn`, so every orchestrator has an `orch.parent`.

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
For `prompt-mode: agent`, `orch-spawn` builds the **effective** agent (`orch-config get agents/<id>.md`, i.e. system +
project patches/overrides, rendered for the runtime with `render-agents.sh --emit-json <id>`) and passes it inline next
to the name: `claude --agents '{"orch-<id>": {description, model, tools, prompt}}' --agent orch-<id> …`. The runtime key
`inline-agents-flag` (`--agents` for claude-code) names the flag. Project overrides therefore apply inside worktrees and
without any project render; `doctor.sh` warns when `<project>/.claude/agents/orch-*.md` renders are stale. (Whether an
inline entry beats a same-named rendered file is unverified; if not, the inline key would need renaming.) Runtimes with
`prompt-mode: file | first-message` (pi, gemini) get the effective prompt from `runs/<run>/prompts/<agent>.md` instead.

## Spawning

```bash
orch-spawn <agent-id> --run <run> --stage <stage> [--epic E] [--task T] [--tier fast|standard|deep] [--runtime R]
           [--output PATH] [--cwd DIR] [--attempt N] [--name N] [--no-outlive] [--dry-run] "<task text>"
```

| Flag | Behaviour |
|---|---|
| `--tier` | explicit (user, or the orchestrator's judgement when `routing.judgement` is on, else the task tier) > agent default; the runtime map turns it into a model |
| `--output PATH` | the result file the child must write. **Required** when the agent's `outputs` has placeholders other than `{run} {task} {epic}` or several paths. Relative paths resolve against the **main** project root (never a worktree). `*` in the path (e.g. `analysis/T-001-*.json`) means the child writes one file per item |
| `--cwd DIR` | the child's working directory; default = `tasks.<T>.worktree` from state when `--task` has one, `.final.worktree` for `--task final` or `--task epic`, else the project root |
| `--attempt N` | name suffix `-N`; live-name collisions get `-2`, `-3` automatically |
| `--from-handoff PATH` | this spawn continues a worker chain after `handoff PATH` (`orch-state handoff` said `respawn`); without it every spawn is a fresh chain and `handoffs.<agent>[-<task>]` is reset to 0. The handoff goes into the pack |
| `--no-outlive` | children get `hc run --outlive-parent` by default so they survive an orchestrator restart / handoff; this turns it off |
| `--dry-run` | print the exact `hc run --bg …` command and the prompt file |

Children always get `ORCH_PROJECT=<main project tree>` (also when `cwd` is a task worktree, so `orch-state` /
`orch-config` use the main tree's `.orchiestra/`; worktrees live outside the project, under `worktree.dir`), and `<repo>/scripts` on `PATH`. `apply-system.sh` also links
`scripts/orch-*` into `~/.local/bin`. After a spawn, `orch-spawn` records the terminal address in
`tasks.<T>.agent-terminal` and in the `spawn` event. The task text always ends with the reporting instruction (below).

## Reaping finished children

Parents collect with `hc wait --children any|all`, read the report, then free the terminal:

```bash
orch-reap <run> --terminal <addr>...             # the normal form: reap exactly the terminals you collected
orch-reap <run> --task T [--role R] [--all]      # by label; a bare `orch-reap <run>` is refused
orch-reap <run> --sweep [--all]                  # end of run: every terminal of the run except the caller and the launcher
```

`--terminal` waits up to 30 s for a child that is still finishing its last turn after `orch-report`, then kills it anyway
(the report is already collected). `--task` skips a `working` terminal (a sibling may be live) and logs `reap-skipped`;
`--sweep` kills regardless. Orchestrators are reaped only with `--all`, `orch.launcher=1` terminals and the caller never.
Every kill logs a `reap` event (`data.forced`, `data.sweep`), so a `spawn` without a matching `reap` in `events.jsonl` is a
leaked terminal. The orchestrator sweeps before its final `done`/`blocked`; the launcher sweeps with `--all` after it.

Orchestrators reap by the address they recorded (`tasks.<T>.agent-terminal`, or the address printed by the spawn they
just collected) — never the whole run, because siblings (e.g. discovery's parallel children, other review steps) may still be
working. `orch-reap` reads role, run and status with `hc get <addr> --json` (labels are not in `hc ls --json`) and
skips: the caller's own terminal, the launcher, terminals whose `orch.run` is not `<run>`, and `*-orchestrator` roles unless
`--all` (a `working` terminal: see above). It then does `hc kill` + `hc rm`, which also frees the herdr name
for a re-spawn. `orch-spawn` prints the exact `orch-reap <run> --terminal <addr>` line for its child.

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
(reached through the link into the run store, [architecture §10](architecture.md#10-workflow-state-projectorchiestrarunsrun-id))
(`orch-state show <run> --events 20`, `orch-state resume <run>`); `tasks.<T>.agent-terminal` links a task to its terminal.

## Parent ↔ child messages

One vocabulary. A child writes its result file, then sends exactly one message with `orch-report "<text>"`. `orch-report` reads its own labels: no `orch.parent-role` (spawned by the launcher) → `hc send` to `orch.parent`; else it sends to the live terminal with the same `orch.run` and `orch.role=<parent-role>` (+ `orch.task=<parent-task>`), so a respawned orchestrator still gets it. Several live matches → newest by `created_ms`, event `error`; none → retries every 5 s for 60 s, then falls back to `orch.parent` with a warning. Parent → child `answer` stays `hc send <asker terminal>`:

| Message | Direction | Meaning | Parent's action |
|---|---|---|---|
| `done <path>` | child → parent | result written to `<path>` | log `report`, continue the stage |
| `blocked <reason>` | child → parent | cannot continue | `retries.yaml` rule-set `agent-failure`: `retry` (same tier or escalated) or ask-user |
| `question <qa-path>` | child → parent | needs an answer (`qa/<n>.q.md`) | route the tier, spawn `code-researcher` with `--output qa/<n>.a.md`, then reply `answer` |
| `handoff <path>` | child → parent | context exhausted, handoff written | `orch-state handoff <run> <agent> [--task T]` counts it per worker chain; up to `context.max-handoffs` (2) reap the old terminal (`orch-reap <run> --terminal <addr>`), then re-spawn the same agent (`--from-handoff <path>`) with the handoff in its pack; one more is `exhausted`: the run is set `blocked`, the orchestrator kills its children and sends `blocked context-exhausted <agent> [<task>]` to the launcher |
| `answer <a-path>` | parent → child | reply to a `question` | the asker reads the answer and continues |
| `gate <path>` | orchestrator → launcher | approval request (what to approve + options) written to `<path>` | the launcher (the skill session) shows it to the user, writes the decision to `<path minus .md>.decision.md`, replies `approval <decision-path>`; the orchestrator logs the `approval` event when it reads the decision |
| `approval <path>` | launcher → orchestrator | the user's decision is in `<path>` | the orchestrator reads it and continues |

An orchestrator sends its user-facing `question <qa-path>` to the launcher the same way; the launcher answers with `answer <a-path>`.
An orchestrator's `handoff <path>` makes its parent reap the old terminal (`orch-reap <run> --terminal <addr> --all`: orchestrators are skipped without `--all`) and respawn it with `--from-handoff <path>` (not counted); its `done <path>` ends the run for the launcher.

Nothing ever sends `blocked context-handoff`: the parent decides `exhausted` from the chain's handoff count.
Agents that lost `delegate` (implementer, architect, designer) ask via `question` instead of spawning the researcher.
Parents collect with `hc wait --children any` (next report) or `--children all`. No message within
`retries.yaml` `report-timeout-min` (15/30/45 min for fast/standard/deep) is failure kind `no-report`. After an orchestrator respawn,
each in-flight child (`tasks.<T>.agent-terminal` / current `spawn` events) is checked: output file exists → collected; terminal still live → keep
waiting (`hc wait --children any`, which wakes on a message from any sender; `--children all` does not see inherited children) and re-check
files/liveness after each wake; neither → `no-report`. A duplicate `done` for a collected child is ignored.

File names: handoffs `handoffs/<role>[-<task>]-<n>.md`; packs `packs/<role>-<task>.md`, `packs/<role>.md`,
`packs/code-researcher-qa-<n>.md`; Q&A `qa/<n>.q.md` / `qa/<n>.a.md`.

## State and counters

Event types in `events.jsonl` (`{ts, run, type, stage, task, agent, terminal, data}`): `stage-enter, stage-exit, spawn,
report, decision, hook, approval, error, subagent, handoff, cli-compaction`, written with `orch-state event`. The runtime hooks
`log-session-start` / `log-session-end` add `hook` events for labelled sessions. The **orchestrator is the single logger**
of workflow-hook results (one `hook` event per check: `{id, exit, blocking, log}`; `run-project-check.sh` never logs); the
one exception is `setup`, which `orch-worktree create` logs itself.

Counters live in `state.json` and start at 0: `tasks.<T>.{failures,cycles,fix-limit}`, `cycles.<stage>`,
`failures.<stage>`, `cycles.final-fix`, `cycles.final-limit`. They move **only** with

```bash
orch-state incr <run> tasks.T-001.cycles        # +1; optional amount: orch-state incr <run> <path> 2
```

and only on a real re-entry — never on resume, never on a same-stage retry. `orch-state resume <run>` prints the run stage,
per-task status / stage / counters / terminal / worktree and pending tasks, and never increments anything.
`orch-state new implementation` also creates branch `orch/<run>` and records `run-base`; see
[flows/implementation.md](flows/implementation.md) for the worktree model (`orch-worktree create|merge|remove|path`).
