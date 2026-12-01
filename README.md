# Orchiestra

A configurable multi-agent development environment: **planning** (request → validated epic + tasks, with human
approval) and **implementation** (tasks → code, reviewed, checked, fixed, finally reviewed). It is *configuration,
not a program*: agent definitions, review skill steps, workflow stage graphs, decision policies, hooks, runtime maps,
templates and a few bash scripts (deps: `bash`, `jq`, `hc`) that apply them. Every agent runs as a labelled
[herdr](docs/herdr.md) session; workflow state is persisted so runs can be resumed. Product intent:
[overview.md](overview.md); contract: [docs/architecture.md](docs/architecture.md).

## Quickstart

```bash
# 1. install: checks prerequisites, detects runtimes, shows the plan, asks once, runs doctor
scripts/install.sh --dry-run               # shows every write, changes nothing
scripts/install.sh                         # nothing outside the repo is written without your yes (or --yes)

# 2. settings (inside Claude Code) — guided, every write previewed and confirmed
/orch-setup                                # global defaults (user layer ~/.config/orchiestra-user/)
/orch-project-setup                        # in a repo: creates .orchiestra/, checks, worktree, review, limits

# 3. work (inside Claude Code, in the project)
/orch-plan "add OAuth login"               # → .orchiestra/plans/<epic>/epic.md + tasks/T-NNN.md after your approvals
/orch-implement <epic-id>                  # → code per task in its own worktree, reviews, checks, final review, your approval

# 4. when the run ends: the result is on branch orch/<run> — YOU merge it
git merge orch/<run>                       # orchiestra never touches your branch
```

### Manual setup

```bash
scripts/apply-system.sh --dry-run|--yes [--runtime R]   # what install.sh runs per runtime
scripts/doctor.sh                                       # validate config, tools, rendered agents, skills
cd ~/code/my-project
<orchiestra>/scripts/project-init.sh .                  # creates .orchiestra/, detects lint/typecheck/test/build checks
$EDITOR .orchiestra/orchiestra.json                     # or: orch-config set orchiestra.json <key> <json> --layer project
<orchiestra>/scripts/project-override.sh agents/task-implementer.md --patch   # optional per-project tweak
<orchiestra>/scripts/apply-system.sh --project .                              # render project agents
```

Requirements: `bash`, `jq`, `hc` (herdr core), `git`, Claude Code; `mcptoon` to register the skills (skipped with a
warning if absent). Make sure `~/.local/bin` is on `PATH` (doctor warns otherwise). Spawned agents are Claude Code sessions
started as `claude --agent orch-<id> --permission-mode auto`; change the mode per agent or per project (see
[config-reference](docs/config-reference.md)). Resume an interrupted run with `orch-state resume <run>` (or re-invoke the skill and name the run).
Undo the install with `scripts/install.sh --uninstall --yes`.

## How it works

1. **Planning** — intake → parallel requirements analysis + code research → architect → *you approve the plan* →
   task design → validation (≤ 2 revisions per loop) → *you approve the tasks* (a rejection goes to `rework-tasks` and
   a fresh validation loop) → publish → memory update. A hit limit pauses at `ask-user` (`limit-reached`: continue / abort).
   See [docs/flows/planning.md](docs/flows/planning.md).
2. **Implementation** — every task gets its own **git worktree** (`.orchiestra/worktrees/<run>/<T>`, branch
   `orch-task/<run>/<T>`, created under `~/.cache/orchiestra/worktrees/<project>/<run>/`, outside your project; `checks.setup`
   installs dependencies in each new worktree and `worktree.link` symlinks e.g. `node_modules`). Per task: implement → skill review (the `review.task` steps; each failing step gets one fix) → checks (lint/typecheck/test) →
   triage → fix (default 1 cycle) → `orch-worktree merge` into the integration branch `orch/<run>` → done;
   then epic checks, final review (built-in final-reviewer, then the `review.final` steps) and fixes in one `final` worktree, *your approval*, integrate, memory update.
   Agents never commit — the
   script does — and **you merge `orch/<run>`** into your branch at the end.
   See [docs/flows/implementation.md](docs/flows/implementation.md).
3. **Decisions are policies, not improvisation** — splitting, handoff, retries and review-step
   selection come from `config/policies/*.yaml`; model tiers are judged from `routing.yaml` guidance:
   [docs/decision-algorithm.md](docs/decision-algorithm.md).
4. **Delegation over herdr** — `orch-spawn` starts every agent as a labelled `hc` session (`--output`, `--cwd`,
   `--attempt`, `--outlive-parent`; the effective agent incl. project patches is passed inline with `--agents`), children
   report with `done | blocked | question | handoff` (parent replies `answer`), and `orch-reap <run> --terminal <addr>`
   frees exactly the terminals the orchestrator collected. The orchestrator is the single logger of hook events. Counters move only via `orch-state incr`. See [docs/herdr.md](docs/herdr.md).
5. **Layered config** — system `config/` ← user `~/.config/orchiestra-user/` ← project `.orchiestra/` ← local `.orchiestra/local/`:
   [docs/config-reference.md](docs/config-reference.md).

## Repo map

```text
overview.md                   product intent
docs/architecture.md          the contract every file conforms to
docs/flows/                   planning.md, planning.html, implementation.md, implementation.html   (mermaid stage graphs, tables, sequences; html = interactive)
docs/decision-algorithm.md    policies as one algorithm, worked examples
docs/config-reference.md      file kinds, keys, layer resolution, overriding
docs/herdr.md                 labels, naming, spawn flags, reaping, tracking sessions, messages, counters
docs/extending.md             add agent / review skill / runtime / hook / policy rule; workflow metrics (orch-metrics)
docs/briefs/                  bootstrap slice briefs and reports (build history)
config/
  orchiestra.json             global settings
  agents/                     runtime-neutral agent definitions
  workflows/                  planning.yaml, implementation.yaml
  policies/                   routing, decomposition, context, retries
  runtimes/                   claude-code, gemini, pi
  hooks/                      hooks.json + scripts/
  templates/                  epic, task, review-report, handoff, state.example.json
  skills/                     orch-plan, orch-implement, orch-findings, orch-setup, orch-project-setup
scripts/                      install.sh  apply-system.sh  project-init.sh  project-override.sh  doctor.sh
                              orch-config  orch-spawn  orch-reap  orch-report  orch-state  orch-worktree  orch-metrics
                              render-agents.sh  lib.sh
```

Per project (created by `project-init.sh`): `.orchiestra/orchiestra.json`, `plans/` (committed epics and tasks),
`runs/` (state, events, reviews, logs — gitignored), `worktrees/` (legacy in-tree location, still gitignored; worktrees now live under `worktree.dir`),
`local/` (gitignored tweaks).

## Everyday tools

```bash
orch-config explain policies/routing.yaml    # which layer wins
orch-config set orchiestra.json limits.fix-cycles-per-task 2 --layer project --dry-run   # preview a layered write
orch-state show <run> --events 20            # state + recent events
orch-state resume <run>                      # next stage, per-task status/worktree/terminal (never increments)
orch-reap <run> --terminal <addr>            # free a collected child terminal (a bare `orch-reap <run>` is refused)
hc ls --label orch.run=<run>                 # live sessions of a run
scripts/doctor.sh --project .                # validate system + project config
```
