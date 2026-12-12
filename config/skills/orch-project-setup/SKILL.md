---
name: orch-project-setup
description: Guided, fully explained terminal walkthrough of one repository's Orchiestra settings (.orchiestra/ project layer or .orchiestra/local/) — init if missing, then checks, worktree setup, review, limits, runtimes and agent patches, each explained, previewed and confirmed before anything is written. Use for "orch-project-setup", "set up orchiestra for this repo", "orch-project-setup <section>" or "orch-project-setup --show" (read-only).
model: sonnet
---
# orch-project-setup — per-repository settings walkthrough

Per-project counterpart of `orch-setup`. You write **only** inside `$ROOT/.orchiestra/` (or `$ROOT/.orchiestra/local/`):
JSON only through `orch-config … --layer $L --project "$ROOT"`, agent patches only through `project-override.sh` and the file it creates.
Explanations come from the system file's `"$comment"` and `docs/config-reference.md` §2–3. Quote or paraphrase them, and never invent behaviour.

## Modes
- `orch-project-setup` — Step 0, then Steps 1–7, then Finish. `orch-project-setup <section>` — only that step (`name`, `checks`, `setup`,
  `review`, `limits`, `runtime`, `agents`), then Finish.
- `orch-project-setup --show` — Step 0 (without init and without the layer question) + every step's diagram, explanation and table; no
  questions, no check runs, no dry-runs, no writes.

## Step 0 — preflight
1. Installed? `command -v orch-config` succeeds **and** `~/.config/orchiestra` is a symlink; else tell the user to run
   `<orchiestra-repo>/scripts/install.sh` and **stop**. `REPO="$(dirname "$(readlink -f "$(command -v orch-config)")")/.."`
   (`project-init.sh`, `project-override.sh`, `apply-system.sh` and `doctor.sh` are not on PATH: call them as `"$REPO/scripts/<name>"`).
2. `ROOT="$(git rev-parse --show-toplevel)"`. Not a git repo → say so and **stop**.
3. **No `$ROOT/.orchiestra/`** → run `"$REPO/scripts/project-init.sh" "$ROOT" --dry-run`. Explain the output: the suggested project name
   (the repo name: git origin remote, else main worktree folder), each detected check and its command, `setup` (from the lockfile;
   missing = none detected), and that it adds `.orchiestra/local/` and `.orchiestra/runs` to `.gitignore`. In `--show` mode stop here.
   Otherwise explain the project name: it is required, it names the run-store folder, and checkouts with the same name share run history.
   Then AskUserQuestion (header `init`): **Initialise as <repo name>** / **Initialise with another name** (ask for it; non-empty, no `/`,
   not `.` or `..`) / **Cancel**. On Initialise, run `"$REPO/scripts/project-init.sh" "$ROOT" --name "<name>"` and show the output.
   **Existing `.orchiestra/`** → review/update mode: show `$ROOT/.orchiestra/orchiestra.json` and, if present, `local/orchiestra.json`,
   and list `agents/*.patch.md`.
4. Load once and keep:
   - defaults: `ORCH_USER_HOME=/nonexistent ORCH_PROJECT=/ orch-config get orchiestra.json`
   - global (system ← user): `ORCH_PROJECT=/ orch-config get orchiestra.json`
   - effective: `orch-config get orchiestra.json --project "$ROOT"`
   - explanations: `jq '."$comment"' "$(ORCH_USER_HOME=/nonexistent ORCH_PROJECT=/ orch-config path orchiestra.json)"`
5. Ask **once** which layer to write (AskUserQuestion, header `layer`): **Project (.orchiestra/, committed, shared with the team)** /
   **Local (.orchiestra/local/, gitignored, personal)**. Store it as `$L` (`project`|`local`) and show:
```
 system ─────────▶ user ─────────────▶ project ──────────────▶ local          (right wins)
 ~/.config/       ~/.config/           <root>/.orchiestra       <root>/.orchiestra/local
 orchiestra       orchiestra-user      committed, team          gitignored, only you
                                       ▲ EDITING HERE (if $L=project)   ▲ (if $L=local)
 JSON keys deep-merge; arrays are replaced whole; null deletes a key.
```

