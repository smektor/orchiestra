#!/usr/bin/env bash
# project-init.sh [DIR] [--name NAME] [--dry-run]  — scaffold <DIR>/.orchiestra/ (project layer)
set -euo pipefail
. "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")/lib.sh"
DIR=""; DRY=0; NAME=""
while (( $# )); do case "$1" in
  --dry-run) DRY=1;;
  --name) NAME="${2:-}"; valid_project_name "$NAME" || die "invalid --name '$NAME' (non-empty, no '/', not '.' or '..')"; shift;;
  -h|--help) sed -n '2p' "$0" | sed 's/^# //'; exit 0;;
  *) DIR="$1";;
esac; shift; done
DIR="$(cd "${DIR:-.}" && pwd)"; O="$DIR/.orchiestra"
cur=""
[[ ! -f "$O/orchiestra.json" ]] || cur="$(jq -r '.project.name // empty' "$O/orchiestra.json")" || die "invalid json $O/orchiestra.json"
name="${cur:-${NAME:-$(repo_name "$DIR")}}"; checks='{}'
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
# ui-verify is opt-in: a web UI signal only prints a hint, checks.ui-verify is never written here
ui=""
for f in compose.yaml compose.yml docker-compose.yaml docker-compose.yml; do
  if grep -qE '^([^#]*[[:space:]{,])?ports:' "$DIR/$f" 2>/dev/null; then ui="$f has ports:"; break; fi
done
[[ -n "$ui" ]] || ! jq -e '.scripts.dev // .scripts.start' "$DIR/package.json" >/dev/null 2>&1 || ui="package.json has a dev/start script"
[[ -z "$ui" ]] || echo "optional ui-verify: None (recommended) / agent-browser — detected: $ui; enable with /orch-project-setup checks"
if (( DRY )); then echo "would create $O/{orchiestra.json,local/,README.md} and add .orchiestra/{local/,runs} to $DIR/.gitignore and the run store to .claude/settings.local.json, and register the checkout in the project registry"; exit 0; fi
mkdir -p "$O/local" "$O/plans" "$O/agents"
if [[ ! -f "$O/orchiestra.json" ]]; then echo "$cfg" > "$O/orchiestra.json"; echo "wrote $O/orchiestra.json"
else
  echo "keep existing $O/orchiestra.json"
  if [[ -n "$cur" ]]; then
    [[ -z "$NAME" || "$NAME" == "$cur" ]] || echo "keep existing project.name '$cur' (--name '$NAME' ignored)"
  elif [[ -n "$NAME" ]]; then
    new="$(jq --arg n "$NAME" '.project.name=$n' "$O/orchiestra.json")"; echo "$new" > "$O/orchiestra.json"; echo "set project.name '$NAME'"
  else
    echo "project.name is not set (required to start a run): orch-config set orchiestra.json project.name '\"<name>\"' --layer project"
  fi
fi
touch "$O/local/.gitkeep"
# launcher sessions: allow writes through the .orchiestra/runs link into this project's run store (Claude Code denies them otherwise)
pn="$("$ORCH_REPO/scripts/orch-config" get orchiestra.json --project "$DIR" 2>/dev/null | jq -r '.project.name // empty')" || pn=""
if valid_project_name "$pn"; then
  sl="$DIR/.claude/settings.local.json"; sd="$(store_runs_dir "$pn")"
  [[ -f "$sl" ]] || { mkdir -p "$DIR/.claude"; echo '{}' > "$sl"; }
  new="$(jq --arg d "$sd" '.permissions.additionalDirectories = ((.permissions.additionalDirectories // []) - [$d] + [$d])' "$sl")" || die "invalid json $sl"
  echo "$new" > "$sl"; echo "allowed run store $sd in $sl"
  ( register_checkout "$DIR" ) >&2 || echo "warning: could not register $DIR in the project registry" >&2
fi
gi="$DIR/.gitignore"
for l in ".orchiestra/local/" ".orchiestra/runs"; do grep -qxF "$l" "$gi" 2>/dev/null || echo "$l" >> "$gi"; done
[[ -f "$O/README.md" ]] || cat > "$O/README.md" <<'R'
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
R
echo "done: $O"
if [[ "$("$ORCH_REPO/scripts/orch-config" get orchiestra.json --project "$DIR" 2>/dev/null | jq -r '.project."memory-project"')" == null ]]; then
  echo "memory: off. To use Basic Memory: orch-config set orchiestra.json project.memory-project '\"<name>\"' --layer local  (false = opt out)"
  bm="$(basic-memory tool project list --json 2>/dev/null | jq -r '[.projects[].name] | join(", ")' 2>/dev/null)" || bm=""
  [[ -z "$bm" ]] || echo "  existing Basic Memory projects: $bm"
fi
