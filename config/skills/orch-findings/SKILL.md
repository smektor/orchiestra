---
name: orch-findings
description: Print the review findings of an Orchiestra run as a table (read-only). Use for "orch-findings [run]", "show review findings", "what's open in run X".
model: haiku
---
# orch-findings [run] — review findings table

Read-only. Never edit files, never run `orch-state`, never spawn agents.

## Procedure
1. **Run:** use `[run]` if given; otherwise the newest run started from this project, run from the project root: `jq -r --arg p "$PWD" 'select(."project-path" == $p) | input_filename | split("/")[-2]' .orchiestra/runs/i-*/run.json | sort | tail -1` (prints the run id; no output means no run for this checkout). If there is no run, or `.orchiestra/runs/<run>/reviews/*.md` matches nothing, say so in one line and stop.
2. **Group by review:** a review's base name is its file name without a trailing `-r<n>` (round 1 has no suffix). Read every file in each group. A finding's status comes from the highest-round file that contains its id. Re-check rounds only repeat blocker/major ids, so findings missing from later rounds keep their last-known status.
3. **Parse** each file (format: `config/templates/review-report.md`): `task` and `skill` from the frontmatter; every `### F-<n> · <severity> · <title>` heading with its `- Location:` (backticks stripped) and `- Status:` (missing → `open`). Ignore anything under `## Dropped`.
4. **Print** one markdown table, one row per finding:
   `task | skill | id | severity | title | file:line | status`
   Sort by task (`T-*` ascending, `epic` last), then severity blocker → major → minor → nit, then id.
5. Below the table, print one line: `Open: blocker=N, major=N, minor=N, nit=N`.