## Fixed step format (use it verbatim for every step)
```
## Step n/7 — <name>
<3–5 line ASCII diagram: where this setting acts in the planning/implementation flow>
What it does: <2–4 plain sentences from $comment / docs>
| key | system default | global (user) | current effective | proposed |
Recommendation: <value> — <one-line why>
```
Then AskUserQuestion (header = section name) with options: **Keep current** / **Recommended (<value>)** /
**Custom value** / **Skip the rest**. Custom → ask for the value (validate the type; JSON for maps and arrays).
For any change, run `orch-config set orchiestra.json <key> '<json>' --layer $L --project "$ROOT" --dry-run`, show the diff,
and add `{layer, key, old, new}` to the **change list** (nothing is written yet). Choosing the global value when layer `$L` has the
key → record `unset` (preview it with `orch-config unset … --dry-run`).
Recommendation rule: the detected value for project facts (name, checks, setup). Otherwise the **global** value. Propose an
override only when a detected fact argues for one, and say which fact.

## Steps
| n | name | keys | source / detection |
|---|---|---|---|
| 1 | name | `project.name`, `project.memory-project` | Ask the user for the project name, suggesting the repo name (git origin remote, else main worktree folder); if one is already set, recommend keeping it. It is required to start a run, names the run-store folder, and checkouts with the same name share run history. Non-empty, no `/`, not `.` or `..`. memory-project = the Basic Memory project agents read and write; must be set explicitly (offer the `--layer local` layer). AskUserQuestion with the existing projects from `basic-memory tool project list --json` (`.projects[].name`) as options, plus **Create new** (name prefilled with `project.name`; after confirming, run `basic-memory tool project create --name <n> --path ~/basic-memory-<n>`), plus **None** (`false` = opt out); CLI missing → explain and offer None. (A configured project that is missing is also created by the memory-update step.) Default `null` = no memory, memory-update step skipped, and runs end with a hint to set it. |
| 2 | checks | `checks.lint`, `.typecheck`, `.test`, `.build`, `.test-epic` | `$comment.checks` + config-reference: they run in the task worktree (post-task) or the final worktree (post-epic). Which ids fire is decided by the global `hooks.*`. An unset check is skipped (exit 0). `test-epic` falls back to `checks.test`. For **each** proposed command: AskUserQuestion **Run once now** / **Skip run**. On yes: `cd "$ROOT" && time (<cmd>)` (timeout 10 min), then show PASS/FAIL, the seconds and, on fail, the last ~15 lines. A failing command can still be kept; note it. Never run a command without a yes. |
| 2 | checks: ui-verify | `checks.ui-verify`, `ui-verify.base-url`, `.health-url`, `.start.compose-service`, `.start.command`, `.health-timeout-s`, `.credentials` | `$comment."ui-verify"`: optional browser check of the running app, once, after the epic. Web UI detected = the init dry-run (`"$REPO/scripts/project-init.sh" "$ROOT" --dry-run`) prints an `optional ui-verify:` line. Recommendation: **None**. Follow "Step 2: ui-verify" below. |
| 3 | setup | `checks.setup`, `worktree.link` | `$comment."checks.setup"` + `$comment.worktree`: a fresh worktree has no gitignored files (no `node_modules`, `.venv`, `.env`). setup runs in every new worktree; a failure → ask-user `setup-failed`. Use **either** setup (an install from the lockfile) **or** link `node_modules`. Link `.env*` files that exist in `$ROOT` (`ls -a "$ROOT" \| grep '^\.env'`). link is a full array. Offer to run setup once now, as for checks. |
| 4 | review | `review.task`, `review.final` | `$comment.review`. **Warn: a project list REPLACES the global one** (no merging). Show the global list. Options include "global + additions" (prefilled with the global steps). Candidates: `mcptoon skills list`. Step shape `{skill, args?, rechecks?, tier?}` as in orch-setup step 6. Build the full array. |
| 5 | limits | `limits.fix-cycles-per-task`, `limits.final-review-cycles`, `approval.plan`, `approval.tasks`, `approval.final` | config-reference §2. The table's global column is what applies with no override. Recommend **Keep** (no key), and override only where the user wants this repo to differ. A value equal to global → no override (`unset` if the layer has it). |
| 6 | runtime | `runtime.per-agent` | `$comment."runtime.per-agent"`. Agent ids: `orch-config list --project "$ROOT"`. Offer only runtimes whose binary is found (`$SYS/runtimes/*.json`, `command -v $(jq -r .detect f)`). Map merge: list only the agents that differ. |
| 7 | agents | `agents/<id>.patch.md` | `orch-config list --project "$ROOT"`, then AskUserQuestion (multiSelect) for the agents to tweak. For each: show `orch-config get agents/<id>.md --project "$ROOT" \| sed -n '1,/^---$/p;q'` (frontmatter). Explain that patch frontmatter keys override and the body is appended as "Project-specific instructions". Help draft the body (repo conventions: package manager, forbidden paths, test command; example in config-reference §3). If a patch exists, show it and offer an edit. Add the patch to the change list as a file. |

