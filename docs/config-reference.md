# Config reference

Orchiestra is configuration. Everything lives under `config/` (system layer) and may be overridden per project.
Contract: [architecture.md](architecture.md).

## 1. Layers and resolution

```text
system   ~/.config/orchiestra  → symlink to <repo>/config   (apply-system.sh)
user     ~/.config/orchiestra-user/      your global defaults for every project (optional; ORCH_USER_HOME,
                                         default ${XDG_CONFIG_HOME:-~/.config}/orchiestra-user)
project  <project>/.orchiestra/          committed
local    <project>/.orchiestra/local/    gitignored, personal, highest priority
```

Resolution is implemented once, in `scripts/orch-config`. For a relative path `P` (e.g. `policies/routing.yaml`):

| File kind | Rule |
|---|---|
| `*.json` | **deep merge** `system * user * project * local`; a `null` value deletes the key |
| `*.yaml`, other `*.md` | **replace** — the highest layer that has the file wins (no partial merge) |
| `agents/<id>.md` | a full file in a higher layer replaces; a `<id>.patch.md` is applied on top: its frontmatter keys override, its body is appended under `## Project-specific instructions` |

```bash
orch-config path    policies/routing.yaml   # winning file
orch-config get     orchiestra.json         # effective content (merged JSON / resolved file)
orch-config explain agents/task-implementer.md   # which layers contribute, and how
orch-config list [--workflow planning|implementation|quick]   # effective agents grouped by flow
orch-config set   orchiestra.json limits.fix-cycles-per-task 2 --layer project [--dry-run]
orch-config unset orchiestra.json limits.fix-cycles-per-task   --layer project [--dry-run]
orch-config diff  orchiestra.json                              --layer user     # effective without vs with the layer
```

`set` / `unset` / `diff` work on `*.json` only and need `--layer user|project|local` (`project`/`local` need a
`.orchiestra/`); `--layer system` is refused — change the repo's `config/` instead. The value is JSON (`2`, `true`,
`'"pnpm lint"'`, `'{"a":1}'`, `null`); dotted keys address nested objects.

- `set <key> null` writes a `null` into the layer: the key is **deleted from the merged result**, whatever lower layers say.
- `unset <key>` removes the key from that layer's file only: the value **falls back** to the next lower layer.

Both print a unified diff of the effective config (`effective config unchanged` if none), write atomically, write nothing
with `--dry-run`, and warn when the key is not in the system file (typo guard). The `/orch-setup` (user layer) and
`/orch-project-setup` (project/local) skills write through `orch-config set`. Beginner walkthrough of the global
settings: [global-setup.md](global-setup.md); per repository: [project-setup.md](project-setup.md).

Agents read config **only** through `orch-config get`. The project is the nearest ancestor containing `.orchiestra/`
(or `ORCH_PROJECT`); the system dir is `ORCH_HOME` → `~/.config/orchiestra` → `<repo>/config`; the user dir is `ORCH_USER_HOME` → `${XDG_CONFIG_HOME:-~/.config}/orchiestra-user`.

## 2. File kinds

### `orchiestra.json` — global settings (JSON, deep-merged)

