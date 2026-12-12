# Global setup guide

A beginner's guide to configuring Orchiestra **once, for every repository you use it in**. It explains what each
step of the `/orch-setup` walkthrough does, when you would change it, and what a change looks like.

Per-repository settings (lint/test commands, dependency install, linked files, agent tweaks) are a separate, later
step: `/orch-project-setup`, see [project-setup.md](project-setup.md).

---

## 1. What you are configuring

Orchiestra runs a team of AI agents on your code in two workflows:

- **Planning** (`/orch-plan "<feature>"`): agents research the repo, propose a plan, and split it into an **epic** made of
  **tasks**. You approve the plan and the tasks.
- **Implementation** (`/orch-implement <epic>`): each task is coded by an agent in its own **worktree** (a separate
  checkout of your repo), then checked (lint, tests…), reviewed, and fixed if needed. At the end the whole epic is
  reviewed once more and you approve it. The result lands on a branch `orch/<run>`; you merge it yourself.

Most of how this behaves is set in one JSON file, `orchiestra.json`. The **global** settings are your personal
defaults for that file. They live in your **user layer**:

```
~/.config/orchiestra-user/orchiestra.json        (or $ORCH_USER_HOME/orchiestra.json)
```

You never have to edit it by hand: `/orch-setup` explains each setting, shows the change and writes it only when you
confirm.

---

## 2. Before you start

**Prerequisites:** `bash`, `jq`, `git`, `hc` (herdr core: Orchiestra runs every agent in a herdr terminal) and Claude
Code. `mcptoon` is optional; it registers Orchiestra's skills with your agents. The `basic-memory` CLI is optional
too: without it on PATH, agents neither read nor write Basic Memory. With it, agents use the Basic Memory project a repo
names explicitly in `project.memory-project`; repos without one skip memory.

**Install** from the Orchiestra repo. First see everything it would do, without changing anything:

```bash
scripts/install.sh --dry-run
```

Then install for real (it asks once, installs, and runs doctor):

```bash
scripts/install.sh
```

It checks the prerequisites, detects which agent runtimes you have (`claude`, `gemini`, `pi`), links the system config
to `~/.config/orchiestra`, puts the `orch-*` commands in `~/.local/bin` and installs the skills.

**Check it worked.** The commands must be on your PATH; this should print `~/.local/bin/orch-config`
(if it prints nothing, add `~/.local/bin` to PATH):

```bash
command -v orch-config
```

The system config must be a symlink to `<orchiestra-repo>/config`:

```bash
ls -l ~/.config/orchiestra
```

Validate config, tools, agents and skills; look at the last line and any `FAIL` lines:

```bash
scripts/doctor.sh
```

If `orch-config` is not found, `/orch-setup` stops and tells you to run `install.sh` first.

---

## 3. How settings are layered

Settings come from up to four places. Each one overrides the one to its left:

```
 system ─────────▶ user ─────────────▶ project ─────────▶ local      (right wins)
 ~/.config/       ~/.config/           <repo>/.orchiestra  <repo>/.orchiestra/local
 orchiestra       orchiestra-user      committed, team     gitignored, only you
 (repo config/)   ▲ /orch-setup EDITS THIS ONE
```

- **system**: the defaults shipped in the Orchiestra repo (`config/orchiestra.json`). Don't edit it; it is
  overwritten when you update Orchiestra.
- **user**: your global defaults, the subject of this guide.
- **project / local**: per-repo overrides, written by `/orch-project-setup`.

Three merge rules matter:

1. **Objects merge key by key.** If your user layer only sets `limits.fix-cycles-per-task`, every other key still comes
   from the system layer.
2. **Arrays are replaced whole.** If the system says `"post-task": ["lint","typecheck","test"]` and you set
   `["lint","test"]`, the result is `["lint","test"]`; nothing is appended. Always write the full list. An override of
   `hooks.post-epic` or `docker-lock.checks` that leaves out the optional `ui-verify` drops it too.
3. **`null` deletes, `unset` falls back.** `orch-config set … null` writes a `null`: the key disappears from the result
   whatever lower layers say. `orch-config unset …` removes the key from your layer: the value goes back to the layer
   below.

Worked example:

| layer | `limits.fix-cycles-per-task` |
|---|---|
| system | `1` |
| user (you ran `set … 2`) | `2` |
| project (not set) | — |
| **effective in every repo** | **`2`** |
| …after `orch-config unset orchiestra.json limits.fix-cycles-per-task --layer user` | back to `1` |

---

## 4. Running the walkthrough

Inside Claude Code (any directory), run all 9 steps in order:

```
/orch-setup
```

Or only one step: `runtime`, `routing`, `context`, `limits`, `approval`, `review`, `hooks`, `worktree` or `herdr`.
For example:

```
/orch-setup review
```

