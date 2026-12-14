#!/usr/bin/env bash
# doctor.sh [--project DIR]  — validate config: JSON parse, agent frontmatter vs §3, workflow refs, rendered sync, hc
set -uo pipefail
. "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")/lib.sh"
[[ "${1:-}" == --project ]] && export ORCH_PROJECT="$2"
[[ "${1:-}" == -h || "${1:-}" == --help ]] && { sed -n '2p' "$0" | sed 's/^# //'; exit 0; }
C="$ORCH_REPO/config"; fails=0; warns=0
PRJ="$(find_project)"; PL="/nonexistent"; [[ -z "$PRJ" ]] || PL="$PRJ/.orchiestra"
EFF_CFG="$(ORCH_HOME="$C" "$ORCH_REPO/scripts/orch-config" get orchiestra.json 2>/dev/null || cat "$C/orchiestra.json")"
ok() { echo "ok    $*"; }; bad() { echo "FAIL  $*"; fails=$((fails+1)); }; wn() { echo "warn  $*"; warns=$((warns+1)); }
[[ "$PL" == /nonexistent ]] || { echo "project layer: $PL"; for f in "$PL"/*.json "$PL"/runtimes/*.json; do [[ -f "$f" ]] && { jq -e . "$f" >/dev/null 2>&1 && ok "json project:${f#$PL/}" || bad "invalid json project:${f#$PL/}"; }; done; }
if [[ -n "$PRJ" ]]; then
  err="$( (project_name "$PRJ") 2>&1 >/dev/null)" || bad "${err#error: }"
  sp="$(jq -r '.paths.state // empty' <<<"$EFF_CFG")"
  [[ "${sp%/}" == .orchiestra/runs ]] || wn "paths.state is '$sp': agents hardcode .orchiestra/runs"
fi
for t in jq hc; do command -v $t >/dev/null && ok "tool $t" || bad "missing tool $t"; done
command -v flock >/dev/null && ok "tool flock" || wn "flock not found (Docker-using checks will fail; see docker-lock in orchiestra.json)"
command -v mcptoon >/dev/null && ok "tool mcptoon" || wn "mcptoon not found (skills can't be registered)"
MP="$(jq -r '.project."memory-project" // empty' <<<"$EFF_CFG")"
if [[ -z "$MP" ]]; then ok "memory-project not set (memory steps skipped)"
else if command -v basic-memory >/dev/null; then
  basic-memory tool project list --json 2>/dev/null | jq -e --arg n "$MP" '.projects[] | select(.name==$n)' >/dev/null \
    && ok "memory-project: $MP" || wn "memory-project $MP does not exist in Basic Memory yet: the memory step will create it at ~/basic-memory-$MP (typo? fix with orch-config set)"
else wn "memory-project $MP set but basic-memory CLI not found: memory steps will be skipped (uv tool install basic-memory)"; fi; fi
# JSON
for f in "$C"/*.json "$C"/runtimes/*.json "$C"/hooks/hooks.json "$C"/templates/*.json; do
  [[ -f "$f" ]] || continue; jq -e . "$f" >/dev/null 2>&1 && ok "json ${f#$C/}" || bad "invalid json ${f#$C/}"; done
for f in "$C"/runtimes/*.json; do
  jq -e '.id and .command and (.models|has("fast","standard","deep")) and .capabilities and has("render-agents") and (.detect|type=="string") and (.install|type=="boolean")' "$f" >/dev/null 2>&1 || bad "runtime shape ${f#$C/}"; done
# routing switch
[[ "$(jq -r '.routing.judgement // "off"' <<<"$EFF_CFG")" =~ ^(on|off)$ ]] && ok "routing.judgement" || bad "orchiestra.json: routing.judgement must be on|off"
# agents
roles="planning-orchestrator requirements-analyst code-researcher planning-architect task-designer task-validator implementation-orchestrator task-implementer skill-reviewer fix-agent log-analyzer final-reviewer memory-manager quick-orchestrator quick-scout quick-reviewer"
caps="read write shell web memory delegate skill"
declare -A ids wfof
for sub in agents; do for f in "$C/$sub"/*.md "$PL/$sub"/*.md; do
  [[ -e "$f" ]] || continue; b="$(basename "$f" .md)"
  if [[ "$f" == *.patch.md ]]; then [[ "$(head -1 "$f")" == "---" ]] || bad "${f#$ORCH_REPO/}: patch has no frontmatter"; [[ -f "$C/$sub/${b%.patch}.md" || -f "$PL/$sub/${b%.patch}.md" ]] || bad "${f#$ORCH_REPO/}: patch without base agent"; continue; fi
  n="$sub/$b"; [[ "$f" == "$PL"/* ]] && n="project:$n"; e=0
  [[ "$(head -1 "$f")" == "---" ]] || { bad "$n: no frontmatter"; continue; }
  for k in id role workflow description tier capabilities; do [[ -n "$(fm_get "$f" $k)" ]] || { bad "$n: missing '$k'"; e=1; }; done
  [[ "$(fm_get "$f" id)" == "$b" ]] || { bad "$n: id != filename"; e=1; }
  [[ " $roles " == *" $(fm_get "$f" role) "* ]] || { bad "$n: unknown role '$(fm_get "$f" role)'"; e=1; }
  [[ "$(fm_get "$f" workflow)" =~ ^(planning|implementation|quick|shared)$ ]] || { bad "$n: bad workflow"; e=1; }
  [[ "$(fm_get "$f" tier)" =~ ^(fast|standard|deep)$ ]] || { bad "$n: bad tier"; e=1; }
  for c in $(fm_get "$f" capabilities | tr ',' ' '); do [[ " $caps " == *" $c "* ]] || { bad "$n: unknown capability '$c'"; e=1; }; done
  ids[$b]=1; wfof[$b]="$(fm_get "$f" workflow)"; (( e )) || ok "$n"
done; done
for sub in agents; do for f in "$C/$sub"/*.md; do [[ -e "$f" && "$f" != *.patch.md ]] || continue
  for d in $(fm_get "$f" delegates-to | tr ',' ' '); do [[ -n "${ids[$d]:-}" ]] || bad "$sub/$(basename "$f"): delegates-to unknown '$d'"; done; done; done
# workflows
for f in "$C"/workflows/*.yaml; do [[ -e "$f" ]] || continue
  [[ -n "$(awk '/^entry:/{print $2}' "$f")" ]] || bad "workflow ${f#$C/}: no entry"
  wn_="$(basename "$f" .yaml)"
  while read -r a; do [[ -n "${ids[$a]:-}" ]] || { bad "workflow ${f#$C/}: unknown agent '$a'"; continue; }
    # quick may reuse implementation agents (its only cross-workflow exception); no other workflow gets one
    [[ "${wfof[$a]}" == shared || "${wfof[$a]}" == "$wn_" ]] || { [[ "$wn_" == quick && "${wfof[$a]}" == implementation ]] || bad "workflow ${f#$C/}: agent '$a' has workflow: ${wfof[$a]} (expected $wn_ or shared)"; }
  done < <(grep -E '^\s*(-\s*)?agent:' "$f" | sed -E 's/.*agent:\s*//;s/\s*#.*//;s/["'"'"']//g' | sort -u)
  ok "workflow ${f#$C/} refs checked"; done
# review steps (orchiestra.json .review.task|final)
nsteps=0
for ph in task final; do n="$(jq -r --arg p "$ph" '(.review[$p] // []) | length' <<<"$EFF_CFG" 2>/dev/null || echo 0)"; i=0
  while (( i < n )); do st="$(jq -c --arg p "$ph" --argjson i "$i" '.review[$p][$i]' <<<"$EFF_CFG")"; i=$((i+1)); nsteps=$((nsteps+1))
    jq -e '(.skill|type)=="string" and (.skill|length)>0 and ((.rechecks // 0)|type=="number" and .>=0 and .==floor) and ((.tier // "standard")|IN("fast","standard","deep"))' <<<"$st" >/dev/null 2>&1 || { bad "orchiestra.json: review.$ph[$((i-1))] needs string skill, rechecks int>=0, tier fast|standard|deep: $st"; continue; }
    sk="$(jq -r .skill <<<"$st")"; [[ "$sk" == *:* ]] && continue
    [[ -d "$HOME/.claude/skills/$sk" || ( -n "$PRJ" && -d "$PRJ/.claude/skills/$sk" ) ]] || wn "review.$ph: skill '$sk' not found in ~/.claude/skills or <project>/.claude/skills"
  done; done
(( nsteps )) && { rt="$(jq -r '.runtime["per-agent"]["skill-reviewer"] // .runtime.default' <<<"$EFF_CFG")"; rj="$C/runtimes/$rt.json"; [[ -f "$PL/runtimes/$rt.json" ]] && rj="$PL/runtimes/$rt.json"
  [[ -f "$rj" ]] && [[ "$(jq '.capabilities.skill // [] | length' "$rj")" == 0 ]] && wn "runtime '$rt' (used by skill-reviewer) has no skill capability; review steps cannot run"; }
# workflow next-targets
for f in "$C"/workflows/*.yaml "$PL"/workflows/*.yaml; do [[ -e "$f" ]] || continue
  stages="$(awk '/^ *- id:/{print $3}' "$f" | sed 's/["'"'"']//g')"
  awk '
    /^ *next:/ { if ($0 ~ /\{/) { l=$0; sub(/.*\{/,"",l); sub(/\}.*/,"",l); n=split(l,a,","); for(i=1;i<=n;i++){split(a[i],kv,":"); gsub(/[ \t]/,"",kv[2]); if(kv[2]!="")print kv[2]} ; blk=0 }
                 else { blk=1; match($0,/^ */); ind=RLENGTH }; next }
    blk { match($0,/^ */); if (RLENGTH<=ind || $0 ~ /^ *$/) { blk=0 } else { l=$0; sub(/#.*/,"",l); split(l,kv,":"); gsub(/[ \t"]/,"",kv[2]); if(kv[2]!="")print kv[2] } }
  ' "$f" | sed 's/#.*//' | sort -u | while read -r t; do
    [[ "$t" == end || "$t" == @* ]] || grep -qxF "$t" <<<"$stages" || bad "workflow ${f#$ORCH_REPO/}: next target '$t' is not a stage id"; done
  entry="$(awk '/^entry:/{print $2}' "$f")"; grep -qxF "$entry" <<<"$stages" || bad "workflow ${f#$ORCH_REPO/}: entry '$entry' is not a stage"
done
# policy limit references
for f in "$C"/policies/*.yaml "$PL"/policies/*.yaml; do [[ -e "$f" ]] || continue
  while read -r ref; do
    k="${ref##*limits.}"
    if [[ "$ref" == config.limits.* || "$ref" == limits.* && -z "$(awk '/^limits:/{print}' "$f")" ]]; then
      jq -e --arg k "$k" '.limits|has($k)' <<<"$EFF_CFG" >/dev/null 2>&1 || bad "policy ${f#$ORCH_REPO/}: unknown limit '$ref' (not in orchiestra.json .limits)"
    else awk -v k="$k" '/^limits:/{b=1;next} b&&/^[^ #]/{b=0} b&&$1==k":"{f=1} END{exit !f}' "$f" || bad "policy ${f#$ORCH_REPO/}: '$ref' not defined in its own limits: block"; fi
  done < <(grep -v '^ *#' "$f" | grep -oE '(config\.)?limits\.[a-z][a-z-]*' | sort -u)
done
# ask-user options (retries.yaml) must be a subset of the gate's `next`
R="$C/policies/retries.yaml"; [[ -f "$PL/policies/retries.yaml" ]] && R="$PL/policies/retries.yaml"
if [[ -f "$R" ]]; then
  opts="$(awk '/^ *options:/{o=1;next} o&&/^[^ ]/{o=0} o{ match($0,/^ */); i=RLENGTH; l=$0; sub(/#.*/,"",l);
      if(i==4&&l ~ /:/){wf=l; gsub(/[ :]/,"",wf)} else if(i==6&&l ~ /:/){g=l; gsub(/[ :]/,"",g)}
      else if(i==8&&l ~ /\[/){x=l; sub(/.*\[/,"",x); sub(/\].*/,"",x); n=split(x,a,","); for(k=1;k<=n;k++){gsub(/[ ]/,"",a[k]); print wf, g, a[k]}} }' "$R" | sort -u)"
  for wff in "$C"/workflows/*.yaml; do wf="$(basename "$wff" .yaml)"
    gates="$(awk '/^ *- id:/{id=$3} /gate: *user/{print id}' "$wff")"
    for g in $gates; do
      keys="$(awk -v g="$g" '/^ *- id:/{cur=$3} cur==g && /^ *next:/{ if($0 ~ /\{/){l=$0; sub(/.*\{/,"",l); sub(/\}.*/,"",l); n=split(l,a,","); for(i=1;i<=n;i++){split(a[i],kv,":"); gsub(/ /,"",kv[1]); print kv[1]} blk=0} else {blk=1; match($0,/^ */); ind=RLENGTH}; next}
        cur==g && blk { match($0,/^ */); if(RLENGTH<=ind){blk=0} else {l=$0; sub(/#.*/,"",l); split(l,kv,":"); gsub(/ /,"",kv[1]); if(kv[1]!="")print kv[1]} }' "$wff")"
      grep -q "^$wf $g " <<<"$opts" || { wn "workflow $wf gate '$g': no ask-user options table entry"; continue; }
      while read -r o; do grep -qxF "$o" <<<"$keys" || bad "retries.yaml options.$wf.$g: option '$o' is not a key of next ($(paste -sd, <<<"$keys"))"; done < <(awk -v w="$wf" -v g="$g" '$1==w&&$2==g{print $3}' <<<"$opts")
    done
  done
fi
# hooks
if [[ -f "$C/hooks/hooks.json" ]]; then
  while read -r s; do [[ -x "$C/${s%% *}" ]] || bad "hook script missing/not executable: ${s%% *}"; done < <(jq -r '.hooks[].run' "$C/hooks/hooks.json"); fi
# ui-verify prerequisites: only when checks.ui-verify is set (other projects see no new output)
if jq -e '.checks["ui-verify"]' <<<"$EFF_CFG" >/dev/null 2>&1; then
  command -v agent-browser >/dev/null || wn "ui-verify: agent-browser not found on PATH (install: npm install -g agent-browser && agent-browser install)"
  jq -e '(.hooks["post-epic"] // []) | any(. == "ui-verify")' <<<"$EFF_CFG" >/dev/null 2>&1 || wn "ui-verify: hooks.post-epic has no ui-verify, so the check is silently dropped (a settings layer replaced the list; add ui-verify back)"
  jq -e '(.["docker-lock"].checks // []) | any(. == "ui-verify")' <<<"$EFF_CFG" >/dev/null 2>&1 || wn "ui-verify: docker-lock.checks has no ui-verify, so the check would not take the Docker lock (a settings layer replaced the list; add ui-verify back)"
fi
# skills: every config/skills/*/SKILL.md (same discovery as apply-system.sh) must be synced by mcptoon into ~/.claude/skills
# (checked on disk: 'mcptoon skills list' reads an index that lags behind sync)
for f in "$C"/skills/*/SKILL.md; do [[ -f "$f" ]] || continue; s="$(basename "$(dirname "$f")")"
  cmp -s "$f" "$HOME/.claude/skills/$s/SKILL.md" && ok "skill $s" || wn "skill $s missing or stale in ~/.claude/skills (run scripts/install.sh)"; done
for s in orch-plan orch-implement orch-qimpl; do [[ -f "$C/skills/$s/SKILL.md" ]] || bad "skill $s missing"; done
# user layer orchiestra.json: valid JSON, keys known to the system file (open maps like runtime.per-agent are {} there)
UF="$ORCH_USER/orchiestra.json"
if [[ -f "$UF" ]]; then
  if ! jq -e . "$UF" >/dev/null 2>&1; then wn "invalid json user:orchiestra.json ($UF)"
  elif ! unk="$(jq -r --slurpfile s "$C/orchiestra.json" '$s[0] as $sys | [$sys | paths] as $known | def known($q): any($known[]; . == $q);
      [paths(type != "object" or length == 0) | (map(type == "number") | index(true)) as $i | if $i then .[:$i] else . end]
      | unique[] | select(.[0] != "$comment") | . as $p
      | select((known($p) or any(range(1; $p | length) as $k | $p[:$k]; . as $q | known($q) and ($sys | getpath($q) | . == {} or . == null))) | not)
      | join(".")' "$UF")"; then wn "user:orchiestra.json: key check failed"
  elif [[ -z "$unk" ]]; then ok "user:orchiestra.json keys"
  else while read -r k; do wn "user:orchiestra.json: unknown key $k (not in system orchiestra.json)"; done <<<"$unk"
  fi
fi
# settings version: entries in config/changes.json above a layer file's own .version need a reconfigure
SYSV="$(jq -r '.version // 1' "$C/orchiestra.json")"
pending() { # $1 layer  $2 file  $3 setup skill
  local v n=0 sec note; v="$(jq -r '.version // 0' "$2" 2>/dev/null)" || v=0
  while IFS=$'\t' read -r sec note; do n=1; wn "$1 settings v$v < v$SYSV: $sec - $note -> run /$3 $sec"
  done < <(jq -r --arg l "$1" --argjson v "$v" '.changes[]? | select(.layer == $l and .version > $v) | [.section, .note] | @tsv' "$C/changes.json" 2>/dev/null)
  (( n )) || ok "$1 settings: nothing to reconfigure"; }
[[ -f "$UF" ]] && pending user "$UF" orch-setup
[[ -f "$PL/orchiestra.json" ]] && pending project "$PL/orchiestra.json" orch-project-setup
# rendered sync
if [[ -L "$HOME/.config/orchiestra" ]]; then
  ORCH_HOME="$C" "$ORCH_REPO/scripts/render-agents.sh" --check 2>&1 | sed 's/^/      /'; [[ ${PIPESTATUS[0]} -eq 0 ]] && ok "rendered agents in sync" || wn "rendered agents out of sync: run apply-system.sh"
else wn "system layer not applied (~/.config/orchiestra is not a symlink)"; fi
if [[ -n "$PRJ" ]] && compgen -G "$PRJ/.claude/agents/orch-*.md" >/dev/null; then
  "$ORCH_REPO/scripts/render-agents.sh" --project "$PRJ" --check >/dev/null 2>&1 && ok "project agent renders in sync" || wn "project renders in $PRJ/.claude/agents are stale (orch-spawn passes effective agents inline, but interactive use needs: apply-system.sh --project $PRJ)"
fi
for x in orch-config orch-state orch-spawn orch-worktree orch-reap orch-projects; do command -v $x >/dev/null && ok "on PATH: $x" || wn "$x not on PATH (apply-system.sh links it into ~/.local/bin)"; done
hc ls >/dev/null 2>&1 && ok "hc reachable" || wn "hc not reachable (herdr core not running?)"
echo "-- $fails failure(s), $warns warning(s)"; exit $(( fails > 0 ))
