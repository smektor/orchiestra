# REPORT-D — scripts, runtimes, hooks, skills

## Files created
- config/runtimes/{claude-code,gemini,pi}.json
- config/hooks/hooks.json; config/hooks/scripts/{run-project-check,herdr-label-session,log-event}.sh
- config/skills/{orch-plan,orch-implement}/SKILL.md
- scripts/{lib.sh,orch-config,orch-state,orch-spawn,render-agents.sh,apply-system.sh,project-init.sh,project-override.sh,doctor.sh}

## Tested (temp dirs under /tmp and scratchpad; apply-system.sh only with --dry-run)
orch-config get/explain (json deep-merge incl. null deletion, agent patch merge), orch-state new/event/set/resume,
orch-spawn --dry-run, render-agents (write/--check/--dry-run to temp out dirs), apply-system --dry-run (+ managed-settings jq merge is
idempotent, preserves user hooks), project-init, project-override, run-project-check, doctor.
doctor on the real tree currently fails only because `config/reviewers/*` and some `orchiestra.json` refs from other slices were not yet present
(review-orchestrator delegates-to / review.* reviewers) — re-run once slices merge.

## Decisions
- `ORCH_*` env: orch-spawn wraps the runtime command in `env ORCH_RUN/STAGE/ROLE/WORKFLOW/MODEL/TIER/EPIC/TASK/PROJECT_NAME/PROJECT=…` so runtime hooks
  (herdr-label-session, log-event) work; `hc run --label` already sets labels at launch.
- Prompt file for `{prompt_file}` = effective agent body (patches applied), written to `<run>/prompts/<agent>.md` at spawn time.
- Claude agent files: frontmatter `name, description, model, tools`; generated comment placed right after frontmatter (frontmatter must be first).
- Herdr templates: `command` = runtime command with model filled and the `--…{prompt_file}` flag removed (template body is the instructions); only for system layer.
- Agents pinned to another runtime via `runtime.per-agent` are skipped when rendering for a runtime.
- Orch-spawn tier: explicit `--tier` > agent frontmatter default (the orchestrator applies policies/routing.yaml itself and passes `--tier`).
- Writes outside the repo need `--yes` (or interactive y); render-agents writes under /tmp don't prompt.
- Skill description is read from SKILL.md frontmatter for `mcptoon skills add --desc`.
- project-init also gitignores `.orchiestra/runs/` (state is local) besides `local/`.
- Hook scripts locate `scripts/` via `readlink -f` so they work through the ~/.config/orchiestra symlink.

## Contract issues
- §9 requires `"_orchiestra": true` in Claude settings hook groups; Claude Code's settings schema may reject/ignore unknown keys — unverified; if it warns, switch the marker to a command-path match (`…/.config/orchiestra/hooks/`).
- §4 doesn't say how ORCH_* env reaches spawned sessions; resolved with `env` prefix (above).
- §5 lacks per-runtime `prompt-mode`; I added optional `prompt-mode`, `settings-file`, `_note` keys (ignored by consumers that don't know them).
- §10 events `--stage` defaults to the current state stage.
- `$ORCH_PROJECT` is used as a project *directory* override by the scripts (not the project name; that is ORCH_PROJECT_NAME).

## Open questions
- `gemini` and `pi` are not installed here: their `command`/flags/model ids are unverified best guesses (flagged in `_note`).
- `mcptoon` binary not on PATH in this shell: skill registration only dry-run tested; real `mcptoon skills add` flags follow the brief.
- npm/pnpm absent here, so run-project-check was only verified to propagate exit codes (127).