Or read-only mode, which explains every step and shows the current values, but asks nothing and writes nothing:

```
/orch-setup --show
```

It first runs `doctor.sh` and shows the layer diagram above. Then every step has the same shape:

```
## Step 4/9 — limits
<small diagram: where the setting acts in the workflow>
What it does: <plain explanation>
| key                        | system default | current effective | proposed |
| limits.fix-cycles-per-task | 1              | 1                 | 1        |
Recommendation: 1 — the system default; nothing in your setup argues for more.
```

and you answer one of:

- **Keep current**: nothing changes.
- **Recommended (…)**: take the proposed value (usually the system default, unless the skill detected a reason not to,
  e.g. a runtime that is not installed).
- **Custom value**: type your own (JSON for maps and lists).
- **Skip the rest**: jump to the end.

A change is only **previewed** (`orch-config set … --dry-run` prints a diff) and added to a change list. Picking the
system default for a key you had overridden is recorded as an `unset`.

At the end you get a summary table (`key | before | after | set/unset`) and one combined diff, then **Apply all** or
**Cancel**. Nothing is written before **Apply all**. After writing, it runs `doctor.sh` again and tells you how to undo.

`/orch-setup` only ever writes your user layer. It never touches a repo's `.orchiestra/`, the Orchiestra repo's
`config/`, or `~/.claude/settings.json`, and never starts a workflow.

---

## 5. The nine steps

Each step below lists the keys, defaults, when to change them, and an example. Every example is the exact command the
walkthrough runs on **Apply all**; you can run it yourself too. `ORCH_PROJECT=/` makes sure no project layer is involved.

### Step 1 — runtime: which agent program runs each agent

| key | default |
|---|---|
| `runtime.default` | `"claude-code"` |
| `runtime.per-agent` | `{}` |

```
orch-spawn <agent> ─▶ runtime.per-agent[<agent>] ?? runtime.default ─▶ claude / gemini / pi session
```

**What it does.** A *runtime* is the CLI that hosts an agent session. Orchiestra ships adapters for `claude-code`,
`gemini` and `pi` (`config/runtimes/*.json`). `runtime.default` is used for every agent; `runtime.per-agent` sends
specific agents to another runtime. Agent ids are listed by `orch-config list` (e.g. `code-researcher`,
`task-implementer`, `skill-reviewer`).

**When to change.** Keep `claude-code` unless you want a particular agent on another runtime, or `claude` is not
installed. The walkthrough only offers runtimes whose binary it finds on your machine.

**Example:** let the researcher run on Gemini:

```bash
ORCH_PROJECT=/ orch-config set orchiestra.json runtime.per-agent '{"code-researcher": "gemini"}' --layer user
```
```json
"runtime": { "default": "claude-code", "per-agent": { "code-researcher": "gemini" } }
```

### Step 2 — routing.judgement: who picks the model size

| key | default |
|---|---|
| `routing.judgement` | `"off"` |

**What it does.** Every agent spawn gets a **tier**, which each runtime maps to a concrete model:

- `fast`: simple, untangled work in a few files (tests, small edits, lookups, short reviews).
- `standard`: the normal case, one well-scoped feature or bugfix.
- `deep`: rare; big, tangled or hard-to-undo work, solution design, epic-wide review.

The setting decides how the tier is chosen:

```
off:  your --tier  >  tier in the task file  >  tier in the agent definition  >  standard
on :  your --tier  >  orchestrator judges each spawn from policies/routing.yaml (logs why)
```

With `off`, the tier is decided once at planning time (the task designer writes it into each task). With `on`, the
orchestrator looks at the actual situation before every spawn, e.g. it can pick `deep` for a fix that already
failed once. In both modes a retry may go one tier up, and an explicit `--tier` from you always wins.

**When to change.** Turn it `on` if you want per-spawn decisions and don't mind slightly more orchestrator work; keep
`off` for predictable, plan-time tiers.

**Example:**

```bash
ORCH_PROJECT=/ orch-config set orchiestra.json routing.judgement '"on"' --layer user
```

### Step 3 — context: when an agent hands off

| key | default |
|---|---|
| `context.handoff-at-tokens` | `120000` |
| `context.max-handoffs` | `2` |
| `context.per-agent` | `{}` |

```
agent works ─▶ session reaches limit ─▶ writes handoff note ─▶ parent respawns it fresh (1st, 2nd)
                                                            └─▶ 3rd handoff: run stops (blocked)
```

**What it does.** Long sessions get worse as they fill up. Instead of letting the CLI compact, Orchiestra makes an
agent **hand off**: when its session reaches the token limit, a hook tells it to write a short handoff note and stop;
its parent starts a fresh copy of the same agent with that note. The limit for an agent is `context.per-agent.<id>`, else
`handoff-at-tokens`, else 120000. After `max-handoffs` handoffs in one chain, the next one stops the run as
`context-exhausted`, so a task that never converges does not loop forever.

