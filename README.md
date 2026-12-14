# Orchiestra

A configurable multi-agent development environment: **planning** (request → validated epic + tasks, with human
approval) and **implementation** (tasks → code, reviewed, checked, fixed, finally reviewed), plus a **quick** run for
one small request without an epic. It is *configuration,
not a program*: agent definitions, review skill steps, workflow stage graphs, decision policies, hooks, runtime maps,
templates and a few bash scripts (deps: `bash`, `jq`, `hc`) that apply them. Every agent runs as a labelled
[herdr](docs/herdr.md) session; workflow state is persisted so runs can be resumed. Product intent:
[overview.md](overview.md); contract: [docs/architecture.md](docs/architecture.md).

## Quickstart

**1. Install.** The installer checks prerequisites, detects runtimes, shows the plan, asks once and runs doctor.
Preview every write without changing anything:

```bash
scripts/install.sh --dry-run
```

Install (nothing outside the repo is written without your yes, or `--yes`):

```bash
scripts/install.sh
```

**2. Settings** (inside Claude Code; guided, every write previewed and confirmed). Global defaults, stored in the user
layer `~/.config/orchiestra-user/`:

```
/orch-setup
```

Then, in a repo: creates `.orchiestra/` and sets checks, worktree, review and limits:

```
/orch-project-setup
```

**3. Work** (inside Claude Code, in the project). Plan a feature; after your approvals it produces
`.orchiestra/plans/<epic>/epic.md` + `tasks/T-NNN.md`:

```
/orch-plan "add OAuth login"
```

Implement it: code per task in its own worktree, reviews, checks, final review, your approval:

```
/orch-implement <epic-id>
```

One small change, no epic: give a prompt or a markdown plan file. `--gate` makes you approve the task first (without
it, only a task above low risk asks):

```
/orch-qimpl "fix the date format in the export" [--gate]
```

**4. Merge.** When the run ends the result is on branch `orch/<run>`; Orchiestra never touches your branch, **you**
merge it:

```bash
git merge orch/<run>
```

New to Orchiestra? [docs/global-setup.md](docs/global-setup.md) explains every `/orch-setup` step with examples;
[docs/project-setup.md](docs/project-setup.md) does the same for `/orch-project-setup` (per repository).

### Updating

Pull or change the repo, then run the installer again:

```bash
scripts/install.sh
```

Config, hook scripts and `orch-*` commands are symlinks into the repo, so they are live at once. The installer only
rewrites the copies that are out of date: rendered agents, hook registration in `~/.claude/settings.json`, skill copies
and links for new `orch-*` scripts. If nothing is stale it says `system layer up to date` and asks nothing.
`scripts/apply-system.sh --check` lists what is stale without writing anything.

Your settings only store what you changed, so new settings use their defaults. You reconfigure only when doctor
prints `user settings vN < vM: <section> - … -> run /orch-setup <section>`. A breaking settings change raises
`version` in `config/orchiestra.json` and adds an entry to `config/changes.json`. In each repo, refresh the
project agent copies with `scripts/apply-system.sh --project . --yes`. Doctor warns you when they are stale.

### Manual setup

What `install.sh` runs per runtime; preview first (add `--runtime R` to limit it to one runtime):

```bash
scripts/apply-system.sh --dry-run
```

Then apply:

```bash
scripts/apply-system.sh --yes
```

Validate config, tools, rendered agents and skills:

```bash
scripts/doctor.sh
```

Go to your project:

```bash
cd ~/code/my-project
```

Create `.orchiestra/` and detect the lint/typecheck/test/build checks:

```bash
<orchiestra>/scripts/project-init.sh .
```

Edit the project settings by hand:

```bash
$EDITOR .orchiestra/orchiestra.json
```

or through `orch-config`:

```bash
orch-config set orchiestra.json <key> <json> --layer project
```

Optional per-project tweak of an agent:

```bash
<orchiestra>/scripts/project-override.sh agents/task-implementer.md --patch
```

Render the project agents:

```bash
<orchiestra>/scripts/apply-system.sh --project .
```

Requirements: `bash`, `jq`, `hc` (herdr core), `git`, Claude Code; `mcptoon` to register the skills (skipped with a
warning if absent). Make sure `~/.local/bin` is on `PATH` (doctor warns otherwise). Spawned agents are Claude Code sessions
started as `claude --add-dir <run store> --agent orch-<id> --permission-mode auto`; change the mode per agent or per project (see
[config-reference](docs/config-reference.md)). Resume an interrupted run with `orch-state resume <run>` (or re-invoke the skill and name the run).
Undo the install with `scripts/install.sh --uninstall --yes`.

## How it works

1. **Planning** — intake → parallel requirements analysis + code research → architect → *you approve the plan* →
   task design → validation (≤ 2 revisions per loop) → *you approve the tasks* (a rejection goes to `rework-tasks` and
   a fresh validation loop) → publish → memory update. A hit limit pauses at `ask-user` (`limit-reached`: continue / abort).
   See [docs/flows/planning.md](docs/flows/planning.md).