| Key | Default | Meaning |
|---|---|---|
| `project.name` | `null` | **required** to start a run or spawn an agent; there is no directory-name fallback for the run store. One path component: non-empty, no `/`, not `.` or `..`. It labels sessions and names the project's folder in the run store (`${XDG_STATE_HOME:-~/.local/state}/orchiestra/projects/<project.name>/runs`); checkouts with the same name share run history. `project-init.sh` writes it (`--name NAME`, else the detected repo name) |
| `project.memory-project` | `null` | BaseMemory project. Must be set explicitly (usually in `.orchiestra/local/orchiestra.json`); `null` or `false` = no memory reads and the memory-update step is skipped (`null` also prints a hint at init and at the end of each run; `false` opts out silently). If the project does not exist, the memory-update step creates it at `~/basic-memory-<name>` (`doctor.sh` warns about it beforehand); needs the `basic-memory` CLI on PATH |
| `runtime.default`, `runtime.per-agent` | `claude-code`, `{}` | runtime id; per-agent map `{"code-researcher": "gemini"}` |
| `context.handoff-at-tokens`, `context.per-agent` | `120000`, `{}` | session size (tokens) at which an agent hands off; per-agent map `{"task-implementer": 150000}`. Resolved per-agent → `handoff-at-tokens` → 120000; `orch-spawn` exports it as `ORCH_CONTEXT_LIMIT` |
| `context.max-handoffs` | 2 | how many times one worker may hand off and be respawned (per worker chain; a fresh spawn resets it); the next handoff is `exhausted`: the run is set `blocked` and stops (decided by `orch-state handoff`) |
| `limits.fix-cycles-per-task` | 1 | initial `tasks.<T>.fix-limit` (`extra-fix` adds 1 per task); in quick runs check fixes and review fixes share it |
| `limits.final-review-cycles` | 1 | initial `cycles.final-limit` (epic-level fix rounds) |
| `approval.plan` / `tasks` / `final` | true | human gates (`false` skips that gate). Quick runs do not read them: their `plan-approval` gate is skipped only when `T-001` risk is `low` and `--gate` was not given |
| `review.task` | `[]` | ordered skill-review steps run after each task is implemented: `{skill (required), args?, rechecks? (default 0 = review once, fix once; n = up to n extra re-check rounds of the previous blocker/major findings), tier?}`. A higher layer's list **replaces** the lower one; `[]` = no skill review |
| `review.final` | `[]` | same step shape, run after the built-in `final-reviewer` on the epic diff in the `final` worktree |
| `hooks.pre-task` / `post-task` / `post-epic` | `[]` / lint,typecheck,test / build,test-epic,ui-verify | check ids run at that event. `ui-verify` is skipped unless `checks.ui-verify` is set (below) |
| `checks` | `{}` | check name → shell command, run **in the task worktree** (post-task) or the `final` worktree (post-epic). `test-epic` falls back to `checks.test` when unset |
| `checks.baseline` | `true` | reserved boolean, not a command. `true` = `orch-baseline run` runs the `post-task` hooks once on a clean tree and records which blocking ones already fail (implementation and quick runs); a failing result stops at the `baseline-failing` gate. `false` = no baseline run |
| `checks.ui-verify` | `null` | the browser check, set to `~/.config/orchiestra/hooks/scripts/ui-verify.sh` to enable it; unset = `not configured, skipping`. Runs once, after the epic. Setup and behaviour: [project-setup, ui-verify](project-setup.md#ui-verify-browser-check-of-the-app) |
| `checks.setup` | `null` | command run once in every **new** worktree (task and `final`) before anything else, e.g. `pnpm install --frozen-lockfile --prefer-offline`. `project-init.sh` detects it: pnpm-lock → that, package-lock → `npm ci --prefer-offline`, uv.lock → `uv sync --frozen`, else unset. Logged as `hook` id `setup` by `orch-worktree`; failure exits 4 → ask-user `setup-failed` |
| `docker-lock.checks` | `["test", "test-epic", "ui-verify"]` | check names that take the machine-wide Docker lock when they run in a worktree with a compose file; `[]` disables the lock. A layer that replaces this list must keep `ui-verify`. Behaviour and cleanup: [project-setup, Docker-using checks](project-setup.md#docker-using-checks) |
| `docker-lock.wait-min` | `30` | minutes a locked check waits for the lock (fractions allowed); after that it exits 75 |
| `docker-lock.file` | `~/.cache/orchiestra/docker.lock` | the lock file (`~` expanded). It lives in each OS user's home, so two OS users on one machine do not wait for each other |
| `docker-lock.compose-files` | `compose.yaml`, `compose.yml`, `docker-compose.yaml`, `docker-compose.yml` | a worktree containing any of these is Docker-using; its locked check runs with `COMPOSE_PROJECT_NAME=orch-<run>-<task>` |
| `ui-verify.base-url` | `null` | address the UI steps run against: `open /path` is prefixed with it. Without it, `open` needs an absolute `http(s)` URL |
| `ui-verify.health-url` | `null` | required. Polled until the app answers; the check refuses to run if it already answers before the start |
| `ui-verify.start.compose-service` | `null` | compose service that serves the app (`docker compose up -d <service>` in the `final` worktree). Set this or `start.command`, not both |
| `ui-verify.start.command` | `null` | shell command that starts the app in its own process group, stopped when the check ends. Set this or `compose-service`, not both |
| `ui-verify.health-timeout-s` | `120` | seconds to wait for `health-url`; a positive whole number |
| `ui-verify.credentials` | `null` | `{"user": ..., "password": ...}` for the `{{ui-user}}` / `{{ui-password}}` placeholders. Set ONLY in the local layer (`.orchiestra/local/`), never in a committed file |
| `worktree.dir` | `${XDG_CACHE_HOME:-~/.cache}/orchiestra/worktrees` | where worktrees live: `<dir>/<project-name>/<run>/<T>` (also `_integration`, `final`) — outside the project tree. `${XDG_CACHE_HOME:-~/.cache}`, `$HOME` and `~` are expanded; absent key = this default |
| `worktree.link` | `[]` | paths (e.g. `node_modules`, `.env`) symlinked from the main tree into each new worktree after setup. JSON arrays are replaced, not merged, across layers |
| `herdr.enabled`, `herdr.label-prefix` | true, `orch` | herdr integration |
| `paths.state` / `plans` | `.orchiestra/runs` / `.orchiestra/plans` | `state`: where the symlink to the run store sits in the project (not the store location, see [architecture §10](architecture.md#10-workflow-state-projectorchiestrarunsrun-id)); `plans`: where epics and tasks live |

### `agents/<id>.md` — agent definitions

Flat frontmatter (`key: value`, comma lists) + a body with fixed sections (Mission, Inputs, Procedure, Decisions,
Output contract, Done / stop conditions, Never). Keys: `id` (= filename), `role`, `workflow`
(planning|implementation|quick|shared), `description`, `tier` (fast|standard|deep), `capabilities` (subset of
read, write, shell, web, memory, delegate), `delegates-to`, `inputs`, `outputs`, optional
`permission-mode` (overrides the runtime's mode for this agent; patchable per project). `outputs` has no inline `#`
comments; when it has placeholders other than `{run}/{task}/{epic}` or several paths, `orch-spawn --output` is required.
No model or tool names — adapters derive them from `tier` and `capabilities`. Rendered as `orch-<id>`
Claude Code runs them with `claude --agent orch-<id>`.

`workflow` is the single source of flow membership. Files stay flat (`agents/<id>.md`): the path is the override
contract for project layers, so moving an agent between flows changes one key, never a path. `orch-config list`
shows the grouping. `doctor.sh` fails if a stage in `workflows/<name>.yaml` uses an agent whose `workflow` is
neither `<name>` nor `shared`; the one exception is that `quick` stages may use `implementation` agents.

Quick-flow agents (`workflow: quick`, all `tier: standard`):

| Agent | Job |
|---|---|
| `quick-orchestrator` | drives one quick run: dispatch, checks, gates, resume |
| `quick-scout` | investigates once, writes `results/research.md` (verdict `quick` or `too-big`) and the one task file `plan/T-001.md` |
| `quick-reviewer` | checks only that the acceptance criteria are met and nothing unexpected changed |

Flow map for the rest of `config/`. Most of it serves several flows, which is why `config/` is not split by flow:

| Dir | planning | implementation | quick | shared |
|---|---|---|---|---|
| `workflows/`, `skills/` | `planning.yaml`, `orch-plan` | `implementation.yaml`, `orch-implement` | `quick.yaml`, `orch-qimpl` | — |
| `templates/` | writes `epic.md`, `task.md` | reads `epic.md`, `task.md`; `review-report.md` | writes and reads `task.md`; `review-report.md` | `handoff.md`, `state.example.json` |
| `policies/` | — | — | — | `decomposition`, `retries`, `routing`, `context` |
| `hooks/`, `runtimes/`, `orchiestra.json` | — | — | — | all |

### `runtimes/<runtime>.json` — runtime adapters

`id`, `command` (placeholders `{id} {model} {permission_mode} {prompt_file} {tier}`; the template is split into an argv
array **before** substitution, so paths with spaces survive), `agent-dir.{system,project}`, `render-agents`,
`models.{fast,standard,deep}`, `capabilities.<cap>` (runtime tool names), `settings-file`, `inline-agents-flag`
(`--agents` for claude-code: the flag `orch-spawn` uses to pass the effective agent inline), and:

| Key | Meaning |
|---|---|
| `permission-mode` | `auto` for spawned agents (claude-code); override per agent (frontmatter) or per project (`.orchiestra/runtimes/<id>.json`) |
| `detect` | binary `install.sh` looks for on `PATH` to decide the runtime is present |
| `install` | `true` = `apply-system.sh --runtime <id>` has an install adapter (renders agents, merges hooks); `false` = detected but skipped (still usable through `orch-spawn`) |
| `prompt-mode` | `agent` — the agent is selected by name (`claude --agent orch-{id}`) and `orch-spawn` passes the **effective** agent (system + project layers) inline via `inline-agents-flag`, so project overrides apply in any worktree; `file` — prompt via `{prompt_file}`; `first-message` — prompt prepended to the task |

Shipped: `claude-code` (`claude --agent orch-{id} --model {model} --permission-mode {permission_mode}`, haiku/sonnet/opus,
renders agents, `install: true`), `pi` (file), `gemini` (EXPERIMENTAL, unverified flags); both `install: false`.
`doctor.sh` requires `detect` (string) and `install` (boolean).

### `workflows/<name>.yaml` — stage graphs

`planning.yaml`, `implementation.yaml`, `quick.yaml`. Keys: `id`, `entry`, optional `services`, `stages[]` with `id`, `agent` | `gate: user|script` (+ `run:` for script gates such as
`orch-worktree merge {run} {task}`), `per`, `parallel`/`join`, `cwd` (`worktree` = the task worktree, `final` = the epic
worktree), `max-cycles` (number, `limits.<key>` or `retries:<id>`; = max **re**-entries, `next.exhausted` when exceeded),
`counter` (loop counter bounded by retries.yaml), `resets` (counters zeroed on entry), `skip-if`/`skip-outcome`, `hooks`,
`scope`, `inputs`, `outputs`, `resume` (rerun|collect|ask), `end-status` (`{outcome: status}` for edges into `end`) and
`next` (outcome → stage id, `end`, or `@return` = re-enter `escalation.stage`). See [flows/](flows/).

### `policies/*.yaml` — decision rules

`context` and `retries`: ordered `rules` with `when` / `then` / `why`, first match
wins; the expression language is in the `retries.yaml` header. `decomposition`
(tiers, split, tests) is guidance the task-designer applies and the task-validator checks. Each has a `defaults:` map for missing inputs;
`limits.<key>` refers to the file's own `limits`, `config.<path>` to the effective `orchiestra.json`. `retries.yaml` also
holds `ask-user.options.<workflow>.<gate>.<ask>` — the single table of what each user gate offers.
`routing` is the exception: guidance only (`tiers`, `signals`, `default`, `on-retry`, `examples`) — nothing evaluates it
mechanically. Orchestrators read it only when `orchiestra.json` `routing.judgement` is `on` (default `off`: task tier > agent tier).
See [decision-algorithm.md](decision-algorithm.md).

Gate options for `quick` runs (`ask-user.options.quick.<gate>.default`), and the baseline gate of implementation runs:

| Gate | Opens when | Options |
|---|---|---|
| `quick.plan-approval` | before the baseline; skipped when `T-001` risk is `low` and `--gate` was not given | `approved, edited, abort` |
| `quick.too-big` | the scout verdict is `too-big` | `orch-plan, abort` |
| `quick.scout-invalid` | the task file is still invalid after one scout re-spawn | `edited, orch-plan, abort` |
| `quick.baseline-failing` | checks already fail on the clean tree | `continue, fix-first, abort` |
| `quick.fix-limit` | no fix cycle left, the fix is ineffective, the user must act, or a review finding stays unresolved | `extra-fix, edited, accept, abort` |
| `quick.merge-conflict` | `orch-worktree merge` hit a conflict | `retry-merge, abort` |
| `quick.merge-failed` | the merge failed otherwise | `retry-merge, abort` |
| `quick.setup-failed` | the worktree could not be created or set up | `retry, abort` |
| `quick.agent-failed` | an agent failed and is not retried | `retry, abort` |
| `implementation.baseline-failing` | checks already fail on the clean tree | `continue, fix-first, abort` |

### `hooks/hooks.json` and `hooks/scripts/`

```json
{ "id": "lint", "event": "post-task", "run": "hooks/scripts/run-project-check.sh lint", "blocking": true, "timeout": 300 }
{ "id": "herdr-label-session", "event": "session-start", "runtime-hook": { "claude-code": "SessionStart" },
  "run": "hooks/scripts/herdr-label-session.sh", "timeout": 10 }
```

Workflow hooks (`pre-task, post-task, post-review, post-epic, pre-spawn, post-spawn`) are run by the orchestrator;
`post-epic` runs `build`, `test-epic`, then `ui-verify` in the `final` worktree (see [decision-algorithm](decision-algorithm.md));
what a hook id runs is decided **only** by `hooks.json` `run` (authoritative): `run-project-check.sh <name> [WORKDIR]`
executes `checks.<name>` from the effective `orchiestra.json` in WORKDIR (the task / final worktree); an unconfigured check
exits 0 with "not configured, skipping", and `test-epic` falls back to `checks.test`. The orchestrator is the single logger
of `hook` results (exceptions: `setup`, logged by `orch-worktree`; the baseline hooks, logged by `orch-baseline`). Runtime hooks (`runtime-hook`) are merged by `apply-system.sh` into `~/.claude/settings.json` as managed
hook groups identified by the command prefix `~/.config/orchiestra/hooks/` (no marker key): `SessionStart` (label +
log), `SessionEnd` (logged as type `hook`), `PostToolUse` (`context-limit.sh`: measures real context tokens from the transcript, injects the handoff procedure (path + commands) at `ORCH_CONTEXT_LIMIT`, then every +10k; silent outside orchiestra sessions) and `PreCompact` (`log-compaction.sh`: logs a `cli-compaction` event, only for auto-compactions). Shipped scripts: `herdr-label-session.sh`, `log-event.sh`,
`context-limit.sh`, `log-compaction.sh`, `run-project-check.sh`, `docker-guard.sh`.

`matcher` (optional, runtime hooks only) is copied by `apply-system.sh` into the settings group as Claude's `matcher`, so the
hook runs only for matching tool names. `docker-guard` uses `"event": "pre-tool-use"` (Claude `PreToolUse`) with `"matcher": "Bash"`:
in an agent session (`ORCH_ROLE` set) it denies a Bash command that starts or stops containers (`docker` or `docker compose`
with `up, start, restart, run, create, stop, down, kill, rm, pause, unpause`); read-only Docker commands and all sessions
outside agents pass. It is live only after `apply-system.sh` has merged it into `~/.claude/settings.json`. Its limits are in
[project-setup, Docker-using checks](project-setup.md#docker-using-checks).

### `templates/`

`epic.md`, `task.md` (required vs optional keys, `E-AC-n` criteria ids), `review-report.md` (also `-r<n>` re-check
reports), `handoff.md` (`handoffs/<role>[-<task>]-<n>.md`), `state.example.json` (counters, `run-base`, `branch`, per-task
`worktree` / `base-ref`) — the formats agents fill in.

### `skills/<name>/SKILL.md`

Every `config/skills/*/SKILL.md` is registered through mcptoon by `apply-system.sh` (skipped if already registered;
failures tolerated; `doctor.sh` warns on unregistered ones). `orch-plan`, `orch-implement`, `orch-qimpl`
(`<prompt | plan file> [--gate]`): launchers that spawn the orchestrator and relay its gates/questions. `orch-findings`: read-only findings table. `orch-setup` (user layer) and
`orch-project-setup` (`.orchiestra/` or `local/`): guided settings walkthroughs; every write is previewed and confirmed.

## 3. Overriding per project

```bash
cd my-project
<orchiestra>/scripts/project-init.sh .                         # scaffold .orchiestra/, detect checks + setup; gitignores
                                                               # .orchiestra/local/ and .orchiestra/runs
<orchiestra>/scripts/project-override.sh <relpath> [--patch] [--local]
```

| Goal | Command / file | Result |
|---|---|---|
| Change a setting or check | edit `.orchiestra/orchiestra.json` | deep merge over system; `null` deletes a key |
| Tweak one agent | `project-override.sh agents/task-implementer.md --patch` | creates `agents/task-implementer.patch.md` |
| Replace an agent | `project-override.sh agents/task-implementer.md` | copies the system file for editing |
| Replace a policy/workflow | `project-override.sh policies/routing.yaml` | whole-file replace |
| Personal tweak | add `--local` | writes under `.orchiestra/local/` (gitignored) |

After changing agents run `apply-system.sh --project .` to render project agents into `.claude/agents/`
(`--project . --uninstall` removes them). System rendering ignores the project layer. `orch-spawn` passes the effective agent
inline, so spawned agents honour project patches even inside worktrees and without a project render (`doctor.sh` warns when
`<project>/.claude/agents/orch-*.md` renders are stale).
`project-override.sh` refuses to overwrite an existing file.

Examples:

```json
// .orchiestra/orchiestra.json
{ "project": {"name": "shop", "memory-project": null},
  "checks": { "setup": "pnpm install --frozen-lockfile --prefer-offline",
              "lint": "pnpm lint", "typecheck": "pnpm tsc --noEmit", "test": "pnpm test", "build": "pnpm build" },
  "limits": { "fix-cycles-per-task": 2 },
  "worktree": { "link": [".env"] },
  "review": { "task": [{ "skill": "code-review", "args": "high" }] },
  "approval": { "final": false } }
```

```markdown
<!-- .orchiestra/agents/task-implementer.patch.md -->
---
tier: deep
capabilities: read, write, shell, memory
---
Use pnpm. Never touch `generated/**`. Run `pnpm test -- <file>` before reporting done.
```

Note that JSON arrays are replaced, not merged, by the deep merge (`jq` `*` semantics): list the full array.
Run `scripts/doctor.sh [--project DIR]` to validate the result.
