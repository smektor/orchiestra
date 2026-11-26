#!/usr/bin/env bash
# doctor.sh [--project DIR]  — validate config: JSON parse, agent frontmatter vs §3, workflow refs, rendered sync, hc
set -uo pipefail
. "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")/lib.sh"
[[ "${1:-}" == --project ]] && export ORCH_PROJECT="$2"
[[ "${1:-}" == -h || "${1:-}" == --help ]] && { sed -n '2p' "$0" | sed 's/^# //'; exit 0; }
C="$ORCH_REPO/config"; fails=0; warns=0
ok() { echo "ok    $*"; }; bad() { echo "FAIL  $*"; fails=$((fails+1)); }; wn() { echo "warn  $*"; warns=$((warns+1)); }
for t in jq hc; do command -v $t >/dev/null && ok "tool $t" || bad "missing tool $t"; done
command -v mcptoon >/dev/null && ok "tool mcptoon" || wn "mcptoon not found (skills can't be registered)"
# JSON
for f in "$C"/*.json "$C"/runtimes/*.json "$C"/hooks/hooks.json "$C"/templates/*.json; do
  [[ -f "$f" ]] || continue; jq -e . "$f" >/dev/null 2>&1 && ok "json ${f#$C/}" || bad "invalid json ${f#$C/}"; done
for f in "$C"/runtimes/*.json; do
  jq -e '.id and .command and (.models|has("fast","standard","deep")) and .capabilities and has("render-agents")' "$f" >/dev/null 2>&1 || bad "runtime shape ${f#$C/}"; done
# agents
roles="planning-orchestrator requirements-analyst code-researcher planning-architect task-designer task-validator implementation-orchestrator task-implementer review-orchestrator fix-agent log-analyzer final-reviewer memory-manager flow-improver reviewer"
caps="read write shell web memory delegate"
declare -A ids
for sub in agents reviewers; do for f in "$C/$sub"/*.md; do
  [[ -e "$f" ]] || continue; [[ "$f" == *.patch.md ]] && continue; b="$(basename "$f" .md)"; n="$sub/$b"; e=0
  [[ "$(head -1 "$f")" == "---" ]] || { bad "$n: no frontmatter"; continue; }
  for k in id role workflow description tier capabilities context-budget; do [[ -n "$(fm_get "$f" $k)" ]] || { bad "$n: missing '$k'"; e=1; }; done
  [[ "$(fm_get "$f" id)" == "$b" ]] || { bad "$n: id != filename"; e=1; }
  [[ " $roles " == *" $(fm_get "$f" role) "* ]] || { bad "$n: unknown role '$(fm_get "$f" role)'"; e=1; }
  [[ "$(fm_get "$f" workflow)" =~ ^(planning|implementation|shared)$ ]] || { bad "$n: bad workflow"; e=1; }
  [[ "$(fm_get "$f" tier)" =~ ^(fast|standard|deep)$ ]] || { bad "$n: bad tier"; e=1; }
  for c in $(fm_get "$f" capabilities | tr ',' ' '); do [[ " $caps " == *" $c "* ]] || { bad "$n: unknown capability '$c'"; e=1; }; done
  [[ "$sub" == reviewers && "$b" != review-* ]] && { bad "$n: reviewer id must start with review-"; e=1; }
  ids[$b]=1; (( e )) || ok "$n"
done; done
for sub in agents reviewers; do for f in "$C/$sub"/*.md; do [[ -e "$f" && "$f" != *.patch.md ]] || continue
  for d in $(fm_get "$f" delegates-to | tr ',' ' '); do [[ -n "${ids[$d]:-}" ]] || bad "$sub/$(basename "$f"): delegates-to unknown '$d'"; done; done; done
# workflows
for f in "$C"/workflows/*.yaml; do [[ -e "$f" ]] || continue
  [[ -n "$(awk '/^entry:/{print $2}' "$f")" ]] || bad "workflow ${f#$C/}: no entry"
  while read -r a; do [[ -n "${ids[$a]:-}" ]] || bad "workflow ${f#$C/}: unknown agent '$a'"; done < <(grep -E '^\s*(-\s*)?agent:' "$f" | sed -E 's/.*agent:\s*//;s/\s*#.*//;s/["'"'"']//g')
  ok "workflow ${f#$C/} refs checked"; done
# reviewers referenced by config
for r in $(jq -r '.review|.["task-reviewers"][]?,.["final-reviewers"][]?' "$C/orchiestra.json" 2>/dev/null); do [[ -n "${ids[$r]:-}" ]] || bad "orchiestra.json: unknown reviewer '$r'"; done
# hooks
if [[ -f "$C/hooks/hooks.json" ]]; then
  while read -r s; do [[ -x "$C/${s%% *}" ]] || bad "hook script missing/not executable: ${s%% *}"; done < <(jq -r '.hooks[].run' "$C/hooks/hooks.json"); fi
# skills
for s in orch-plan orch-implement; do [[ -f "$C/skills/$s/SKILL.md" ]] && ok "skill $s" || bad "skill $s missing"; done
# rendered sync
if [[ -L "$HOME/.config/orchiestra" ]]; then
  ORCH_HOME="$C" "$ORCH_REPO/scripts/render-agents.sh" --check 2>&1 | sed 's/^/      /'; [[ ${PIPESTATUS[0]} -eq 0 ]] && ok "rendered agents in sync" || wn "rendered agents out of sync: run apply-system.sh"
else wn "system layer not applied (~/.config/orchiestra is not a symlink)"; fi
hc ls >/dev/null 2>&1 && ok "hc reachable" || wn "hc not reachable (herdr core not running?)"
echo "-- $fails failure(s), $warns warning(s)"; exit $(( fails > 0 ))
