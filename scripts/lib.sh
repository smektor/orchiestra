#!/usr/bin/env bash
# Shared helpers (sourced). Deps: bash, jq.
ORCH_REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
ORCH_SYS="${ORCH_HOME:-$HOME/.config/orchiestra}"
[[ -d "$ORCH_SYS" ]] || ORCH_SYS="$ORCH_REPO/config"
ORCH_USER="${ORCH_USER_HOME:-${XDG_CONFIG_HOME:-$HOME/.config}/orchiestra-user}"
die() { echo "error: $*" >&2; exit 1; }
# nearest ancestor of $1 (default $PWD) containing .orchiestra/ ; empty if none
find_project() {
  local d="${1:-${ORCH_PROJECT:-$PWD}}"; d="$(cd "$d" 2>/dev/null && pwd)" || return 0
  while [[ "$d" != "/" ]]; do
    if [[ -d "$d/.orchiestra" ]]; then
      # inside a linked git worktree? resolve to the MAIN tree (run state lives there)
      if [[ -f "$d/.git" ]]; then
        local c; c="$(git -C "$d" rev-parse --path-format=absolute --git-common-dir 2>/dev/null)" && [[ -d "$(dirname "$c")/.orchiestra" ]] && d="$(dirname "$c")"
      fi
      echo "$d"; return
    fi
    d="$(dirname "$d")"
  done
}
# layer dirs in merge order: system, user, project, local (only existing)
layers() {
  local p; p="$(find_project "${1:-}")"
  echo "$ORCH_SYS"
  [[ -d "$ORCH_USER" ]] && echo "$ORCH_USER"
  if [[ -n "$p" ]]; then echo "$p/.orchiestra"; [[ -d "$p/.orchiestra/local" ]] && echo "$p/.orchiestra/local"; fi
  return 0
}
# frontmatter value of key; $1 file $2 key
fm_get() { awk -v k="$2" 'NR==1&&$0!="---"{exit} NR>1&&$0=="---"{exit} NR>1{i=index($0,":"); if(i&&substr($0,1,i-1)==k){v=substr($0,i+1); sub(/^[ \t]+/,"",v); sub(/[ \t]+#.*$/,"",v); print v; exit}}' "$1"; }
fm_lines() { awk 'NR==1&&$0!="---"{exit} NR>1&&$0=="---"{exit} NR>1{print}' "$1"; }
fm_body() { awk 'NR==1&&$0!="---"{b=1} b{print;next} NR>1&&$0=="---"{b=1;next}' "$1"; }
# dotted/pretty path expansion of ~
expand() { local p="$1"; echo "${p/#\~/$HOME}"; }
# repo-wide name (never a worktree/branch folder): origin remote basename, else main worktree folder, else folder of $1 (default $PWD)
repo_name() {
  local d="${1:-$PWD}" u c
  u="$(git -C "$d" remote get-url origin 2>/dev/null)" && [[ -n "$u" ]] && { u="${u%/}"; u="${u##*/}"; u="${u##*:}"; echo "${u%.git}"; return; }
  c="$(git -C "$d" rev-parse --path-format=absolute --git-common-dir 2>/dev/null)" && { basename "$(dirname "$c")"; return; }
  basename "$(cd "$d" && pwd)"
}