2. **Implementation** — every task gets its own **git worktree** (branch
   `orch-task/<run>/<T>`, created under `~/.cache/orchiestra/worktrees/<project>/<run>/`, outside your project; `checks.setup`
   installs dependencies in each new worktree and `worktree.link` symlinks e.g. `node_modules`). Before the first task,
   a baseline run of the lint/typecheck/test checks on the clean tree finds those that already fail; you decide what to
   do with them (`checks.baseline: false` turns it off). Per task: implement → skill review (the `review.task` steps; each failing step gets one fix) → checks (lint/typecheck/test) →
   triage → fix (default 1 cycle) → `orch-worktree merge` into the integration branch `orch/<run>` → done;
   then epic checks (`build`, `test-epic`, `ui-verify`; the [`ui-verify`](docs/project-setup.md#ui-verify-browser-check-of-the-app) browser check is optional: skipped unless `checks.ui-verify` is set), final review (built-in final-reviewer, then the `review.final` steps) and fixes in one `final` worktree, *your approval*, integrate, memory update.
   Agents never commit — the
   script does — and **you merge `orch/<run>`** into your branch at the end.
   See [docs/flows/implementation.md](docs/flows/implementation.md).
3. **Quick run** — `/orch-qimpl`: a scout researches once and writes one task (a request too big for that is sent to
   `/orch-plan`) → baseline → implement → checks → review of the acceptance criteria → fixes (default 1 cycle) → merge
   into `orch/<run>`, which **you** merge. Stage graph: [config/workflows/quick.yaml](config/workflows/quick.yaml).
4. **Decisions are policies, not improvisation** — splitting, handoff, retries and review-step
   selection come from `config/policies/*.yaml`; model tiers are judged from `routing.yaml` guidance:
   [docs/decision-algorithm.md](docs/decision-algorithm.md).
5. **Delegation over herdr** — `orch-spawn` starts every agent as a labelled `hc` session (`--output`, `--cwd`,
   `--attempt`, `--outlive-parent`; the effective agent incl. project patches is passed inline with `--agents`), children
   report with `done | blocked | question | handoff` (parent replies `answer`), and `orch-reap <run> --terminal <addr>`
   frees exactly the terminals the orchestrator collected. The orchestrator is the single logger of hook events (except `setup` and the baseline hooks). Counters move only via `orch-state incr`. See [docs/herdr.md](docs/herdr.md).
6. **Layered config** — system `config/` ← user `~/.config/orchiestra-user/` ← project `.orchiestra/` ← local `.orchiestra/local/`:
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
  workflows/                  planning.yaml, implementation.yaml, quick.yaml
  policies/                   routing, decomposition, context, retries
  runtimes/                   claude-code, gemini, pi
  hooks/                      hooks.json + scripts/
  templates/                  epic, task, review-report, handoff, state.example.json
  skills/                     orch-plan, orch-implement, orch-qimpl, orch-findings, orch-setup, orch-project-setup
scripts/                      install.sh  apply-system.sh  project-init.sh  project-override.sh  doctor.sh
                              orch-config  orch-spawn  orch-reap  orch-report  orch-state  orch-worktree  orch-metrics
                              orch-baseline
                              orch-migrate-runs
                              orch-projects  (list, show, prune the project registry)
                              render-agents.sh  lib.sh
```

Per project (created by `project-init.sh`): `.orchiestra/orchiestra.json`, `plans/` (committed epics and tasks),
`local/` (gitignored tweaks) and `runs`, a gitignored symlink to the run store
`${XDG_STATE_HOME:-~/.local/state}/orchiestra/projects/<project.name>/runs` (state, events, reviews, logs;
[details](docs/project-setup.md#the-run-store)). Task worktrees live outside the project, under `worktree.dir`.

## Everyday tools

Which layer wins for a file:

```bash
orch-config explain policies/routing.yaml
```

Preview a layered write:

```bash
orch-config set orchiestra.json limits.fix-cycles-per-task 2 --layer project --dry-run
```

Projects registered on this machine, with their checkouts and newest run:

```bash
orch-projects list
orch-projects show <name>
```

Drop checkouts whose folder is gone (`--dry-run` only reports them; `orch-projects prune` never touches runs):

```bash
orch-projects prune --dry-run
orch-projects prune
```

State and recent events of a run:

```bash
orch-state show <run> --events 20
```

Next stage and per-task status/worktree/terminal (never increments counters):

```bash
orch-state resume <run>
```

Free a collected child terminal (a bare `orch-reap <run>` is refused):

```bash
orch-reap <run> --terminal <addr>
```

Live sessions of a run:

```bash
hc ls --label orch.run=<run>
```

Validate system + project config:

```bash
scripts/doctor.sh --project .
```
