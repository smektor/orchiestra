# Config reference

Orchiestra is configuration. Everything lives under `config/` (system layer) and may be overridden per project.
Contract: [architecture.md](architecture.md).

## 1. Layers and resolution

```text
system   ~/.config/orchiestra  → symlink to <repo>/config   (apply-system.sh)
project  <project>/.orchiestra/          committed
local    <project>/.orchiestra/local/    gitignored, personal, highest priority
```

Resolution is implemented once, in `scripts/orch-config`. For a relative path `P` (e.g. `policies/routing.yaml`):

| File kind | Rule |
|---|---|
| `*.json` | **deep merge** `system * project * local`; a `null` value deletes the key |
| `*.yaml`, other `*.md` | **replace** — the highest layer that has the file wins (no partial merge) |
| `agents/<id>.md`, `reviewers/<id>.md` | a full file in a higher layer replaces; a `<id>.patch.md` is applied on top: its frontmatter keys override, its body is appended under `## Project-specific instructions` |

```bash
orch-config path    policies/routing.yaml   # winning file
orch-config get     orchiestra.json         # effective content (merged JSON / resolved file)
orch-config explain agents/task-implementer.md   # which layers contribute, and how
```

Agents read config **only** through `orch-config get`. The project is the nearest ancestor containing `.orchiestra/`
(or `ORCH_PROJECT`); the system dir is `ORCH_HOME` → `~/.config/orchiestra` → `<repo>/config`.

## 2. File kinds

### `orchiestra.json` — global settings (JSON, deep-merged)

| Key | Default | Meaning |
|---|---|---|
| `project.name`, `project.memory-project` | `null` | project name (labels) and BaseMemory project |
| `runtime.default`, `runtime.per-agent` | `claude-code`, `{}` | runtime id; per-agent map `{"code-researcher": "gemini"}` |
| `limits.max-parallel` | 3 | batch cap for parallel tasks |
| `limits.fix-cycles-per-task` | 1 | implement→review→fix cycles per task |
| `limits.final-review-cycles` | 1 | epic-level fix rounds |
| `approval.plan` / `tasks` / `final` | true | human gates (`false` skips that gate) |
| `review.task-reviewers` | code-quality, tests | base reviewer set for `scope: task` |
| `review.final-reviewers` | architecture, security, performance | added to `final-reviewer` for `scope: epic` |
| `hooks.pre-task` / `post-task` / `post-epic` | `[]` / lint,typecheck,test / build,test-epic | check ids run at that event |
| `checks` | `{}` | check id → shell command run from project root |
| `herdr.enabled`, `herdr.label-prefix` | true, `orch` | herdr integration |
| `paths.state` / `plans` / `proposals` | `.orchiestra/runs` / `plans` / `proposals` | artifact locations |

### `agents/<id>.md`, `reviewers/<id>.md` — agent definitions

Flat frontmatter (`key: value`, comma lists) + a body with fixed sections (Mission, Inputs, Procedure, Decisions,
Output contract, Done / stop conditions, Never). Keys: `id` (= filename), `role`, `workflow`
(planning|implementation|shared), `description`, `tier` (fast|standard|deep), `capabilities` (subset of
read, write, shell, web, memory, delegate), `context-budget` (%), `delegates-to`, `inputs`, `outputs`.
No model or tool names — adapters derive them from `tier` and `capabilities`. Rendered as `orch-<id>`
(reviewers `review-*`, role `reviewer`).

### `runtimes/<runtime>.json` — runtime adapters

`id`, `command` (placeholders `{model}`, `{prompt_file}`), `agent-dir.{system,project}`, `render-agents`,
`models.{fast,standard,deep}`, `capabilities.<cap>` (runtime tool names), optional `prompt-mode`, `settings-file`.
Shipped: `claude-code` (haiku/sonnet/opus, renders agents), `gemini`, `pi` (no rendering; prompt passed to the CLI).

### `workflows/<name>.yaml` — stage graphs

`id`, `entry`, optional `services`, `stages[]` with `id`, `agent` | `gate: user|script`, `per`, `parallel`/`join`,
`max-cycles` (number, `limits.<key>` or `retries:<id>`), `skip-if`/`skip-outcome`, `hooks`, `scope`, `inputs`,
`outputs`, `resume` (rerun|collect|ask), `next` (outcome → stage id or `end`). See [flows/](flows/).

### `policies/*.yaml` — decision rules

`routing`, `decomposition`, `context`, `retries`, `review`. Ordered `rules` with `when` / `then` / `why`, first match
wins (`accumulate: true` in `review` and `decomposition.parallelism`). See [decision-algorithm.md](decision-algorithm.md).

### `hooks/hooks.json` and `hooks/scripts/`

```json
{ "id": "lint", "event": "post-task", "run": "hooks/scripts/run-project-check.sh lint", "blocking": true, "timeout": 300 }
{ "id": "herdr-label-session", "event": "session-start", "runtime-hook": { "claude-code": "SessionStart" },
  "run": "hooks/scripts/herdr-label-session.sh", "timeout": 10 }
```

Workflow hooks (`pre-task, post-task, post-review, post-epic, pre-spawn, post-spawn`) are run by the orchestrator;
`run-project-check.sh <id>` executes `checks.<id>` from the effective `orchiestra.json` (exit 0 and "skipping" if
unset). Runtime hooks (`runtime-hook`) are merged by `apply-system.sh` into `~/.claude/settings.json` inside a
managed block marked `"_orchiestra": true`. Shipped: `herdr-label-session.sh`, `log-event.sh`, `run-project-check.sh`.

### `templates/`

`epic.md`, `task.md`, `review-report.md`, `handoff.md`, `state.example.json` — the formats agents fill in.

### `skills/orch-plan`, `skills/orch-implement`

Entry points registered through mcptoon by `apply-system.sh`.

## 3. Overriding per project

```bash
cd my-project
<orchiestra>/scripts/project-init.sh .                         # scaffold .orchiestra/, detect checks
<orchiestra>/scripts/project-override.sh <relpath> [--patch] [--local]
```

| Goal | Command / file | Result |
|---|---|---|
| Change a setting or check | edit `.orchiestra/orchiestra.json` | deep merge over system; `null` deletes a key |
| Tweak one agent | `project-override.sh agents/task-implementer.md --patch` | creates `agents/task-implementer.patch.md` |
| Replace an agent | `project-override.sh agents/task-implementer.md` | copies the system file for editing |
| Replace a policy/workflow | `project-override.sh policies/routing.yaml` | whole-file replace |
| Personal tweak | add `--local` | writes under `.orchiestra/local/` (gitignored) |

After changing agents run `apply-system.sh --project .` to render project agents into `.claude/agents/`.
`project-override.sh` refuses to overwrite an existing file.

Examples:

```json
// .orchiestra/orchiestra.json
{ "project": {"name": "shop", "memory-project": "shop"},
  "checks": { "lint": "pnpm lint", "typecheck": "pnpm tsc --noEmit", "test": "pnpm test", "build": "pnpm build" },
  "limits": { "max-parallel": 2 },
  "review": { "task-reviewers": ["review-code-quality", "review-tests", "review-security"] },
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
