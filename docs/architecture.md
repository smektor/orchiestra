# Orchiestra — Architecture & File Contract

This document is the **contract**. Every config file, agent and script in this repo
must conform to it. Product intent lives in `../overview.md`.

Orchiestra is **configuration**, not a program: agent definitions, review skill steps,
workflow stage graphs, decision policies, hooks, runtime maps, templates and a few
small bash scripts (deps: `bash`, `jq`, `hc`; nothing else) that apply them.

---

## 1. Layers

```text
 repo/config/            (system layer, source of truth, git-tracked here)
      │  scripts/apply-system.sh  → ~/.config/orchiestra  (symlink to repo/config)
      │                           → ~/.claude/agents/orch-*.md          (rendered)
      │                           → ~/.config/herdr-core/templates/orch-*.md (rendered)
      │                           → ~/.claude/settings.json hooks        (managed merge)
      │                           → mcptoon skills orch-plan, orch-implement, orch-qimpl
      ▼
 ~/.config/orchiestra-user/   (user layer, your global defaults across projects;
      │                        ORCH_USER_HOME, default ${XDG_CONFIG_HOME:-~/.config}/orchiestra-user)
      ▼
 <project>/.orchiestra/  (project layer, committed in the project repo)
      │  scripts/project-init.sh      scaffolds it
      │  scripts/project-override.sh  copies a system file in for editing
      │  apply-system.sh --project .  renders project agents → <project>/.claude/agents
      ▼
 <project>/.orchiestra/local/   (local layer, gitignored, personal tweaks)
```

### Resolution rules (implemented once, in `scripts/orch-config`)
For a relative path `P` (e.g. `policies/routing.yaml`) the effective file is resolved
local → project → user → system:

| File kind | Rule |
|---|---|
| `*.json` | **deep merge** `system * user * project * local` (`jq -s 'reduce .[] as $x ({}; . * $x)'`). `null` value deletes a key. |
| `*.yaml`, `*.md` (non-agent) | **replace**: highest layer that has the file wins. |
| `agents/<id>.md` | replace if a full file exists; otherwise a `<id>.patch.md` is applied: its frontmatter keys override the base keys, its body is **appended** under `## Project-specific instructions`. |

`orch-config path <P>` prints the winning path; `orch-config get <P>` prints the effective
content (merged JSON or resolved file); `orch-config explain <P>` lists which layers contributed.
Agents read config **only through `orch-config get`**, never by guessing paths.

---

## 2. Repository layout

```text
overview.md                  product intent
docs/architecture.md         this contract
docs/flows/                  planning.md, planning.html, implementation.md, implementation.html (mermaid; html = interactive)   [slice E]
docs/decision-algorithm.md, docs/herdr.md, docs/extending.md, docs/config-reference.md [slice E]
config/
  orchiestra.json            global settings (see §6)
  runtimes/<runtime>.json    claude-code.json, gemini.json, pi.json (see §5)
  agents/<id>.md             runtime-neutral agents (see §3)
  workflows/planning.yaml, implementation.yaml, quick.yaml   stage graphs (see §7)
  policies/routing.yaml, decomposition.yaml, context.yaml, retries.yaml (see §8)
  hooks/hooks.json           hook definitions (see §9)
  hooks/scripts/*.sh         hook implementations
  templates/epic.md, task.md, review-report.md, handoff.md, state.example.json
  skills/orch-plan/, orch-implement/, orch-qimpl/ (SKILL.md)   entry points
scripts/                     apply-system.sh, project-init.sh, project-override.sh,
                             orch-config, orch-spawn, orch-state, orch-baseline, orch-migrate-runs, orch-projects,
                             render-agents.sh, doctor.sh
```

---

## 3. Agent definition format (`config/agents/<id>.md`)

Runtime-neutral. **No runtime model names or tool names** in source files —
adapters derive them from `tier` and `capabilities`.

```markdown
---
id: task-implementer                 # kebab-case, == filename
role: task-implementer               # see role list below
workflow: implementation             # planning | implementation | quick | shared
description: One sentence; used as the runtime "description" (when to use this agent).
tier: standard                       # fast | standard | deep  (default; the orchestrator may choose another)
capabilities: read, write, shell     # subset of: read, write, shell, web, memory, delegate
delegates-to: fix-agent, code-researcher   # agent ids it may spawn (needs `delegate`)
inputs: .orchiestra/plans/{epic}/tasks/{task}.md
outputs: .orchiestra/runs/{run}/results/{task}.json
---
# <Title>

## Mission
## Inputs (what you receive — and nothing else)
## Procedure (numbered, deterministic)
## Decisions (call `orch-config get policies/...` — never decide ad hoc)
## Output contract (exact file + schema)
## Done / stop conditions
## Never
```

