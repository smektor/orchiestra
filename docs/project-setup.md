# Project setup guide

A beginner's guide to configuring Orchiestra **for one repository**. It explains what each step of the
`/orch-project-setup` walkthrough does, when you would change it, and what a change looks like. It also shows how to do the
same by hand.

Do the global setup first ([global-setup.md](global-setup.md)): it installs Orchiestra and sets your personal defaults
for every repo. This guide covers what is **specific to one repo**.

---

## 1. What you are configuring

Orchiestra runs a team of AI agents on your code. You plan a feature with `/orch-plan "<feature>"`, which gives an
**epic** split into **tasks**. You implement it with `/orch-implement <epic>`: each task is coded in its own
**worktree** (a separate checkout of your repo), then checked, reviewed and fixed. The result lands on a branch
`orch/<run>`. More detail: [global-setup §1](global-setup.md#1-what-you-are-configuring).

Some of this depends on the repository, so the global defaults cannot know it:

| repo-specific fact | why Orchiestra needs it |
|---|---|
| how to lint, typecheck, test, build | after every task it runs these **checks** to see whether the agent's code works |
| how to install dependencies | a fresh worktree has no `node_modules` / `.venv`; agents can't run tests without them |
| which local files to share | `.env` files are not in git, so a worktree does not have them |
| team conventions | e.g. "use pnpm", "never edit `generated/`": you teach the agents through **patches** |
| how strict to be here | review skills, fix limits and approval gates can differ from your global defaults |

All of this lives in a folder **inside the repo**: `.orchiestra/`. Run data (state, reviews, logs) is the exception: it is
kept outside the repo in the run store ([§3](#3-what-lands-in-your-repo)).

---

## 2. Before you start

1. **Global setup is done.** This should print a path ending in `orch-config`:

   ```bash
   command -v orch-config
   ```

   If it prints nothing, follow [global-setup §2](global-setup.md#2-before-you-start) first.

2. **You are in a git repository.** Orchiestra relies on git worktrees. Run this from the repo; it prints the repo root:

   ```bash
   git rev-parse --show-toplevel
   ```

3. **Start Claude Code from the repo root** (or any folder inside it). The walkthrough configures the repo you are in.

4. Optional but helpful: commit or stash your work first, so you can see exactly what setup adds with `git status`.

---

## 3. What lands in your repo

The first run creates this (`project-init.sh` does it, after you confirm):

```
<repo>/
├── .gitignore               + .orchiestra/local/  .orchiestra/runs
├── .claude/settings.local.json   + access to the run store
└── .orchiestra/
    ├── orchiestra.json      project settings           committed, shared with the team
    ├── README.md            short explanation          committed
    ├── agents/              agent patches (optional)   committed
    ├── plans/               epics and tasks from /orch-plan   committed
    ├── local/               your personal overrides    gitignored
    └── runs ──▶ run store   symlink (created by the first run)    gitignored
```

The first `orchiestra.json` contains only what was detected, for example:

```json
{
  "version": 1,
  "project": { "name": "shop", "memory-project": null },
  "checks": {
    "lint": "pnpm run lint",
    "test": "pnpm run test",
    "build": "pnpm run build",
    "setup": "pnpm install --frozen-lockfile --prefer-offline"
  }
}
```

Every key that is **not** in this file comes from your global settings, and from there from the system defaults.

If you add agent patches, a second place gets files: `<repo>/.claude/agents/orch-*.md`. These are rendered copies
of the agents for Claude Code. They are generated, so you don't edit them by hand.

### The run store

Run data lives in `${XDG_STATE_HOME:-~/.local/state}/orchiestra/projects/<project.name>/runs/<run-id>/`;
`.orchiestra/runs` is only a symlink to it. `project.name` is therefore **required** ([step 1](#step-1--name-what-the-project-is-called)).
What a run folder holds: [architecture §10](architecture.md#10-workflow-state-projectorchiestrarunsrun-id).

Claude Code denies writes through the link unless the store is allowed. `project-init.sh` adds the project's store folder
to `permissions.additionalDirectories` in `<repo>/.claude/settings.local.json`, and spawned Claude Code agents get it with
`--add-dir`. **If the repo was initialised before the run store, run `project-init.sh .` again**.

### The project registry

`project-init.sh` and `orch-state new` also record this checkout in
`${XDG_STATE_HOME:-~/.local/state}/orchiestra/projects/<project.name>/project.json`: the canonical path of the main tree and
the time it was last seen. Registration is best-effort: if it fails, the command prints a warning and carries on.
`orch-projects list` shows the registered projects, `orch-projects show <name>` one project, and
`orch-projects prune [--dry-run]` drops checkouts whose folder is gone. Details: [architecture §10](architecture.md#10-workflow-state-projectorchiestrarunsrun-id).

### Moving existing runs

Runs created before the run store sit in a real `.orchiestra/runs` directory, and no new run starts until they are moved:

```bash
orch-migrate-runs --dry-run          # orch-migrate-runs [--dry-run] [root…]   (default root: ~/Documents/code)
orch-migrate-runs
```

Re-run `install.sh` first to put the command on your PATH. It skips projects without a `project.name` or with a running
run, and never overwrites. Runs without a `run.json` are never picked automatically: name the run to resume it or to show
its findings.

---

## 4. Project layer or local layer?

Settings come from four layers. Each one overrides the one to its left:

```
 system ─────────▶ user ─────────────▶ project ───────────────▶ local           (right wins)
 ~/.config/       ~/.config/           <repo>/.orchiestra        <repo>/.orchiestra/local
 orchiestra       orchiestra-user      committed, team           gitignored, only you
                  (/orch-setup)        ▲ /orch-project-setup WRITES ONE OF THESE ▲
```

The walkthrough asks **once** which of the two it should write:

| choose | for | examples |
|---|---|---|
| **Project** (`.orchiestra/`) | facts about the repo that everyone needs | check commands, dependency install, review skills the team agreed on, agent conventions |
| **Local** (`.orchiestra/local/`) | your personal preferences for this repo | skip the final approval gate, run one agent on another runtime, a higher fix limit |

If you are unsure, pick **Project** for a first setup: checks and install commands are team facts. Run the
walkthrough again with **Local** later for personal tweaks.

The same three merge rules as in the global guide apply:

1. **Objects merge key by key.** A project that only sets `checks.lint` still gets everything else from the lower
   layers.
2. **Arrays are replaced whole.** This one surprises people the most:

   | layer | `review.task` |
   |---|---|
   | user (global) | `[{"skill": "code-review"}]` |
   | project | `[{"skill": "security-review"}]` |
   | **effective in this repo** | **`[{"skill": "security-review"}]`**: `code-review` is gone |

   To keep both, the project must list both. The same goes for `worktree.link` and `hooks.*`.
3. **`null` deletes, `unset` falls back.** `orch-config set … null` removes the key from the result whatever lower layers
   say. `orch-config unset …` removes it from this layer only, so the value from the layer below applies again.

Worked example for one key:

| layer | `limits.fix-cycles-per-task` |
|---|---|
| system | `1` |
| user | `2` |
| project | `3` |
| local (you) | — |
| **effective in this repo** | **`3`** |
| in every other repo | `2` |

---

## 5. Running the walkthrough

Inside Claude Code, in the repo, run all seven steps:

```
/orch-project-setup
```

Or only one step: `name`, `checks`, `setup`, `review`, `limits`, `runtime` or `agents`. For example:

```
/orch-project-setup checks
```

Or read-only mode. It explains every step and shows the values, but asks nothing, runs nothing and writes nothing:

```
/orch-project-setup --show
```

### Step 0: preflight and init

The walkthrough first checks that Orchiestra is installed and that you are in a git repo.

**If the repo has no `.orchiestra/` yet**, it shows what initialisation would do (a dry run), e.g.:

```
project: shop  checks: {"lint":"pnpm run lint","test":"pnpm run test","build":"pnpm run build","setup":"pnpm install --frozen-lockfile --prefer-offline"}
```

How to read it:

- `project:` is the name: the one already set, else the repo name (git `origin` remote, else the main worktree folder,
  else the folder).
- `checks:` lists each detected check and its command. `setup` is the dependency install, detected from the lockfile.
  If a check you expect is missing, nothing was detected for it; you can add it in step 2.

Then it asks **Initialise** / **Cancel**. This is the only thing written before the end of the walkthrough.

**If `.orchiestra/` already exists**, it shows the current files instead and you review or update them.

Then it asks the **layer** question (§4) and loads the system defaults, your global values and the effective values for
this repo.

### Every step looks the same

```
## Step 2/7 — checks
<small diagram: where the setting acts in the workflow>
What it does: <plain explanation>
| key          | system default | global (user) | current effective | proposed       |
| checks.lint  | —              | —             | pnpm run lint     | pnpm run lint  |
Recommendation: pnpm run lint — detected from package.json.
```

You answer one of:

- **Keep current**: nothing changes.
- **Recommended (…)**: take the proposed value. For repo facts (name, checks, setup) this is what was detected. For
  everything else it is your **global** value, i.e. no override, unless something in the repo argues for one (the
  walkthrough then says what).
- **Custom value**: type your own (JSON for maps and lists).
- **Skip the rest**: jump to the end.

Every change is only previewed (`orch-config set … --dry-run` prints a diff) and added to a change list. Choosing the
global value for a key this layer had overridden is recorded as an `unset`.

For check and setup commands you are also offered **Run once now**. A command never runs without that yes. The result
shows PASS/FAIL and how long it took. A failing command can still be kept, e.g. if the tests are red today.

### Finish

1. A summary table: `layer | key / file | before | after | set / unset / patch`.
2. One combined diff, plus the full text of any agent patch.
3. **Apply all** or **Cancel**. Nothing is written before **Apply all**.
4. After writing: if a patch changed, it renders the agents into `.claude/agents/`. It always runs `doctor.sh --project`
   and reports problems.
5. It reminds you to **review and commit `.orchiestra/` yourself**. The walkthrough never commits.

`/orch-project-setup` only writes inside `<repo>/.orchiestra/` (plus the `.gitignore` lines and the run-store entry in
`.claude/settings.local.json` at init, and the `.claude/agents/orch-*.md` renders). It never touches your source code, your global settings or `~/.claude/settings.json`,
and never starts a workflow.

---

## 6. The seven steps

Each example is the exact command the walkthrough runs on **Apply all**; you can run it yourself from the repo root. Use
`--layer local` instead of `--layer project` for a personal override.

### Step 1 — name: what the project is called

| key | default |
|---|---|
| `project.name` | **required**; init suggests the repo name (git `origin` remote, else the main worktree folder, else the folder) |
| `project.memory-project` | `null` = no Basic Memory (see below) |

**What it does.** `project.name` labels the run and names the project's folder in the run store ([§3](#the-run-store)):
checkouts with the same name share run history. It must be one path component: non-empty, no `/`, not `.` or `..`.
Without a valid name no run starts. `memory-project` is the **Basic Memory** project the agents read before
planning and write to after a run. Basic Memory is a notes store that keeps what agents learned about the repo.
It must be set explicitly, there is no detection: with `null` (or `false`, a silent opt-out) agents skip memory and the memory-update
step is skipped; `null` prints a hint after `project-init` and at the end of each run. If the project does not exist yet, the memory-update step creates it at `~/basic-memory-<name>`
(`doctor.sh` warns beforehand, so a typo is caught). Set it in the local layer:
`orch-config set orchiestra.json project.memory-project '"shop"' --layer local`.

**When to change.** If the detected name is unhelpful (e.g. `app`) or clashes with an unrelated repo, or the repo should
share a memory project with another repo. Pick `project.name` before the first run: after a rename the existing link
points at the old folder and runs stop with an error.

**Example:**

```bash
orch-config set orchiestra.json project.memory-project '"shop"' --layer project
```

### Step 2 — checks: how to verify the agents' code

| key | when it runs |
|---|---|
| `checks.lint` | after each task, in the task's worktree |
| `checks.typecheck` | after each task |
| `checks.test` | after each task |
| `checks.build` | after all tasks are merged, in the `final` worktree |
| `checks.test-epic` | after all tasks are merged; falls back to `checks.test` if unset |

```
task-implementer ─▶ post-task:  lint ▸ typecheck ▸ test ─▶ review ─▶ triage ─▶ fix / merge
all merged ──────▶ post-epic:  build ▸ test-epic ────────▶ final review ─▶ your approval
```

**What it does.** Each value is a shell command. A failing check sends the task to a fix agent. **Which** checks run
is your global `hooks.post-task` / `hooks.post-epic` ([global-setup step 7](global-setup.md#step-7--hooks-which-checks-run-and-when));
this step sets **what command** each one runs in this repo. A check with no command is skipped
(`check 'typecheck': not configured, skipping`), not failed.

What `project-init` detects:

| file in the repo | detected checks |
|---|---|
| `package.json` | scripts `lint`, `typecheck` (or `type-check`), `test`, `build`, run with pnpm / yarn / npm depending on the lockfile |
| `pyproject.toml` | `ruff check .` if ruff is mentioned, `mypy .` / `pyright`, `pytest` if pytest or a `tests/` folder exists |
| `Makefile` | targets `lint`, `typecheck`, `test`, `build` → `make <target>` |

**When to change.** Add a check that wasn't detected; use a faster command per task (one that runs only unit tests) and keep
the slow suite for `test-epic`. Commands must work from the repo root, without user input.

**Example:**

```bash
orch-config set orchiestra.json checks '{"lint": "pnpm lint", "typecheck": "pnpm tsc --noEmit", "test": "pnpm test:unit", "test-epic": "pnpm test"}' --layer project
```

(`checks` is an object, so this merges with keys you don't mention, such as `checks.setup`.)

### ui-verify: browser check of the app

`ui-verify` is an optional check that opens the running app in a browser and runs the steps the epic's plan wrote for it.
It runs once, after all tasks are merged and the final review has passed, and only for epics that were accepted with it
at plan approval. It is off unless `checks.ui-verify` is set.

**Enable.** `/orch-project-setup`, step 2 (checks), asks about it when a web UI is detected and offers **agent-browser**
(recommended: **None**). By hand, with the same keys:

```bash
orch-config set orchiestra.json checks.ui-verify '"~/.config/orchiestra/hooks/scripts/ui-verify.sh"' --layer project
orch-config set orchiestra.json ui-verify.health-url '"http://localhost:3000/health"' --layer project
orch-config set orchiestra.json ui-verify.base-url '"http://localhost:3000"' --layer project
orch-config set orchiestra.json ui-verify.start.command '"pnpm start"' --layer project   # or ui-verify.start.compose-service
```

The keys and their defaults are in [config-reference](config-reference.md#2-file-kinds).

**Install the tool.** Once per machine, as your OS user (no sudo):

```bash
npm install -g agent-browser
agent-browser install
```

`agent-browser install` downloads Chrome for Testing. If it reports missing shared libraries on Linux, `agent-browser install --with-deps`
installs system packages through `sudo`; orchiestra never runs it, so run it yourself if you need it. `doctor.sh` warns when
`checks.ui-verify` is set and `agent-browser` is not on PATH.

**Per epic: the question.** The planner proposes browser verification only when `checks.ui-verify` is set and the change is
visible in the web UI. The plan approval gate then shows the proposed steps and asks Yes or No. The answer becomes the `ui-verify` key in the
epic's `epic.md` (No, or a skipped gate, = off). To turn it off for one epic later, edit the frontmatter of that epic's `epic.md`:

```markdown
---
ui-verify: off
---
```

A missing key also means off. The runner reads the live `epic.md` first, so an edit made during the run is honoured.

**Steps.** The `## UI verification` section of `epic.md` is `none`, or one fenced block with one step per line. A step is
`agent-browser <subcommand> [args]`, with a `# (E-AC-n)` comment that names the epic acceptance criterion it checks:

````markdown
## UI verification
```
agent-browser open /login                        # (E-AC-1)
agent-browser fill "#email" {{ui-user}}          # (E-AC-1)
agent-browser fill "#password" {{ui-password}}   # (E-AC-1)
agent-browser click "button[type=submit]"        # (E-AC-1)
agent-browser wait "#dashboard" --state visible  # (E-AC-2)
```
````

- Allowed subcommands: `open click fill press wait snapshot get is console errors`. Allowed flags: `-i -c -d -s --json --clear --text --timeout`,
  plus `--state` after `wait` only. Anything else is refused, and so is `get cdp-url`.
- Steps are data, not shell: the characters `;`, `|`, `&`, `$`, backtick, `<`, `>`, `(`, `)` and backslash are refused outside
  comments. Nothing is passed to a shell.
- `{{ui-user}}` and `{{ui-password}}` are replaced with the credentials when the step runs, one argument each. The values
  are written as `***` in output and evidence.

**Skipped (exit 0, `ui-verify: skipped: …`)**: `ui-verify: off` or no key in `epic.md`; no `## UI verification` section; the
section is empty or `none`. Skips are not failures.

**Failed (exit 1)**: a step fails; an error-level browser console message or a page error appears; `health-url` does not
answer within `health-timeout-s`; the configuration is wrong (missing `health-url`, neither or both of `start.*`, a bad step
or a placeholder with no value set). The failure goes to the final fix cycle described below.

**Environment failure (exit 69)**: the first line is `ui-verify: environment failure: <reason>`. Causes: `agent-browser` is not on
PATH; `health-url` already answers before the start, so another stack would be verified by mistake; the browser cannot launch.
If the host forbids the Chrome sandbox, set `AGENT_BROWSER_ARGS=--no-sandbox` in your environment; the runner never sets it.

**Evidence.** `.orchiestra/runs/<run>/evidence/ui-verify/epic/` (the run store, linked from the project): `NN-<subcommand>.png`
after each step, `final.png`, `console.txt`, `errors.txt`, `steps.log` and `app.log`. Each run clears the folder. Text files
are redacted; screenshots are **not**, and can show data that was on screen.

**Credentials: local layer only.** Put `ui-verify.credentials` in `.orchiestra/local/orchiestra.json`, which is gitignored.
`/orch-project-setup` writes it with `--layer local` and refuses unless the file is ignored. Never put it in `epic.md`,
a committed file or a task file.

**Docker.** The check is in `docker-lock.checks`, so it waits for the machine-wide Docker lock, and the lock may wait once per
pass even when there is nothing to verify. When the check ends, its compose project (`orch-<run>-epic`) is taken down; see
[Docker-using checks](#docker-using-checks). If the app runs in compose, publish its web port to the host (`ports:`):
the browser runs on the host, not in a container, and reaches the app through the published port.
A layer that replaces `hooks.post-epic` or `docker-lock.checks` must keep `ui-verify`; `doctor.sh` warns when it does not.

**Limits.**

- Runs once, after the epic. There are no per-task browser runs.
- Final review runs before final checks, so the reviewer does not see the screenshots on the first pass.
- The one final fix cycle is shared with `build` and `test-epic`.
- The `health-url` refusal and screenshot redaction are described above (Environment failure, Evidence).

### Docker-using checks

A check listed in `docker-lock.checks` (default `test` and `test-epic`) takes a machine-wide lock when it runs in a worktree
that has a compose file (`docker-lock.compose-files`). Its keys are in [config-reference](config-reference.md#2-file-kinds).

- **When a check waits.** Only one locked check runs at a time. A second one prints `waiting for docker lock (up to <N> min,
  lock: <path>)` and waits. If it gets no lock within `docker-lock.wait-min` minutes it exits 75 and prints
  `docker lock wait timed out after <N> min (lock: <path>)` on stderr. The orchestrator treats exit 75 as a failed hook, and
  the log-analyzer classifies it as `flaky`, not as a code failure. The wait prints nothing after its first line, so the
  parent sees it as silence and counts it against its report timeout; agents are told to give such checks a long timeout or run them in the background.
- **Project name.** The check runs with `COMPOSE_PROJECT_NAME=orch-<run>-<task>` (lowercased; characters other than
  `a-z0-9_-` become `-`). Only the check process gets this variable; the target project's files are not changed.
- **Teardown.** When the check command returns, with any exit code, the script runs
  `docker compose -p orch-<run>-<task> down --remove-orphans` in the worktree and only then releases the lock. This removes
  that project's containers and networks. It never removes volumes, and it never touches other projects. The check's exit code is kept;
  a failed teardown prints `docker-teardown: warning: ...` on stderr.
- **Interrupts.** A signal to the script is acted on only after the check command returns. Ctrl-C in a terminal also reaches
  the check, so it returns and the teardown runs. A hung check that is signalled alone keeps the lock until it ends.
- **Killed check.** A SIGKILL to the script, or a crash, skips the teardown. The lock is released, but containers may remain;
  use the third cleanup command below.

**Cleanup.** Volumes stay after a run. A re-run of the same task reuses its volumes (same project name), so they accumulate until
you remove them:

```bash
# 1. volumes of orch-i-<date>-<time>- projects (implementation runs) only; run without the last pipe first to see the list
docker volume ls --filter label=com.docker.compose.project --format '{{.Name}} {{.Labels}}' \
  | grep -E 'com.docker.compose.project=orch-i-[0-9]{8}-[0-9]{4}-' | awk '{print $1}' | xargs -r docker volume rm

# 2. WARNING: removes ALL unused volumes on this machine, not only orchiestra's
docker volume prune

# 3. after a killed check: containers and networks of one task (run in its worktree; no -v)
docker compose -p orch-<run>-<task> down
```

**Limits.**

- A project script that passes its own `-p`, a service with `container_name:`, or a volume with an explicit `name:` is not
  scoped to `orch-<run>-<task>`; teardown and the cleanup commands may miss those resources.
- Volumes accumulate, and a re-run of the same task reuses them (see Cleanup).
- Indirect Docker use is not detected: the lock applies only to names in `docker-lock.checks` in a worktree with a compose file,
  and `docker-guard` does not see Docker started by `make`, a script, an alias or `sh -c`.
- Gemini and pi agents get prompt instructions only; the `docker-guard` hook is Claude Code only.
- `checks.setup` must not start containers: it runs before the lock and gets no teardown.
- The lock assumes one OS user per machine (see `docker-lock.file`).
- A silent wait counts against the parent's report timeout (see above).

### Step 3 — setup: make every worktree runnable

| key | default |
|---|---|
| `checks.setup` | detected from the lockfile, else `null` (none) |
| `worktree.link` | `[]` |

```
orch-worktree create ─▶ checks.setup (install) ─▶ worktree.link (symlinks) ─▶ agent works
                          └─ fails ─▶ asks you (setup-failed)
```

**What it does.** A new worktree is a clean checkout: everything gitignored is missing (`node_modules`, `.venv`,
`.env`). `checks.setup` runs once in every new worktree before an agent starts. `worktree.link` lists paths that are
then symlinked from your main checkout into the worktree.

| lockfile | detected `checks.setup` |
|---|---|
| `pnpm-lock.yaml` | `pnpm install --frozen-lockfile --prefer-offline` |
| `package-lock.json` | `npm ci --prefer-offline` |
| `uv.lock` | `uv sync --frozen` |
| none of these | none: set it yourself (e.g. `yarn install --frozen-lockfile`, `poetry install`) |

**When to change.**

- Add your `.env` files to `worktree.link`, otherwise tests that need them fail in every worktree.
- For dependencies use **either** `checks.setup` **or** link `node_modules`, not both. Install is slower but safe;
  a shared `node_modules` is fast, but tasks that change dependencies will affect each other.
- `worktree.link` is an array: write the full list.

**Example:**

```bash
orch-config set orchiestra.json worktree.link '[".env", ".env.local"]' --layer project
```

### Step 4 — review: which review skills run in this repo

| key | default |
|---|---|
| `review.task` | your global list (system: `[]`) |
| `review.final` | your global list (system: `[]`) |

**What it does.** Same as [global-setup step 6](global-setup.md#step-6--review-which-review-skills-run-on-the-code): skills
that review each task's diff (`task`) and the whole epic (`final`). Each step is `{skill, args?, rechecks?, tier?}`.
Installed skills: `mcptoon skills list`.

**Warning.** A project list **replaces** your global one completely. To add to it, copy the global steps into the project
list. The walkthrough offers a "global + additions" option, prefilled with your global steps.

**When to change.** The repo needs a specific review (e.g. `security-review` for an auth service), or should have none.

**Example:** your global `code-review` plus a security review per task:

```bash
orch-config set orchiestra.json review.task '[{"skill": "code-review", "args": "high"}, {"skill": "security-review"}]' --layer project
```

### Step 5 — limits and approvals

| key | default |
|---|---|
| `limits.fix-cycles-per-task` | your global value (system: `1`) |
| `limits.final-review-cycles` | your global value (system: `1`) |
| `approval.plan` / `approval.tasks` / `approval.final` | your global value (system: `true`) |

**What it does.** How many automatic fix rounds before Orchiestra asks you, and where it stops for your approval. Full
explanation: [global-setup steps 4–5](global-setup.md#step-4--limits-how-many-automatic-fix-rounds).

**When to change.** Usually **don't**: the recommendation is to keep the global value (no key in this repo). Override only
where this repo really differs, e.g. a large repo with flaky tests gets 2 fix rounds. Personal habits (skipping a gate)
belong in **local**.

**Example:** you personally skip the final gate in this repo:

```bash
orch-config set orchiestra.json approval.final false --layer local
```

### Step 6 — runtime: a different agent program for some agents

| key | default |
|---|---|
| `runtime.per-agent` | your global map (system: `{}`) |

**What it does.** Sends specific agents to another runtime (`claude-code`, `gemini`, `pi`) in this repo only. Agent ids:
`orch-config list`. Only runtimes installed on your machine are offered. This is a map, so it merges: list only the
agents that differ.

**When to change.** Rarely, and mostly as a **local** experiment.

**Example:**

```bash
orch-config set orchiestra.json runtime.per-agent '{"code-researcher": "gemini"}' --layer local
```

### Step 7 — agents: teach the agents your repo's rules

**What it does.** Each agent is a Markdown file (`agents/<id>.md`): frontmatter (tier, capabilities…) plus instructions.
A **patch** (`.orchiestra/agents/<id>.patch.md`) changes one agent for this repo:

- frontmatter keys in the patch **override** the agent's keys;
- the patch body is **appended** to the agent's instructions under `## Project-specific instructions`.

```
system agents/task-implementer.md ─┐
                                   ├─▶ effective agent ─▶ every spawn in this repo (also inside worktrees)
.orchiestra/agents/task-implementer.patch.md ─┘
```

**When to change.** The agents keep making the same repo-specific mistake: wrong package manager, editing generated
files, running the whole test suite. Most patches go on `task-implementer` and `fix-agent`.

**Example** (`.orchiestra/agents/task-implementer.patch.md`):

```markdown
---
tier: deep
---
Use pnpm, never npm. Never edit files under `generated/`; run `pnpm codegen` instead.
Before reporting done, run `pnpm test -- <changed test file>`.
```

The walkthrough creates the patch with:

```bash
"<orchiestra-repo>/scripts/project-override.sh" agents/task-implementer.md --patch
```

(add `--local` for a personal patch), then fills it, then renders the agents for Claude Code:

```bash
"<orchiestra-repo>/scripts/apply-system.sh" --project .
```

See which layers contribute to an agent:

```bash
orch-config explain agents/task-implementer.md
```

Advanced: `project-override.sh agents/<id>.md` (without `--patch`) copies the whole agent so you can rewrite it, and the same
works for `policies/*.yaml` and `workflows/*.yaml`. Those files are replaced whole, so you no longer get Orchiestra's updates
to them. Prefer patches.

---

## 7. Doing it by hand

Everything the walkthrough does is plain commands. `<orch>` is the Orchiestra repo (where you ran `install.sh`).

Initialise (preview first):

```bash
"<orch>/scripts/project-init.sh" . --dry-run
```

```bash
"<orch>/scripts/project-init.sh" .
```

Change settings. Preview first with `--dry-run`, then run without it:

```bash
orch-config set orchiestra.json checks.typecheck '"pnpm tsc --noEmit"' --layer project --dry-run
```

Or edit `.orchiestra/orchiestra.json` directly. A complete example:

```json
{
  "version": 1,
  "project": { "name": "shop", "memory-project": null },
  "checks": {
    "setup": "pnpm install --frozen-lockfile --prefer-offline",
    "lint": "pnpm lint",
    "typecheck": "pnpm tsc --noEmit",
    "test": "pnpm test",
    "build": "pnpm build"
  },
  "worktree": { "link": [".env"] },
  "limits": { "fix-cycles-per-task": 2 },
  "review": { "task": [{ "skill": "code-review", "args": "high" }] }
}
```

`orch-config set` is safer than hand-editing: it shows the diff, writes atomically and warns about keys that don't exist
(typos). Validate either way:

```bash
"<orch>/scripts/doctor.sh" --project .
```

---

## 8. After setup

See the effective settings for this repo (system + global + project + local):

```bash
orch-config get orchiestra.json
```

See exactly what the project layer changes (use `--layer local` for yours):

```bash
orch-config diff orchiestra.json --layer project
```

Undo one setting (it falls back to the layer below); replace `<key>`:

```bash
orch-config unset orchiestra.json <key> --layer project
```

Undo a patch: delete `.orchiestra/agents/<id>.patch.md`, then render again with `apply-system.sh --project .`.

Commit the project layer so your team gets it (`local/` and `runs` are gitignored):

```bash
git add .gitignore .orchiestra
```

**Next:** plan your first feature:

```
/orch-plan "<feature>"
```

---

## 9. Troubleshooting

| symptom | cause and fix |
|---|---|
| Run stops with `setup-failed` | `checks.setup` failed in a new worktree. Run the same command in your repo to see why; fix it in step 3. |
| Log says `check 'test': not configured, skipping` | That check has no command in this repo. Add it in step 2, or remove the id from global `hooks.*` if you don't want it. |
| Tests fail in worktrees but pass in your checkout | A gitignored file is missing: add it to `worktree.link` (e.g. `.env`), or fix `checks.setup`. |
| Your global review skills don't run in this repo | The project sets its own `review.task` / `review.final`, which replaces yours. Include them in the project list, or `unset` it. |
| `orch-config set` warns the key is not in the system file | Probably a typo. Compare with `orch-config get orchiestra.json`. |
| `doctor.sh` warns about stale renders | Run `apply-system.sh --project .`. Spawned agents use your patches anyway; the render is only for using the agents directly in Claude Code. |
| `project-override.sh` says `exists:` | It never overwrites a file. Edit the existing one. |
| Log has `docker lock wait timed out after N min`, exit 75 | Another Docker-using check held the lock for the whole wait. It is `flaky`, not a code failure. Raise `docker-lock.wait-min` in your user layer, or run fewer locked checks at once. |
| Log says `ui-verify: environment failure: agent-browser not found on PATH` (exit 69) | Install it: see [ui-verify](#ui-verify-browser-check-of-the-app). |
| Log says `ui-verify: environment failure: … already answers before start` (exit 69) | Another app or stack is on `health-url`. Stop it, or change `health-url`; the check refuses to verify it. |
| Log says `ui-verify: skipped` | Intended when `epic.md` has `ui-verify: off` or no key, or no steps. Set the key and steps in the plan to verify. |
| Leftover containers, networks or volumes of a task | Teardown did not run (killed check) or failed (`docker-teardown: warning`). Use the cleanup commands in [Docker-using checks](#docker-using-checks). |
| An agent's `docker stop` or `docker compose up` is refused | Intended: `docker-guard` refuses container start/stop in agent sessions. The agent should run the check through `run-project-check.sh`. Read-only Docker commands still pass. |

---

## 10. Glossary

| term | meaning |
|---|---|
| epic / task | one planned feature / one independently implementable piece of it |
| run | one execution of a workflow, with resumable state under `.orchiestra/runs/<run>` (a link into the run store) |
| worktree | a separate git checkout where one task is implemented |
| layer | system / user / project / local; higher layers override lower ones |
| project layer | `<repo>/.orchiestra/`: committed, shared with the team |
| local layer | `<repo>/.orchiestra/local/`: gitignored, only you |
| check | a repo command (lint, test…) run after a task or the epic to verify the code |
| setup | the install command run in every new worktree |
| patch | `agents/<id>.patch.md`: overrides an agent's frontmatter and adds repo-specific instructions |
| render | generated copy of an agent for Claude Code in `.claude/agents/` |
| gate | a point where the workflow waits for your decision |