### Step 2: ui-verify
Ask after the other checks, when a web UI is detected or `checks.ui-verify` is already set; otherwise skip silently. Use the
fixed step format, but with these options (AskUserQuestion, header `ui-verify`): **None** (recommended) / **agent-browser**,
plus **Keep current** if already set. **None** while set → record `checks.ui-verify` = `null` in layer `$L`.
"Run once now" does not apply: the check runs once after the epic and skips at other times.

On **agent-browser**:
1. `command -v agent-browser` fails → warn that it is missing and print the install command, without running it:
   `npm install -g agent-browser && agent-browser install` (on Linux `agent-browser install --with-deps` for the system
   libraries; it needs root). Carry on with the questions.
2. Ask for:
   - **base URL**: the app the UI steps run against, e.g. `http://127.0.0.1:5173`;
   - **health URL**: polled until the app is up;
   - **start method**, exactly one: a **compose service** or a **command**. If the other key is set in the effective config,
     record it as `null`. The browser runs on the host, so a compose service must publish its web port to the host (`ports:`);
   - **credentials** (optional): user and password of a UI login. Say first that what is typed here stays in the session
     transcript, so use a test account.
3. `ui-verify.health-timeout-s` stays at its default (120) unless the user asks for another value.
4. Record these in the change list (each `--dry-run` first, as for any change):
   ```
   orch-config set orchiestra.json checks.ui-verify '"~/.config/orchiestra/hooks/scripts/ui-verify.sh"' --layer $L --project "$ROOT"
   orch-config set orchiestra.json ui-verify.base-url '"<url>"' --layer $L --project "$ROOT"
   orch-config set orchiestra.json ui-verify.health-url '"<url>"' --layer $L --project "$ROOT"
   orch-config set orchiestra.json ui-verify.start.compose-service '"<service>"' --layer $L --project "$ROOT"   # either this
   orch-config set orchiestra.json ui-verify.start.command '"<command>"' --layer $L --project "$ROOT"           # or this
   ```
5. Credentials are one value, always in the local layer, even when `$L` is `project`; `set` prints values, so discard its output:
   ```
   orch-config set orchiestra.json ui-verify.credentials '<{"user": …, "password": …}>' --layer local --project "$ROOT" >/dev/null
   ```
   No `--dry-run` and not in the temp preview of Finish step 3; the change list shows `local | ui-verify.credentials | *** | set`.
   Build the JSON with `jq -cn --arg` so it is valid (an invalid value is printed in the error message). At apply time, first
   require `git -C "$ROOT" check-ignore -q .orchiestra/local/orchiestra.json`; if it fails, run `"$REPO/scripts/project-init.sh"
   "$ROOT"` and check again; still failing (e.g. the file is tracked) → do not write the credentials and say why.

