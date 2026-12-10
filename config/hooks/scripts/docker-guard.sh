#!/usr/bin/env bash
# docker-guard.sh — Claude Code PreToolUse hook on Bash (stdin JSON). In Orchiestra agent sessions ($ORCH_ROLE set) it
# refuses commands that start or stop containers; checks own the containers. Silent otherwise and on unparsable input.
# Guard rail only: indirect Docker use (project scripts, make, aliases, sh -c strings) is not detected.
set -uo pipefail
[[ -n "${ORCH_ROLE:-}" ]] || exit 0
cmd="$(jq -r '.tool_input.command // empty' 2>/dev/null)" || exit 0

refused() { # $@ = words of one simple command
  local w v
  while (( $# )); do   # skip VAR=value words and wrappers to reach the program
    w="${1#[(\{]}"
    if [[ -z "$w" || "$w" =~ ^[A-Za-z_][A-Za-z0-9_]*= ]]; then shift; continue; fi
    case "${w##*/}" in
      if|then|else|elif|while|until|do|'!') shift;;
      sudo|env|nohup|time) shift; while [[ ${1:-} == -* ]]; do shift; done;;
      timeout) shift; while [[ ${1:-} =~ ^(-.*|[0-9.]+[smhd]?|[A-Z]+)$ ]]; do shift; done;;
      docker|docker-compose) break;;
      *) return 1;;
    esac
  done
  (( $# )) || return 1
  shift
  while (( $# )); do case "$1" in   # skip global options to reach the verb
    -f|-p|-c|-l|-H|--file|--project-name|--project-directory|--env-file|--profile|--context|--host|--log-level|--ansi|--progress|--parallel) shift 2 || return 1;;
    -*|compose|container) shift;;
    *) break;;
  esac; done
  v="${1:-}"
  [[ "${v%)}" =~ ^(up|start|restart|run|create|stop|down|kill|rm|pause|unpause)$ ]]
}

cmd="${cmd//\\$'\n'/ }"   # join continuation lines
for sep in '&&' '||' '|' ';'; do cmd="${cmd//"$sep"/$'\n'}"; done
while IFS= read -r line; do
  read -ra words <<<"$line"
  refused "${words[@]}" || continue
  jq -nc --arg r "Orchiestra agents do not start or stop containers. Run the project check instead: $(dirname "$0")/run-project-check.sh <check> <worktree>. Read-only Docker commands (ps, logs, images, config, exec) are allowed." \
    '{hookSpecificOutput:{hookEventName:"PreToolUse",permissionDecision:"deny",permissionDecisionReason:$r}}'
  break
done <<<"$cmd"
exit 0