**When to change.** Raise the limit for agents that legitimately read a lot (e.g. the implementer on a big codebase) if
your model has a large context window; raise `max-handoffs` if runs get blocked on long tasks. Lower the limit
if you see quality drop late in sessions.

**Example:**

```bash
ORCH_PROJECT=/ orch-config set orchiestra.json context.per-agent '{"task-implementer": 150000}' --layer user
```

### Step 4 — limits: how many automatic fix rounds

| key | default |
|---|---|
| `limits.fix-cycles-per-task` | `1` |
| `limits.final-review-cycles` | `1` |

```
implement ─▶ checks ─▶ review ─▶ triage ──pass──▶ merge
                                   └─fail, fix-cycles < fix-limit─▶ fix-agent ─┐
                                               ▲───────────────────────────────┘
                                   └─fail, limit reached─▶ ask you
```

**What it does.** When a task's checks fail, a fix agent gets up to `fix-cycles-per-task` attempts before Orchiestra
stops and asks you. `final-review-cycles` is the same for the epic as a whole, after all tasks are merged. When it asks,
one option is `extra-fix`, which allows exactly one more round for that task.

**When to change.** Raise it (e.g. 2) for fewer interruptions on flaky or large tasks; keep 1 if you want to look at
every failure that a single fix didn't solve.

**Example:**

```bash
ORCH_PROJECT=/ orch-config set orchiestra.json limits.fix-cycles-per-task 2 --layer user
```

### Step 5 — approval gates: where you must say yes

| key | default | gate |
|---|---|---|
| `approval.plan` | `true` | after planning: approve the plan (summary, risks, open questions) |
| `approval.tasks` | `true` | approve the epic and its task files before they are final |
| `approval.final` | `true` | after implementation: approve the finished epic before it is integrated into `orch/<run>` |

```
plan ─▶ [approve plan] ─▶ design tasks ─▶ [approve tasks]        implement … ─▶ final review ─▶ [approve final]
```

**What it does.** Each `true` is a stop where the agent waits for you. `false` skips that stop.
Escalations (failures, blocked agents) still ask you, whatever these say.

**When to change.** Keep all `true` while you learn the tool. Set one to `false` only for unattended runs you trust,
e.g. skipping the task gate when you always accept the plan's split anyway. You still merge `orch/<run>` yourself.

**Example:**

```bash
ORCH_PROJECT=/ orch-config set orchiestra.json approval.tasks false --layer user
```

### Step 6 — review: which review skills run on the code

| key | default |
|---|---|
| `review.task` | `[]` |
| `review.final` | `[]` |

```
task-implementer ─▶ post-task checks ─▶ [review.task skills] ─▶ triage
all tasks merged ─▶ built-in final-reviewer ─▶ [review.final skills] ─▶ post-epic checks ─▶ final gate
```

**What it does.** Besides the built-in final reviewer, you can run any installed **skill** (see `mcptoon skills list`,
e.g. `code-review`, `ponytail-review`, `security-review`) as a review step. `review.task` runs after each task;
`review.final` runs once on the whole epic diff. Each step is an object:

| field | meaning |
|---|---|
| `skill` | required, the skill name |
| `args` | optional string passed to the skill (e.g. an effort level) |
| `rechecks` | optional, default `0` = review once, fix once. `n` = up to `n` more rounds that re-check the previous blocker/major findings |
| `tier` | optional `fast` / `standard` / `deep`; otherwise the routing rules decide |

Blocker and major findings are fixed by a fix agent; the step passes or fails on them.

**When to change.** `[]` means no skill review (only checks and the final reviewer). Add one cheap step per task and a
deeper one at the end. Remember **arrays replace**: write the full list, and a project that sets its own `review.task`
replaces yours completely.

**Example:**

```bash
ORCH_PROJECT=/ orch-config set orchiestra.json review '{
  "task":  [{"skill": "code-review", "args": "high"}],
  "final": [{"skill": "ponytail-review", "rechecks": 1, "tier": "deep"}]
}' --layer user
```

### Step 7 — hooks: which checks run, and when

| key | default |
|---|---|
| `hooks.post-task` | `["lint", "typecheck", "test"]` |
| `hooks.post-epic` | `["build", "test-epic", "ui-verify"]` |

```
task done   ─▶ post-task:  lint ▸ typecheck ▸ test       (in the task's worktree)
epic merged ─▶ post-epic:  build ▸ test-epic ▸ ui-verify (in the final worktree)
                              │
                              └─ runs checks.<id> from the PROJECT config, e.g. "pnpm lint"
```