**Masking.** Stored credentials show up in any output of effective or local settings, also as diff context of other keys.
Pipe every `orch-config get|set|unset|diff` on `orchiestra.json`, and every display of `local/orchiestra.json` (Step 0, the
tables, previews, Finish), through:
```
sed -E 's/("(user|password)": *)"([^"\\]|\\.)*"/\1"***"/g'
```

Example diagrams (adapt per step, keep them small):
```
checks:  task-implementer ─▶ post-task hooks: lint ▸ typecheck ▸ test ─▶ review ─▶ triage
         all merged ─▶ final worktree ─▶ post-epic: build ▸ test-epic ─▶ final gate
setup:   orch-worktree create ─▶ checks.setup (install) ─▶ worktree.link (symlinks) ─▶ agent works
                                  └─ fails ─▶ ask-user setup-failed
```

## Finish
1. Empty change list → say "no changes" and go to step 6.
2. Summary table: `| layer | key / file | before | after | action (set/unset/patch) |`.
3. Combined preview without touching the real layer: `t=$(mktemp -d); mkdir -p "$t/.orchiestra/local"`; copy
   `$ROOT/.orchiestra/orchiestra.json` and `local/orchiestra.json` into it if they exist; apply every JSON change with
   `--project "$t"`; show `orch-config diff orchiestra.json --layer $L --project "$t"`; `rm -rf "$t"`. Print each patch body in full.
4. One AskUserQuestion: **Apply all** / **Cancel**. Cancel → nothing is written.
5. Apply the same `orch-config set|unset … --layer $L --project "$ROOT"` commands. For a new patch:
   `cd "$ROOT" && ORCH_PROJECT="$ROOT" "$REPO/scripts/project-override.sh" agents/<id>.md --patch` (+ `--local` if `$L=local`),
   then overwrite the created skeleton with the drafted patch. For an existing patch, edit it in place. Show
   `orch-config diff orchiestra.json --layer $L --project "$ROOT"`.
6. If any patch changed → `"$REPO/scripts/apply-system.sh" --project "$ROOT"` (renders into `$ROOT/.claude/agents/`; say so). Always → `"$REPO/scripts/doctor.sh" --project "$ROOT"`;
   report its last line and any FAIL lines. In update mode, if the `name` step ran (also when kept), first run
   `"$REPO/scripts/project-init.sh" "$ROOT"` (keeps the existing config; allows the run store in `.claude/settings.local.json`,
   which upgraded repos and fresh clones lack) and show its output.
7. Next steps: for the project layer, review and commit `.orchiestra/` yourself (the skill never commits). Then
   `/orch-plan "<feature>"`. Undo: `orch-config unset orchiestra.json <key> --layer $L --project "$ROOT"`, or delete the patch file.

- **Settings version stamp.** Not in `--show` mode. When doctor warned `project settings vN < vM: <section> …` (a
  change in `config/changes.json` that needs a decision) and the user went through those sections, run
  `orch-config set orchiestra.json version <M> --layer project --project "$ROOT"` at the end, even if nothing else changed. That
  clears the warning.

## Never
- Write anything before the final confirmation (only project-init, after its own Initialise answer), or in `--show` mode.
- Run a check or setup command without an explicit yes for that command.
- Print a `ui-verify.credentials` value (show `***`), write it with any layer other than `--layer local`, or put it in a
  committed file. Install `agent-browser` or anything else for the user.
- Edit source code, commit, push, or write outside `$ROOT/.orchiestra/` (exceptions: project-init's `.gitignore` lines and `.claude/settings.local.json` run-store entry, and the
  `$ROOT/.claude/agents/orch-*.md` renders that `apply-system.sh --project` writes).
- Use `--layer user`, edit the repo's `config/`, or edit `~/.claude/settings.json`. Run `orch-plan`, `orch-implement` or `orch-spawn`.
- Invent what a setting does; if the docs don't say, say so.
