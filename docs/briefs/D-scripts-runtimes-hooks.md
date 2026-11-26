# Slice D — Scripts, runtimes, hooks, skills (owner: scripts/, config/runtimes/, config/hooks/, config/skills/)
Bash only, deps: jq, hc. Per architecture §1, §4, §5, §9, §10, §11, §12.
- config/runtimes/claude-code.json, gemini.json, pi.json (check `gemini --help`, `pi --help`, `claude --help` for correct flags — read-only).
- scripts/orch-config: path|get|explain <relpath> with the layer resolution of §1 (system dir = $ORCH_HOME or ~/.config/orchiestra, falls back to this repo's config/; project = nearest ancestor with .orchiestra/). Includes agent .patch.md merging.
- scripts/render-agents.sh: render effective agents+reviewers for a runtime into its agent-dir (system or --project), name orch-<id>, model from tier, tools from capabilities, generated header. Also render herdr templates to ~/.config/herdr-core/templates/orch-<id>.md (check `~/.local/bin/herdr-core --skill` and `hc templates --help` for the template format: frontmatter name, description, command).
- scripts/orch-spawn per §4 (with --dry-run printing the exact hc command).
- scripts/orch-state: new|show|event|set|resume per §10 (jq-based).
- scripts/apply-system.sh [--dry-run] [--yes] [--project DIR]: symlink ~/.config/orchiestra → repo config, render agents + herdr templates, merge runtime hooks into ~/.claude/settings.json managed block (backup first), register skills via mcptoon (`mcptoon skills add orch-plan --desc …`, copy SKILL.md into ~/mcptoon-skills/<name>/, `mcptoon skills sync ~/mcptoon-skills`). Also `--uninstall`.
- scripts/project-init.sh [DIR]: scaffold .orchiestra/ (orchiestra.json with project name/memory-project/checks detected from package.json/pyproject/Makefile, local/ + .gitignore entry, README explaining overrides).
- scripts/project-override.sh <relpath> [--patch]: copy the effective system file into the project layer (or create an empty agent .patch.md skeleton).
- scripts/doctor.sh: validate all config (JSON parse, agent frontmatter keys/ids vs §3, workflow agent refs exist, rendered files in sync, hc reachable).
- config/hooks/hooks.json + config/hooks/scripts/: run-project-check.sh, herdr-label-session.sh (labels the current herdr terminal with orch.* from env ORCH_* when present), log-event.sh (appends to events.jsonl if ORCH_RUN set).
- config/skills/orch-plan/SKILL.md, orch-implement/SKILL.md (entry points, §11).
Test everything you can with --dry-run and a temp project dir under /tmp (only temp writes allowed besides the repo). Never actually run apply-system.sh without --dry-run.