**What it does.** These lists name *which* checks run at each event, in order. Valid ids are the ones in
`config/hooks/hooks.json`: `lint`, `typecheck`, `test` (post-task) and `build`, `test-epic`, `ui-verify` (post-epic). The actual
commands are set per repository (`checks.lint = "pnpm lint"` etc., by `/orch-project-setup`). A check a repo has no
command for is skipped, not failed; `test-epic` falls back to the repo's `test` command. `ui-verify` is optional: it is
skipped unless `checks.ui-verify` is set, see [project-setup, ui-verify](project-setup.md#ui-verify-browser-check-of-the-app).

**When to change.** Remove a slow check you don't want after every task (e.g. drop `test` from `post-task` and rely on
`post-epic`). Ids not in `hooks.json` are rejected.

**Example:** only lint and typecheck per task:

```bash
ORCH_PROJECT=/ orch-config set orchiestra.json hooks.post-task '["lint", "typecheck"]' --layer user
```

**Docker lock.** `docker-lock.wait-min` and `docker-lock.file` apply to every project on this machine, so set them in the user
layer (`--layer user`). The lock serializes Docker-using checks; the default wait is 30 min. Raise it if your checks queue
behind long runs, for example:

```bash
ORCH_PROJECT=/ orch-config set orchiestra.json docker-lock.wait-min 60 --layer user
```

Keep `docker-lock.file` at its default unless you have a reason to move it. Exit 75, teardown and cleanup are in
[project-setup, Docker-using checks](project-setup.md#docker-using-checks).

### Step 8 — worktree.dir: where task checkouts live

| key | default |
|---|---|
| `worktree.dir` | `"${XDG_CACHE_HOME:-~/.cache}/orchiestra/worktrees"` |

**What it does.** Each task is implemented in its own git worktree, outside your repo so it never clutters it:

```
<worktree.dir>/<project-name>/<run>/T-001
                                   /T-002
                                   /_integration
                                   /final
```

`~`, `$HOME` and `${XDG_CACHE_HOME:-~/.cache}` are expanded.

**When to change.** Move it to a bigger or faster disk if your repos are large (each worktree is a full checkout, plus
installed dependencies). `worktree.link` (files symlinked into worktrees, such as `.env`) is per-repo and not part of
this step.

**Example:**

```bash
ORCH_PROJECT=/ orch-config set orchiestra.json worktree.dir '"/mnt/fast/orch-worktrees"' --layer user
```

### Step 9 — herdr: terminal labels

| key | default |
|---|---|
| `herdr.enabled` | `true` |
| `herdr.label-prefix` | `"orch"` |

**What it does.** Every agent runs as a herdr terminal tagged with labels such as `orch.run=i-20261126-1810-auth`,
`orch.role=task-implementer`, `orch.task=T-002`, so you can find, watch and stop the sessions of a run (see
[herdr.md](herdr.md)).

**Note.** In the current scripts herdr is always used and the label prefix is always `orch`; these two keys are not
read yet. Keep the defaults.

---

## 6. After setup

See the effective global settings (system defaults + yours):

```bash
ORCH_PROJECT=/ orch-config get orchiestra.json
```

See exactly what your layer changes:

```bash
ORCH_PROJECT=/ orch-config diff orchiestra.json --layer user
```

See your file itself:

```bash
cat ~/.config/orchiestra-user/orchiestra.json
```

Undo one setting (it falls back to the default); replace `<key>`, e.g. `limits.fix-cycles-per-task`:

```bash
ORCH_PROJECT=/ orch-config unset orchiestra.json <key> --layer user
```

Validate everything:

```bash
scripts/doctor.sh
```

You can also edit `~/.config/orchiestra-user/orchiestra.json` by hand; `orch-config set` is safer because it shows
the diff, writes atomically and warns about keys that don't exist in the system file (typos). Re-run `/orch-setup`
(or `/orch-setup <step>`) whenever you want to change something.

**Next:** in each repository, run `/orch-project-setup` (creates `.orchiestra/`, detects lint/test commands and the
dependency install; see [project-setup.md](project-setup.md)), then `/orch-plan "<feature>"`.

---

## 7. Glossary

| term | meaning |
|---|---|
| epic | one feature, as planned: a goal, acceptance criteria and a list of tasks |
| task | one independently implementable piece of an epic (`T-001.md`) |
| run | one execution of a workflow, with resumable state under `.orchiestra/runs/<run>` (a link into the [run store](project-setup.md#the-run-store)) |
| worktree | a separate git checkout where one task is implemented, so tasks don't collide |
| layer | one of system / user / project / local; higher layers override lower ones |
| runtime | the agent CLI hosting a session (`claude-code`, `gemini`, `pi`) |
| tier | model size class: `fast`, `standard`, `deep` |
| handoff | an agent hitting its context limit writes a note and is replaced by a fresh copy |
| gate | a point where the workflow waits for your decision |
| hook / check | a hook id (e.g. `lint`) runs the repo's check command of the same name |
| skill review | a review step that runs an installed skill on the diff |
