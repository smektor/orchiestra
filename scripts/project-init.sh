#!/usr/bin/env bash
# project-init.sh [DIR] [--dry-run]  — scaffold <DIR>/.orchiestra/ (project layer)
set -euo pipefail
. "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")/lib.sh"
DIR=""; DRY=0
for a in "$@"; do case "$a" in --dry-run) DRY=1;; -h|--help) sed -n '2p' "$0" | sed 's/^# //'; exit 0;; *) DIR="$a";; esac; done
DIR="$(cd "${DIR:-.}" && pwd)"; O="$DIR/.orchiestra"
name="$(repo_name "$DIR")"; checks='{}'
add() { checks="$(jq -c --arg k "$1" --arg v "$2" '.[$k]=$v' <<<"$checks")"; }
if [[ -f "$DIR/package.json" ]]; then
  pm=npm; [[ -f "$DIR/pnpm-lock.yaml" ]] && pm=pnpm; [[ -f "$DIR/yarn.lock" ]] && pm=yarn
  for s in lint typecheck test build; do jq -e --arg s "$s" '.scripts[$s]' "$DIR/package.json" >/dev/null 2>&1 && add "$s" "$pm run $s"; done
  [[ "$(jq -r 'has("typecheck")' <<<"$checks")" == true ]] || { jq -e '.scripts["type-check"]' "$DIR/package.json" >/dev/null 2>&1 && add typecheck "$pm run type-check"; }
fi
if [[ -f "$DIR/pyproject.toml" ]]; then
  grep -q ruff "$DIR/pyproject.toml" && add lint "ruff check ."
  grep -qE 'mypy|pyright' "$DIR/pyproject.toml" && add typecheck "$(grep -q pyright "$DIR/pyproject.toml" && echo pyright || echo mypy .)"
  grep -q pytest "$DIR/pyproject.toml" || [[ -d "$DIR/tests" ]] && add test pytest
fi
if [[ -f "$DIR/Makefile" ]]; then
  for t in lint typecheck test build; do grep -qE "^$t:" "$DIR/Makefile" && add "$t" "make $t"; done
fi
# worktree dependency setup (checks.setup): detected from lockfiles, otherwise left unset
if   [[ -f "$DIR/pnpm-lock.yaml" ]]; then add setup "pnpm install --frozen-lockfile --prefer-offline"
elif [[ -f "$DIR/package-lock.json" ]]; then add setup "npm ci --prefer-offline"
elif [[ -f "$DIR/uv.lock" ]]; then add setup "uv sync --frozen"; fi
cfg="$(jq -n --arg n "$name" --argjson c "$checks" --argjson v "$(jq '.version // 1' "$ORCH_REPO/config/orchiestra.json")" '{version:$v, project:{name:$n, "memory-project":null}, checks:$c}')"
echo "project: $name  checks: $checks"
if (( DRY )); then echo "would create $O/{orchiestra.json,local/,README.md} and add .orchiestra/{local,runs,worktrees}/ to $DIR/.gitignore"; exit 0; fi
mkdir -p "$O/local" "$O/plans" "$O/agents"
[[ -f "$O/orchiestra.json" ]] && echo "keep existing $O/orchiestra.json" || { echo "$cfg" > "$O/orchiestra.json"; echo "wrote $O/orchiestra.json"; }
touch "$O/local/.gitkeep"
gi="$DIR/.gitignore"
for l in ".orchiestra/local/" ".orchiestra/runs/" ".orchiestra/worktrees/"; do grep -qxF "$l" "$gi" 2>/dev/null || echo "$l" >> "$gi"; done
[[ -f "$O/README.md" ]] || cat > "$O/README.md" <<'R'
# .orchiestra — project layer of the Orchiestra agent environment

Files here override the system config (`~/.config/orchiestra`). Resolution: local > project > user (`${ORCH_USER_HOME:-${XDG_CONFIG_HOME:-~/.config}/orchiestra-user}`, your personal defaults across projects) > system.

- `orchiestra.json` — deep-merged over system settings (project name, memory project, `checks`, limits, `review` skill steps — a project list replaces the global one). Set a key to `null` to delete it.
- `agents/<id>.md` — full replacement of an agent. `agents/<id>.patch.md` — frontmatter keys override, body is appended as "Project-specific instructions".
- `policies/*.yaml`, `workflows/*.yaml` — replace the system file entirely.
- `local/` — gitignored personal tweaks, same layout (highest priority).
- `plans/` — planning artifacts (committed). `runs/` — workflow state, `worktrees/` — per-task git worktrees (both gitignored).

Inspect: `orch-config explain <relpath>`. Copy a system file to edit: `project-override.sh <relpath> [--patch]`.
Render project agents: `apply-system.sh --project .`
R
echo "done: $O"
if [[ "$("$ORCH_REPO/scripts/orch-config" get orchiestra.json --project "$DIR" 2>/dev/null | jq -r '.project."memory-project"')" == null ]]; then
  echo "memory: off. To use Basic Memory: orch-config set orchiestra.json project.memory-project '\"<name>\"' --layer local  (false = opt out)"
  bm="$(basic-memory tool project list --json 2>/dev/null | jq -r '[.projects[].name] | join(", ")' 2>/dev/null)" || bm=""
  [[ -z "$bm" ]] || echo "  existing Basic Memory projects: $bm"
fi
