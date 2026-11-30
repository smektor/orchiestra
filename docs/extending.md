# Extending orchiestra

Rules for every change: edit the source in `config/` (system) or `.orchiestra/` (one project); keep the formats in
[architecture.md](architecture.md); then run `scripts/doctor.sh` and re-render with `scripts/apply-system.sh`
(system) or `scripts/apply-system.sh --project .` (project). Generated files (`orch-*.md` in `~/.claude/agents`,
herdr templates) are never edited by hand.

## Add an agent

1. Create `config/agents/<id>.md` (kebab-case, `id` == filename) with flat frontmatter:
   ```markdown
   ---
   id: dependency-auditor
   role: dependency-auditor        # doctor.sh only knows the roles listed in its `roles` variable: add yours there
   workflow: implementation        # planning | implementation | shared
   description: One sentence — when to use this agent.
   tier: standard                  # fast | standard | deep
   capabilities: read, shell
   delegates-to:
   inputs: .orchiestra/runs/{run}/results/{task}.json
   outputs: .orchiestra/runs/{run}/results/{task}-deps.json   # no inline "#" comments in real frontmatter
   permission-mode:                # optional; empty = the runtime's mode (auto for claude-code)
   ---
   # Dependency Auditor
   ## Mission  ## Inputs  ## Procedure (numbered)  ## Decisions  ## Output contract  ## Done / stop conditions  ## Never
   ```
   No model or tool names. Procedure steps must be numbered and use exact paths and thresholds. Give every agent the shared
   **Context** section (read a given handoff first; when the `context-limit` hook fires, follow its steps; list the role's handoff contents) and the
   child-message rules: only `done <path>` | `blocked <reason>` | `question <qa-path>` | `handoff <path>`. An agent
   without `delegate` that needs an answer writes `qa/<n>.q.md` and sends `question`; it never spawns agents itself.
2. Wire it into a workflow: add a stage to `config/workflows/<name>.yaml` (`id`, `agent`, `outputs`, `resume`, `cwd:
   worktree` if it works on a task's files, `next` for every outcome) and point an existing stage's `next` at it. If the
   stage is a user gate, add its options to `retries.yaml` → `ask-user.options.<workflow>.<gate>.<ask>` (each option must
   be a key of the gate's `next`; doctor checks this). Never route `blocked` / crash / `handoff` as edges — those go
   through `retries.yaml` `agent-failure`.
3. The orchestrator spawns it with `orch-spawn <id> --run … --stage … [--task T] --output <primary output> "<text>"`, so
   its `outputs` must be paths the orchestrator can pass (`--output` is required for placeholders other than
   `{run}/{task}/{epic}` or several paths), and reaps it after collecting with `orch-reap <run> --terminal <addr>` (never a bare `orch-reap <run>`). If it needs a context pack,
   add an entry to `policies/context.yaml` → `packs` (file `packs/<role>-<task>.md` or `packs/<role>.md`). Its tier comes
   from its frontmatter `tier` unless the orchestrator judges otherwise with `policies/routing.yaml` guidance.
4. `scripts/doctor.sh` (frontmatter, workflow refs and `next` targets, `delegates-to`, ask-user options ⊆ `next`), then
   `scripts/apply-system.sh --yes` (renders `orch-<id>.md`; the Claude command is `claude --agent orch-<id>`).

Per-project only: `project-override.sh agents/<id>.md --patch` (tweak) or without `--patch` (replace).

## Add a review step

Reviews are **skills**, not agents. Install the review skill (any skill that reviews a diff, e.g. `code-review`,
`ponytail-review`) so Claude can invoke it, then add a step for it to `review.task` (after each task) and/or
`review.final` (after the built-in `final-reviewer`, on the whole epic). A step is
`{skill (required), args?, rechecks? (default 0), tier?}`: `rechecks: n` re-checks the previous blocker/major
findings up to `n` extra rounds, each after a fix; `tier` overrides routing for that step's `skill-reviewer`.

A list in a higher layer **replaces** the lower one (JSON arrays are not merged), so each layer lists its full set.
Put your own defaults for every project in the **user layer**, `~/.config/orchiestra-user/orchiestra.json`
(`ORCH_USER_HOME` moves it); override per project in `.orchiestra/orchiestra.json` (or `.orchiestra/local/`):

```jsonc
// ~/.config/orchiestra-user/orchiestra.json  (global: every project reviews with skill A)
{ "review": { "task": [ { "skill": "code-review", "args": "high" } ] } }

// <project>/.orchiestra/orchiestra.json  (this project instead: B, then C with re-checks)
{ "review": { "task": [ { "skill": "security-review" },
                        { "skill": "ponytail-review", "rechecks": 1, "tier": "deep" } ] } }
```

Steps run in order; each failing step (open blocker/major) gets one fix before the next step starts. The report for
step `i` is `reviews/<task>-s<i>-<skill>.md` in the `templates/review-report.md` format. `orch-config get orchiestra.json` shows the effective list; set a layer's list to `[]` to turn skill review off.

## Add a runtime (gemini / pi example)

A runtime is one JSON file; no other file changes.

1. `config/runtimes/<id>.json` (see `pi.json`; `gemini.json` is EXPERIMENTAL). Placeholders in `command`:
   `{id} {model} {permission_mode} {prompt_file} {tier}`; the template is split into an argv array before substitution.
   Optional `permission-mode` (claude-code uses `auto`) and `prompt-mode` (`agent` | `file` | `first-message`):
   ```json
   { "id": "pi",
     "command": "pi --model {model} --append-system-prompt {prompt_file}",
     "agent-dir": { "system": null, "project": null },
     "render-agents": false,
     "prompt-mode": "file",
     "models": { "fast": "anthropic/claude-haiku-5-5", "standard": "anthropic/claude-sonnet-5-5", "deep": "anthropic/claude-opus-5-5" },
     "capabilities": { "read": ["read","grep","find","ls"], "write": ["edit","write"], "shell": ["bash"], "web": [], "memory": [], "delegate": ["bash"] } }
   ```
   `render-agents: false` / `prompt-mode: file` means `orch-spawn` writes the effective agent body to
   `runs/<run>/prompts/<agent>.md` and passes it as `{prompt_file}`; `prompt-mode: agent` (claude-code) instead relies on
   `--agent orch-{id}` plus the effective agent passed inline (`inline-agents-flag`, e.g. `--agents`); give a new
   runtime that flag if its CLI supports inline agent definitions. `gemini.json` ships with unverified flags
   (see its `_note`); check them against your installed CLI.
2. Use it: global `orchiestra.json` → `"runtime": {"default": "pi"}`, or per agent
   `"runtime": {"per-agent": {"code-researcher": "gemini"}}`, or one spawn: `orch-spawn … --runtime gemini`.
3. Override models for one project with `.orchiestra/runtimes/pi.json` (JSON deep merge, only the changed keys).
4. Verify with `orch-spawn <agent> --run r --stage s --runtime pi --dry-run "x"`; `doctor.sh` checks the runtime shape
   (`id`, `command`, `models.fast|standard|deep`, `capabilities`, `render-agents`).

Runtime hooks (SessionStart / SessionEnd) are only merged for runtimes that have a `runtime-hook` entry in `hooks.json`
(currently `claude-code`); other runtimes work without labels set by the hook because `orch-spawn` labels at spawn.

## Add a hook

*Workflow hook* (a check run by the orchestrator):
1. Add the command to the project: `.orchiestra/orchiestra.json` → `"checks": {"security-scan": "pnpm audit"}`. It runs
   inside the task worktree (post-task) or the `final` worktree (post-epic); dependencies are installed there by
   `checks.setup` and `worktree.link` (see config-reference).
2. Add it to an event: `"hooks": {"post-task": ["lint", "typecheck", "test", "security-scan"]}` — arrays are
   replaced on merge, so list them all.
3. Declare it in `config/hooks/hooks.json` if it is system-wide:
   `{ "id": "security-scan", "event": "post-task", "run": "hooks/scripts/run-project-check.sh security-scan", "blocking": true, "timeout": 300 }`.
   `hooks.json` `run` is authoritative for what a hook id executes; a check name with no `checks` entry exits 0 with
   "not configured, skipping" (`test-epic` falls back to `checks.test`). The orchestrator is the single logger of the `hook`
   event — the script does not (only `orch-worktree` logs `setup`).

*Runtime hook* (runs inside the agent session): add an entry with `"runtime-hook": {"claude-code": "<Event>"}` and a
script under `hooks/scripts/` (executable), then `apply-system.sh --yes` merges it into `~/.claude/settings.json`
as managed hook groups identified by their command prefix `~/.config/orchiestra/hooks/` (there is no marker key;
session end maps to Claude `SessionEnd`); `--uninstall` removes exactly those groups and keeps a single rolling backup of
`settings.json`.

## Add or change a policy rule

1. Pick the file from the table in [decision-algorithm.md](decision-algorithm.md); copy it for the project:
   `scripts/project-override.sh policies/retries.yaml` (the whole file is replaced, not merged).
   (`routing.yaml` has no rules — to steer tiers, edit its `tiers` / `examples` guidance, e.g. add
   `"anything under payments/ -> deep"`.)
2. Insert a rule at the right position — **first match wins**, so specific rules go above general ones:
   ```yaml
   - id: crash-escalate
     when: "failure-kind == agent-crash and failures <= limits.agent-retries"
     then: { action: retry, tier: escalate }
     why: "a crashed agent is respawned one tier up"
   ```
3. Use only the inputs declared in the file's `inputs:` list; a missing input takes the file's `defaults:` (with
   neither, the comparison is false). Reference thresholds as `limits.<key>` (same file) or `config.<path>`
   (`orchiestra.json`) instead of hard-coding numbers, so a project can retune `limits`. Always give a `why:`. For
   `retries.yaml`, `then.action` must exist in the stage's `next`, and new asks need an `ask-user.options` entry.
4. `doctor.sh`, then run a task and check the `decision` events: `orch-state show <run> --events 50 | grep decision`.

## flow-improver proposals lifecycle

`flow-improver` runs as the last stage (`retrospective`) of an implementation run, or on demand on finished runs
(`status` done/aborted/failed). It **proposes, never applies**.

1. **Analyse** `events.jsonl` / `state.json` of finished runs: retries, escalations, review findings, gate rejections,
   handoffs, flaky hooks. Rule changes need ≥ 3 finished runs and ≥ 3 evidence rows; fewer runs → metrics only.
2. **Write** `.orchiestra/proposals/<YYYY-MM-DD>-<slug>.md` with frontmatter `status: proposed`, `target-layer`
   (project | system | local), `target-file`, `runs`, `metric`, and sections Problem · Evidence · Proposed diff ·
   Expected effect · Risk / how to revert · Apply with. One proposal = one file = one change. A run summary goes to
   `<date>-metrics.md`. A duplicate target+rule gets `## Additional evidence` appended to the open proposal.
3. **Review** (human): read the proposal; check the evidence rows against the cited events.
4. **Apply** manually using its "Apply with" line — typically `scripts/project-override.sh <file>` (or `--patch`
   for agents), then apply the diff, then `doctor.sh`. System-layer proposals are changes in this repo.
5. **Close**: the agent only ever writes `status: proposed` and treats an open proposal as one it must not
   duplicate. Closing is manual — edit `status:` (suggested convention: `applied` / `rejected`) so it no longer counts as
   open; the next retrospective measures the metric again.
