# Orchiestra

A configurable multi-agent development environment: **planning** (request → validated epic + tasks, with human
approval) and **implementation** (tasks → code, reviewed, checked, fixed, finally reviewed). It is *configuration,
not a program*: agent definitions, reviewers, workflow stage graphs, decision policies, hooks, runtime maps,
templates and a few bash scripts (deps: `bash`, `jq`, `hc`) that apply them. Every agent runs as a labelled
[herdr](docs/herdr.md) session; workflow state is persisted so runs can be resumed. Product intent:
[overview.md](overview.md); contract: [docs/architecture.md](docs/architecture.md).

## Quickstart

```bash
# 1. install the system layer (symlink ~/.config/orchiestra, render agents, merge hooks, register skills)
scripts/apply-system.sh --dry-run          # shows every write, changes nothing
scripts/apply-system.sh --yes              # nothing outside the repo is written without --yes
scripts/doctor.sh                          # validate config, tools, rendered agents

# 2. set up a project
cd ~/code/my-project
<orchiestra>/scripts/project-init.sh .     # creates .orchiestra/, detects lint/typecheck/test/build checks
$EDITOR .orchiestra/orchiestra.json        # review "checks", reviewers, limits
<orchiestra>/scripts/project-override.sh agents/task-implementer.md --patch   # optional per-project tweak
<orchiestra>/scripts/apply-system.sh --project .                              # render project agents

# 3. work (inside Claude Code, in the project)
/orch-plan "add OAuth login"               # → .orchiestra/plans/<epic>/epic.md + tasks/T-NNN.md after your approvals
/orch-implement <epic-id>                  # → code per task, reviews, checks, final review, your approval
```

Requirements: `bash`, `jq`, `hc` (herdr core), Claude Code; `mcptoon` to register the two skills (skipped with a
warning if absent). Resume an interrupted run with `orch-state resume <run>` (or re-invoke the skill and name the run).
Undo the install with `scripts/apply-system.sh --uninstall --yes`.

## How it works

1. **Planning** — intake → parallel requirements analysis + code research → architect → *you approve the plan* →
   task design → validation (≤ 2 revision cycles) → *you approve the tasks* → publish → memory update.
   See [docs/flows/planning.md](docs/flows/planning.md).
2. **Implementation** — per task: implement → review (reviewers chosen by policy) → checks (lint/typecheck/test) →
   validate → fix (default 1 cycle) → re-review → done; then epic checks, final review, *your approval*, memory
   update, retrospective. See [docs/flows/implementation.md](docs/flows/implementation.md).
3. **Decisions are policies, not improvisation** — tiers, splitting, parallelism, compaction, retries and reviewer
   selection come from `config/policies/*.yaml`: [docs/decision-algorithm.md](docs/decision-algorithm.md).
4. **Layered config** — system `config/` ← project `.orchiestra/` ← local `.orchiestra/local/`:
   [docs/config-reference.md](docs/config-reference.md).

## Repo map

```text
overview.md                   product intent
docs/architecture.md          the contract every file conforms to
docs/flows/                   planning.md, implementation.md   (mermaid stage graphs, tables, sequences)
docs/decision-algorithm.md    policies as one algorithm, worked examples
docs/config-reference.md      file kinds, keys, layer resolution, overriding
docs/herdr.md                 labels, naming, tracking sessions, parent/child messages
docs/extending.md             add agent / reviewer / runtime / hook / policy rule; flow-improver proposals
docs/briefs/                  bootstrap slice briefs and reports (build history)
config/
  orchiestra.json             global settings
  agents/  reviewers/         runtime-neutral agent definitions (14 agents, 5 reviewers)
  workflows/                  planning.yaml, implementation.yaml
  policies/                   routing, decomposition, context, retries, review
  runtimes/                   claude-code, gemini, pi
  hooks/                      hooks.json + scripts/
  templates/                  epic, task, review-report, handoff, state.example.json
  skills/                     orch-plan, orch-implement
scripts/                      apply-system.sh  project-init.sh  project-override.sh  doctor.sh
                              orch-config  orch-spawn  orch-state  render-agents.sh  lib.sh
```

Per project (created by `project-init.sh`): `.orchiestra/orchiestra.json`, `plans/` (committed epics and tasks),
`runs/` (state, events, reviews, logs — gitignored), `proposals/` (flow-improver), `local/` (gitignored tweaks).

## Everyday tools

```bash
orch-config explain policies/routing.yaml    # which layer wins
orch-state show <run> --events 20            # state + recent events
hc ls --label orch.run=<run>                 # live sessions of a run
scripts/doctor.sh --project .                # validate system + project config
```
