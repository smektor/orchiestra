# .orchiestra — project layer of the Orchiestra agent environment

Files here override the system config (`~/.config/orchiestra`). Resolution: local > project > user (`${ORCH_USER_HOME:-${XDG_CONFIG_HOME:-~/.config}/orchiestra-user}`, your personal defaults across projects) > system.

- `orchiestra.json` — deep-merged over system settings (project name, memory project, `checks`, limits, `review` skill steps — a project list replaces the global one). Set a key to `null` to delete it.
- `agents/<id>.md` — full replacement of an agent. `agents/<id>.patch.md` — frontmatter keys override, body is appended as "Project-specific instructions".
- `policies/*.yaml`, `workflows/*.yaml` — replace the system file entirely.
- `local/` — gitignored personal tweaks, same layout (highest priority).
- `plans/` — planning artifacts (committed).
- `runs` — workflow state, kept in the global run store: a gitignored symlink to `${XDG_STATE_HOME:-~/.local/state}/orchiestra/projects/<project.name>/runs`.

Inspect: `orch-config explain <relpath>`. Copy a system file to edit: `project-override.sh <relpath> [--patch]`.
Render project agents: `apply-system.sh --project .`
