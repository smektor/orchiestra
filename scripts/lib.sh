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
# run store: <project>/<paths.state> is a symlink to the XDG state folder of project.name
valid_project_name() { [[ -n "$1" && "$1" != null && "$1" != */* && "$1" != . && "$1" != .. ]]; }
# project.name of project $1; never falls back to a folder name. Callers must `|| exit 1` the substitution.
project_name() {
  local n; n="$(ORCH_PROJECT="$1" "$ORCH_REPO/scripts/orch-config" get orchiestra.json | jq -r '.project.name // empty')" || die "cannot read project.name of $1"
  valid_project_name "$n" || die "project.name is missing or invalid ('$n'; no '/', '.' or '..'); set it with: orch-config set orchiestra.json project.name '\"<name>\"' --layer project   (or run /orch-project-setup)"
  echo "$n"
}
store_projects_dir() { echo "${XDG_STATE_HOME:-$HOME/.local/state}/orchiestra/projects"; }
store_project_dir() { echo "$(store_projects_dir)/$1"; }
store_runs_dir() { echo "$(store_project_dir "$1")/runs"; }
# project registry: <store>/projects/<name>/project.json lists the checkouts of a project on this machine
registry_valid() { [[ -f "$1" && -r "$1" ]] && jq -es 'length == 1 and (.[0].checkouts | type) == "array"' "$1" >/dev/null 2>&1; }
# lock the existing store folder of project $1 on fd 9; call inside a subshell so the lock is released
registry_lock() {
  valid_project_name "$1" || { echo "error: invalid project name '$1'" >&2; return 1; }
  command -v flock >/dev/null 2>&1 || { echo "warning: flock not found; writing the project record without a lock" >&2; return 0; }
  local d; d="$(store_project_dir "$1")"
  [[ -d "$d" ]] && exec 9<"$d" || { echo "error: cannot open $d" >&2; return 1; }
  flock -w 10 9 || { echo "error: timed out waiting for the lock on $d" >&2; return 1; }
}
# atomically replace the record of project $1 with the JSON on stdin
registry_write() {
  valid_project_name "$1" || { echo "error: invalid project name '$1'" >&2; return 1; }
  local d t; d="$(store_project_dir "$1")"
  t="$(mktemp "$d/project.json.XXXX")" || return 1
  cat > "$t" && chmod 644 "$t" && mv -f "$t" "$d/project.json" || { rm -f "$t"; echo "error: cannot write $d/project.json" >&2; return 1; }
}
# record the main tree of checkout $1 in its project's record. Call in a subshell (exits on a bad project.name, holds fd 9).
register_checkout() {
  local path name d f cur='{"checkouts":[]}' new ts
  path="$(find_project "$1")" && [[ -n "$path" ]] || { echo "error: no .orchiestra/ found above $1" >&2; return 1; }
  name="$(project_name "$path")" || exit 1
  # a linked worktree is never registered: record its main tree, even when that has no .orchiestra/ yet.
  # A bare repo has no main tree, so each of its worktrees is a checkout of its own.
  if [[ -f "$path/.git" ]]; then
    local c; c="$(git -C "$path" rev-parse --path-format=absolute --git-common-dir 2>/dev/null)" &&
      [[ "$(git --git-dir="$c" config --bool core.bare 2>/dev/null)" != true ]] && path="$(dirname "$c")"
  fi
  path="$(cd "$path" && pwd -P)" || return 1
  d="$(store_project_dir "$name")"; f="$d/project.json"
  mkdir -p "$d" || return 1
  registry_lock "$name" || return 1
  if [[ -e "$f" || -L "$f" ]]; then
    registry_valid "$f" || { echo "error: $f is not a readable project record; left unchanged" >&2; return 1; }
    cur="$(cat "$f")" || return 1
  fi
  ts="$(date -u +%Y-%m-%dT%H:%M:%SZ)" || return 1
  new="$(jq --arg n "$name" --arg p "$path" --arg t "$ts" '
    {version: 1, name: $n, checkouts: (.checkouts
      | if any(.[]; .path == $p) then map(if .path == $p then ."last-seen" = $t else . end)
        else . + [{path: $p, "last-seen": $t}] end)}' <<<"$cur")" || { echo "error: cannot update $f; left unchanged" >&2; return 1; }
  registry_write "$name" <<<"$new"
}
# $1 project, $2 paths.state (link location inside the project)
ensure_run_link() {
  local link="$1/${2%/}" name target ex pre
  name="$(project_name "$1")" || exit 1
  target="$(store_runs_dir "$name")"
  if [[ -L "$link" ]]; then
    [[ "$(readlink "$link")" == "$target" ]] || die "$link points to $(readlink "$link"), expected $target"
    mkdir -p "$target"
  elif [[ -d "$link" ]]; then die "$link is a real directory; move it into the run store with: orch-migrate-runs"
  else mkdir -p "$target" "$(dirname "$link")" && ln -sT "$target" "$link" || die "cannot link $link -> $target"
  fi
  # keep the link out of git status (a `runs/` ignore pattern does not match a symlink)
  if git -C "$1" rev-parse --git-dir >/dev/null 2>&1 && ! git -C "$1" check-ignore -q "${2%/}"; then
    pre="$(git -C "$1" rev-parse --show-prefix)"
    ex="$(git -C "$1" rev-parse --path-format=absolute --git-path info/exclude)"
    mkdir -p "$(dirname "$ex")"
    [[ -z "$(tail -c1 "$ex" 2>/dev/null)" ]] || echo >> "$ex"
    echo "$pre${2%/}" >> "$ex"
  fi
}