Frontmatter is **flat `key: value`** (one line each, comma lists) so bash/awk can parse it.

Roles (ids): planning — `planning-orchestrator, requirements-analyst, code-researcher,
planning-architect, task-designer, task-validator`; implementation — `implementation-orchestrator,
task-implementer, skill-reviewer, fix-agent, log-analyzer, final-reviewer`;
quick — `quick-orchestrator, quick-scout, quick-reviewer` (quick runs also reuse `task-implementer, fix-agent,
log-analyzer`); shared — `memory-manager`. Reviews are not agents per concern: `skill-reviewer` runs one
configured review skill per step (`review.task` / `review.final`, §6).

Rendered name in any runtime: `orch-<id>` (e.g. `orch-task-implementer`).

---

## 4. Delegation & herdr labels

**Every agent session runs in herdr** and carries labels. Orchestrators delegate with
`scripts/orch-spawn`, not with the runtime's in-process subagent tool. In-process
subagents are allowed only for short read-only lookups (<~5 tool calls) and must be
logged in state (`orch-state event subagent ...`).

```bash
orch-spawn <agent-id> --run <run-id> --stage <stage> [--epic E] [--task T] \
           [--tier fast|standard|deep] [--runtime claude-code] [--output PATH] [--cwd DIR] \
           [--attempt N] [--name N] [--no-outlive] [--dry-run] "<task text>"
```
`--output` is required when the agent's frontmatter `outputs` has placeholders other than
`{run,task,epic}` or several paths; relative paths resolve against the **main** project root;
`*` means one file per item. `--cwd` defaults to the task worktree (`tasks.<T>.worktree`); `--task final|epic` uses
`.final.worktree`. For prompt-mode `agent`, `orch-spawn` passes the **effective** agent (`orch-config get agents/<id>.md`,
rendered for the runtime) inline: `claude --agents '<json>' --agent orch-<id>`, so project patches apply in worktrees too.
It resolves tier (explicit `--tier`, from the orchestrator's judgement (`on`) or the task tier (`off`) > agent default) → model via the runtime map,
builds the command, and runs:
```bash
hc run --bg --outlive-parent --name orch-<HHMM-slug>-<agent>[-<task>][-<n>] --cwd <worktree|project> \
  --label orch=1 --label orch.project=<name> --label orch.workflow=<planning|implementation|quick> \
  --label orch.run=<run-id> --label orch.stage=<stage> --label orch.role=<agent-id> \
  --label orch.epic=<E> --label orch.task=<T> --label orch.model=<model> \
  --label orch.tier=<tier> --label orch.parent=$HC_TERMINAL_ID \
  <runtime command> "<agent prompt reference + task + report instruction>"
```
The task text always ends with: *write your result to `<output path>`, then
`orch-report "done <path>"` or `"blocked <reason>"`* (resolves the parent's current terminal; see herdr.md). Two more child→parent
messages exist: `"question <qa-path>"` (route to code-researcher, see its Q&A protocol) and
`"handoff <path>"` (context exhausted: parent re-spawns the same agent with that handoff as pack).
Spawned sessions also receive `ORCH_RUN, ORCH_STAGE, ORCH_ROLE, ORCH_WORKFLOW, ORCH_MODEL,
ORCH_TIER, ORCH_EPIC, ORCH_TASK, ORCH_PROJECT_NAME` (env prefix) so runtime hooks can see them. In a `q-` run the
workflow label and `ORCH_WORKFLOW` are `quick`, also for agents reused from other workflows. Parents collect with
`hc wait --children any|all`, then reap each collected child with `orch-reap <run> --terminal <addr>` (or
`--task T [--role R]`, or `--sweep` at the end of a run; a bare `orch-reap <run>` is refused; `--terminal` kills a
child still `working` after 30 s, `--task` skips it; never orchestrators without `--all`).
Parent→child: `"answer <a-path>"` (Q&A reply). Children also get `ORCH_PROJECT=<main tree>` and
`PATH=<repo>/scripts:$PATH`. The agent's terminal address is recorded in `tasks.<T>.agent-terminal`
and in the `spawn` event. Label keys are fixed; empty values are omitted.
Names: lowercase `a-z0-9-_`, max 32 chars; the run id is shortened to `HHMM-slug`; a name that is
already live gets `-2`, `-3`… (or `--attempt N`).

Docker in agent sessions: agents never start or stop containers. The `docker-guard` runtime hook (§9) refuses such commands,
and Docker-using checks (`docker-lock.checks`: `test`, `test-epic` and the optional
`ui-verify`) run only through `run-project-check.sh`, which takes a machine-wide lock
(`docker-lock.file`) and tears down its own `orch-<run>-<task>` compose project afterwards (volumes are kept). Details, exit 75
and cleanup: [project-setup, Docker-using checks](project-setup.md#docker-using-checks).

---

## 5. Runtime map (`config/runtimes/<runtime>.json`)

```json
{
  "id": "claude-code",
  "command": "claude --add-dir {store_dir} --agent orch-{id} --model {model} --permission-mode {permission_mode}",
  "permission-mode": "auto",
  "prompt-mode": "agent",
  "inline-agents-flag": "--agents",
  "agent-dir": { "system": "~/.claude/agents", "project": ".claude/agents" },
  "render-agents": true,
  "models": { "fast": "haiku", "standard": "sonnet", "deep": "opus" },
  "capabilities": {
    "read": ["Read", "Grep", "Glob"], "write": ["Edit", "Write"], "shell": ["Bash"],
    "web": ["WebFetch", "WebSearch"], "memory": ["mcp__basic-memory"], "delegate": ["Bash"]
  }
}
```
Placeholders: `{id} {model} {permission_mode} {prompt_file} {tier} {store_dir}` (`{store_dir}` = the project's folder
in the run store, §10; Claude Code denies writes through the `.orchiestra/runs` link without that `--add-dir`). `prompt-mode`:
`agent` (runtime loads the rendered agent), `file` (prompt passed via `{prompt_file}`),
`first-message` (prompt prepended to the task). `inline-agents-flag` names the flag used to pass the effective agent. `permission-mode` can be overridden per agent
(frontmatter `permission-mode:`, patchable) and per project (runtimes json layer).
`gemini.json` (experimental, unverified) and `pi.json` follow the same shape with
`render-agents: false`. Adding a runtime = adding one file.

---

## 6. Global settings (`config/orchiestra.json`)

```json
{
  "version": 1,
  "project": { "name": null, "memory-project": null },
  "runtime": { "default": "claude-code", "per-agent": {} },
  "context": { "handoff-at-tokens": 120000, "max-handoffs": 2, "per-agent": {} },
  "limits": { "fix-cycles-per-task": 1, "final-review-cycles": 1 },
  "approval": { "plan": true, "tasks": true, "final": true },
  "review": { "task": [], "final": [] },   // ordered steps {skill, args?, rechecks?, tier?}; a list replaces, never merges
  "checks": { "setup": null, "baseline": true },   // baseline: reserved boolean, not a command
  "hooks": { "pre-task": [], "post-task": ["lint", "typecheck", "test"], "post-epic": ["build", "test-epic", "ui-verify"] },   // ui-verify is optional: skipped unless checks.ui-verify is set
  "herdr": { "enabled": true, "label-prefix": "orch" },
  "paths": { "state": ".orchiestra/runs", "plans": ".orchiestra/plans" }
}
```
Project `.orchiestra/orchiestra.json` deep-merges over this (§1).

---

## 7. Workflow stage graph (`config/workflows/<name>.yaml`)

```yaml
id: implementation
entry: dispatch
stages:
  - id: dispatch
    agent: implementation-orchestrator
    next: { ok: implement, none-left: final-review }
  - id: implement
    agent: task-implementer
    per: task                 # runs once per task, one task at a time
    next: { ok: review, fail: fix }
  - id: approve-plan
    gate: user                # human approval gate
    next: { approved: design-tasks, rejected: architect }
```
Each stage: `id`, `agent` or `gate: user|script`, optional `per`, `parallel`,
`max-cycles`, `hooks`, `next` (outcome → stage id; `end` terminates).
Extended keys: `parallel: [stage ids]` on a join stage whose children carry `join: <id>`;
`skip-if` / `skip-outcome`; `inputs` / `outputs`; `resume: rerun|collect|ask`; `scope`;
`services` (on-demand helpers, e.g. Q&A); `max-cycles: retries:<id>` (limit from retries.yaml)
with `next.exhausted` taken when exceeded (`max-cycles` = maximum number of re-entries); `cwd: worktree|final`;
`counter`, `resets` (loop counters); `run:` (script gates, e.g. `orch-worktree merge {run} {task}`); `end-status`
(`{outcome: status}` for edges into `end`); `next` targets may be `end` or `@return` (re-enter `escalation.stage`).

Three workflows: `planning.yaml`, `implementation.yaml` and `quick.yaml`. The **quick** workflow takes one request
(prompt or markdown file) to a commit on `orch/<run>` without an epic: one task `T-001`, one worktree, nothing
written to `.orchiestra/plans/`. Main path: `start → scout → validate → plan-approval → baseline → implement →
checks → triage → review → merge → memory → done`, with `diagnose`, `fix` and `review-fix` for failures. User gates:
`too-big`, `scout-invalid`, `plan-approval`, `baseline-failing`, `fix-limit`, `merge-conflict`, `merge-failed`,
`setup-failed`, `agent-failed` (options: retries.yaml `ask-user.options.quick`).

**Baseline stage** (implementation and quick): the `post-task` hooks run once on a clean tree (`orch-baseline run`)
so failures that exist before any change are known. Implementation runs it before the first `dispatch`, in the
pseudo-task worktree `baseline`, removed afterwards; quick runs it in the new `T-001` worktree before `implement`.
A failing result stops at the `baseline-failing` gate (`continue | fix-first | abort`); `checks.baseline: false`
disables the stage.

`scripts/orch-baseline`:

```text
orch-baseline run <run> <worktree>                      0 clean or disabled | 3 failing; a recorded result is reused
orch-baseline decide <run> continue|fix-first|abort [--task T]     record the gate answer (fix-first needs --task)
orch-baseline new-failures <run> --task <T|epic> <id>...           print hook ids not ignored: 0 none new | 3 some new
orch-baseline note <run>                                markdown: failing ids with the last 40 log lines
```

---

## 8. Decision policies (`config/policies/*.yaml`)

The "predefined algorithm". Ordered rules; **first match wins** unless `accumulate: true`.
Orchestrators evaluate them literally and log each decision as an event.

```yaml
id: retries
rule-sets:
  agent-failure:
    rules:
      - when: "failures <= 1"
        then: { action: retry, tier: escalate }
        why: "one retry, one tier up"
    default: { action: ask-user }
```
Exception — `routing.yaml` is **guidance**, not rules: it describes what `fast | standard | deep` are for,
the signals to weigh, a default (`standard`) and examples. The task-designer sets each task's `tier`; the
orchestrator reads it only when `routing.judgement` is `on` (then judges every spawn, ignores task/agent tier, passes `--tier` and logs the why); when `off` the chain is `--tier` > task tier > agent tier.
Variants: `retries.yaml` groups rules as `rule-sets.<name>.{rules,default}`;
`decomposition.yaml` is guidance (`tiers, split, merge, testing`), not rules;
The `when` expression language is defined once in the
`retries.yaml` header (comparisons, and/or/not, `in [..]`, `paths any-match|all-match [globs]`;
an unknown input makes a comparison false).
Files: `routing.yaml` (tier guidance), `decomposition.yaml` (when to split a task,
max task size, test level), `context.yaml` (handoff rule at the
`orchiestra.json` `context` token limit, context packs), `retries.yaml` (cycle limits, escalation, when to stop and ask the user).

---

## 9. Hooks (`config/hooks/hooks.json`)

```json
{
  "hooks": [
    { "id": "lint", "event": "post-task", "run": "hooks/scripts/run-project-check.sh lint",
      "blocking": true, "timeout": 300 },
    { "id": "herdr-label-session", "event": "session-start",
      "runtime-hook": { "claude-code": "SessionStart" },
      "run": "hooks/scripts/herdr-label-session.sh" }
  ]
}
```
Two kinds: **workflow hooks** (events: `pre-task, post-task, post-review, post-epic,
pre-spawn, post-spawn`) executed by the orchestrator via `orch-state`/scripts, and
**runtime hooks** (with `runtime-hook`) merged into the runtime's settings by
`apply-system.sh` as managed hook groups, identified by their command prefix
`~/.config/orchiestra/hooks/` (no marker key). Session end maps to Claude `SessionEnd`. Project commands
come from `.orchiestra/orchiestra.json` → `"checks": {"lint": "pnpm lint", ...}`. The post-epic `ui-verify` hook is optional:
skipped unless `checks.ui-verify` is set ([project-setup, ui-verify](project-setup.md#ui-verify-browser-check-of-the-app)).
`orch-baseline run` executes the `post-task` hooks itself (baseline stage, §7) and logs their `hook` events.

Two system-wide hooks touch Docker. `run-project-check.sh` takes the `docker-lock` flock for checks listed in `docker-lock.checks` (`ui-verify` included, when set) and tears
down `orch-<run>-<task>` afterwards (never volumes). `docker-guard` is a runtime hook (`pre-tool-use` → Claude `PreToolUse`,
`"matcher": "Bash"`, the optional `matcher` field copied into the settings group) that refuses container start/stop commands in agent sessions.
It is live only after `apply-system.sh` has merged it. Details: [project-setup](project-setup.md#docker-using-checks) and
[config-reference §2](config-reference.md#2-file-kinds).

---

## 10. Workflow state (`<project>/.orchiestra/runs/<run-id>/`)

**Run store.** Run data lives outside the repo, in
`${XDG_STATE_HOME:-~/.local/state}/orchiestra/projects/<project.name>/runs/<run-id>/`. `<project>/.orchiestra/runs`
(`paths.state`) is a symlink to that `runs/` folder, so the paths in this document work unchanged.
`orch-state new` and `orch-spawn` create the link when it is missing (e.g. a fresh clone) and, in a git repo that does
not already ignore it, add it to `.git/info/exclude`. They stop with an error if `project.name` is missing or invalid, if
the link points elsewhere, or if `.orchiestra/runs` is still a real directory (`orch-migrate-runs`). Checkouts with the
same `project.name` share one run history. The session grant (`.claude/settings.local.json`, `additionalDirectories`) covers
`runs/` only; nothing else in the store is granted.

- `run.json` — written by `orch-state new`: `{project-path, start, end, repos: [{path, remotes, branch, commit}]}`.
  `repos` is the repo containing the project, else each direct child repo. Launchers and `orch-findings` auto-pick only
  runs whose `project-path` is the current project; a run the user names is used regardless.
- `plans/` — copy of the epic's `.orchiestra/plans/<epic-id>/` (the originals stay), taken at `new` and refreshed at a
  final status.
- Final statuses — `orch-state set <run> status done|aborted|replan|failed` sets `run.json` `end`, refreshes `plans/`
  and, for implementation and quick runs, writes `diff.patch` (start commit..`orch/<run>`), or `diff-<repo>.patch` when the run
  recorded several repos. A repo without the `orch/<run>` branch gets no patch; a patch failure only warns.
- `state.json` — current snapshot: `{run, workflow, stage, epic, status (may be `blocked`, with a `blocked` reason, after an exhausted handoff chain), tasks: {T-001: {status, cycles, tier, agent-terminal, result}}, approvals, updated}`.
- `events.jsonl` — append-only: `{ts, run, type, stage, task, agent, terminal, data}`;
  types: `stage-enter, stage-exit, spawn, report, reap, reap-skipped, decision, hook, approval, error, subagent, handoff, cli-compaction`.
- state.json also carries `run-base`, `branch`, `escalation`, per task
  `{cycles, failures, fix-limit, base-ref, worktree, agent-terminal}`, `baseline` (`ref, failing, logs, status:
  clean|failing`, `decision`, `fix-task`, or `enabled: false`; written by `orch-baseline`), and maps
  `cycles.<stage>` (incl. `final-fix`, `final-limit`), `failures.<stage>`.
  All counters start at 0 and move only via `orch-state incr` on a real re-entry (never on
  resume). `max-cycles` = maximum number of re-entries. See `templates/state.example.json`.
- **Task isolation:** `orch-state new implementation` (or `new quick`) creates the integration branch `orch/<run>`.
  `orch-worktree create <run> <T>` → `<worktree.dir>/<project>/<run>/<T>` (default
  `${XDG_CACHE_HOME:-~/.cache}/orchiestra/worktrees`, outside the project; also `_integration`, `final`, `baseline`) on
  `orch-task/<run>/<T>`; it then runs `checks.setup` there (logged as `hook` id `setup`, exit 4 on failure → ask-user)
  and symlinks the `worktree.link` paths from the main tree;
  `merge` (the script commits `<T>: <title>`, `--no-ff` into `orch/<run>`, idempotent, exit 3 on
  conflict → ask-user); `remove`. Agents never commit. Epic diff = `git diff <run-base>..orch/<run>`.
  The final phase uses one pseudo-task worktree `final` (state `.final`, created at the first `final-checks`):
  final-review / final-checks / final-fix run in it, fixes edit it directly, `orch-worktree merge <run> final` integrates it;
  the only counter is `cycles.final-fix` (limit `cycles.final-limit`). The user merges `orch/<run>` after final approval.
  The pseudo-task worktree `baseline` (state `.baseline`) is the clean tree of the baseline stage (§7).
  The orchestrator is the single logger of `hook` events (except `setup` and the baseline hooks).
- Run subdirs: `input/` (request), `draft/` (planning drafts until publish), `results/`, `reviews/`,
  `packs/` (`<role>-<task>.md` or `<role>.md`; Q&A `code-researcher-qa-<n>.md`), `handoffs/` (`<role>[-<task>]-<n>.md`), `qa/` (`<n>.q.md`/`<n>.a.md`),
  `feedback/` (gate feedback), `logs/` (hook output), `analysis/` (log-analyzer), `prompts/` (effective agent prompts).

**Project registry.** `${XDG_STATE_HOME:-~/.local/state}/orchiestra/projects/<project.name>/project.json` lists the
checkouts of a project on this machine:
`{"version":1,"name":"<name>","checkouts":[{"path":"/abs/canonical","last-seen":"YYYY-MM-DDTHH:MM:SSZ"}]}`.
- Identity: `path` is the canonical absolute path of the **main tree** (a linked worktree resolves to its main tree, even when only the worktree has `.orchiestra/`), so all worktrees of one checkout map to one entry.
- Registration is best-effort: `project-init.sh` and `orch-state new` call `register_checkout` and only warn on failure; the run or init still succeeds. Checkouts that were set up before the registry appear after their next `project-init.sh` or new run.
- Writers take an `flock` on the project's store folder (no lock file) and replace `project.json` atomically (temp file, then `mv`). Readers (`orch-projects list|show`) take no lock and create nothing.
- A `project.json` that cannot be parsed or read is never overwritten or deleted; the writer leaves it unchanged and reports an error.
- `orch-projects prune [--dry-run]` removes checkouts whose path no longer exists, and deletes `project.json` when none is left. It edits only the registry, never `runs/`.
- Nothing under `runs/` is created, changed or removed by registry code.

Source of truth for resume: `orch-state resume <run>` prints the next stage + pending tasks.
Run id: `<workflow-initial>-<YYYYMMDD>-<HHMM>-<slug>`, e.g. `i-20261126-1810-auth`; quick runs start with `q-`.
Quick runs: state `epic` = the run id and the only task is `T-001`; the task file is `plan/T-001.md` in the run dir
(not under `.orchiestra/plans/`), gate messages go to `gates/<gate id>-<n>.md`, the final report is
`results/quick-result.md`, AC reviews are `reviews/T-001-ac[-r<n>].md`.

Planning artifacts: `.orchiestra/plans/<epic-id>/epic.md`, `tasks/T-NNN.md` (from templates).

---

## 11. Entry points

Skills (registered through mcptoon by `apply-system.sh`): `orch-plan` (starts/continues the
planning workflow; takes user input + optional existing epic), `orch-implement <epic>` and
`orch-qimpl <prompt | plan file> [--gate]` (starts/resumes a quick run; `--gate` forces the plan approval).
Each skill is a thin **launcher**: it locates the project, creates/resumes the run via `orch-state`, spawns the
respective orchestrator agent with `orch-spawn` and relays its `gate` / `question` / `handoff` / `done` / `blocked`
messages (see herdr.md). It never runs the flow itself.

---

## 12. Conventions
- Scripts: bash, `set -euo pipefail`, `--help`, `--dry-run` for anything that writes outside the repo, idempotent, no deps beyond `jq` and `hc`.
- Generated files start with `<!-- generated by orchiestra from <source>; do not edit -->` (or `"_orchiestra"` in JSON).
- Nothing outside this repo is written without `--yes` or an interactive confirm.
