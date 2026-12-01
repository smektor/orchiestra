#!/usr/bin/env bash
# install.sh [--dry-run] [--yes] [--uninstall] [--runtime R]
# Single entry point: checks prerequisites, detects agent runtimes (config/runtimes/*.json "detect"),
# shows the plan (apply-system.sh --dry-run), asks once, installs each detected runtime that has an adapter
# ("install": true), runs doctor.sh. --uninstall delegates to apply-system.sh --uninstall.
# Re-run it to update after repo changes: it only writes what is stale (apply-system.sh --check) and asks
# nothing when all is current. doctor.sh then lists any settings to reconfigure (config/changes.json).
set -euo pipefail
. "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")/lib.sh"
DRY=0; YES=0; UN=0; ONLY=""
while (( $# )); do case "$1" in
  --dry-run) DRY=1;; --yes) YES=1;; --uninstall) UN=1;; --runtime) ONLY="${2:-}"; shift;;
  -h|--help) sed -n '2,7p' "$0" | sed 's/^# //'; exit 0;; *) die "unknown arg $1";; esac; shift; done
APPLY="$ORCH_REPO/scripts/apply-system.sh"
pass=(); (( DRY )) && pass+=(--dry-run); (( YES )) && pass+=(--yes)

if (( UN )); then exec "$APPLY" --uninstall "${pass[@]}"; fi

hint() { case "$1" in
  hc) echo "install herdr core (provides the 'hc' CLI) and make sure it is on PATH";;
  bash) echo "bash >= 4: apt install bash / brew install bash";;
  *) echo "apt install $1 / brew install $1";; esac; }
row() { printf '  %-12s %-10s %-34s %s\n' "$@"; }

echo "== prerequisites"; row tool found version required?
missing=()
for t in bash jq git hc mcptoon; do
  req=yes; [[ $t == mcptoon ]] && req=no
  if command -v "$t" >/dev/null; then
    v="$("$t" --version 2>/dev/null | head -1 | cut -c1-34)" || v="?"; row "$t" yes "${v:-?}" "$req"
  else row "$t" no - "$req"; [[ $req == yes ]] && missing+=("$t"); fi
done
if (( ${#missing[@]} )); then
  for t in "${missing[@]}"; do echo "missing $t: $(hint "$t")" >&2; done
  die "required tools missing: ${missing[*]}"
fi

echo "== runtimes"; row runtime detected adapter action
TODO=(); found=0
for f in "$ORCH_REPO"/config/runtimes/*.json; do
  IFS=$'\t' read -r id bin inst < <(jq -r '[.id, (.detect // ""), (.install // false)] | @tsv' "$f")
  [[ -z "$ONLY" || "$id" == "$ONLY" ]] || continue; found=1
  det=no; [[ -n "$bin" ]] && command -v "$bin" >/dev/null && det=yes
  ad=none; [[ $inst == true ]] && ad=yes
  if [[ $det == no ]]; then act="skip (not detected)"
  elif [[ $inst != true ]]; then act="detected, no adapter yet"
  else act=install; TODO+=("$id"); fi
  row "$id" "$det" "$ad" "$act"
done
(( found )) || die "unknown runtime '$ONLY' (see config/runtimes/)"
(( ${#TODO[@]} )) || { echo "nothing to install: no detected runtime has an adapter"; exit 0; }

apply_all() { # $1: --dry-run | --yes | --check ; global steps only with the first runtime
  local i=0 id rc=0; for id in "${TODO[@]}"; do
    local a=("$1" --runtime "$id"); (( i++ )) && a+=(--no-global)
    [[ $1 == --check ]] || { echo; echo "#### runtime $id"; }; "$APPLY" "${a[@]}" || rc=1
  done; return "$rc"; }

UPTODATE=0   # already installed from this repo? then only stale parts need writing
if [[ "$(readlink -f "$HOME/.config/orchiestra" 2>/dev/null)" == "$ORCH_REPO/config" ]]; then
  echo; echo "== update check"; apply_all --check && { UPTODATE=1; echo "system layer up to date"; }
fi
if (( ! UPTODATE )); then
  echo; echo "== plan (dry run of every write)"; apply_all --dry-run
  if (( DRY )); then echo; echo "dry run: nothing written."; exit 0; fi
  if (( ! YES )); then
    [[ -t 0 ]] || die "refusing to modify files outside the repo without --yes (or use --dry-run)"
    read -r -p "install ${TODO[*]}? [y/N] " a; [[ "$a" == y* ]] || exit 1
  fi
  echo; echo "== install"; apply_all --yes
elif (( DRY )); then echo; echo "dry run: nothing to write."; exit 0; fi

echo; echo "== doctor"; rc=0
out="$("$ORCH_REPO/scripts/doctor.sh" 2>&1)" || rc=$?
grep -E '^(FAIL|warn|--)' <<<"$out" || true

cat <<'EOF'

== next steps
  In Claude Code run /orch-setup (global settings), then in a repo /orch-project-setup
  After an update, refresh each repo's agent copies: scripts/apply-system.sh --project <repo> --yes
EOF
exit "$rc"
