#!/usr/bin/env bash
# project-override.sh <relpath> [--patch] [--local]  — copy effective system file into the project layer
#   --patch  (agents/reviewers only) create an empty <id>.patch.md skeleton instead
#   --local  target .orchiestra/local/ instead of .orchiestra/
set -euo pipefail
. "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")/lib.sh"
rel=""; PATCH=0; LOC=0
for a in "$@"; do case "$a" in --patch) PATCH=1;; --local) LOC=1;; -h|--help) sed -n '2,4p' "$0" | sed 's/^# //'; exit 0;; *) rel="$a";; esac; done
[[ -n "$rel" ]] || die "usage: project-override.sh <relpath> [--patch] [--local]"
case "$rel" in /*|*..*) die "relpath must be relative";; esac
proj="$(find_project)"; [[ -n "$proj" ]] || die "no .orchiestra/ above $PWD (run project-init.sh)"
base="$proj/.orchiestra"; (( LOC )) && base="$base/local"
if (( PATCH )); then
  [[ "$rel" =~ ^(agents|reviewers)/[^/]+\.md$ ]] || die "--patch only for agents/<id>.md or reviewers/<id>.md"
  t="$base/${rel%.md}.patch.md"; [[ ! -e "$t" ]] || die "exists: $t"
  mkdir -p "$(dirname "$t")"
  printf -- '---\n# frontmatter keys here override the base agent (e.g. tier: deep, capabilities: read, shell)\n---\nProject-specific instructions (appended under "## Project-specific instructions").\n' > "$t"
else
  t="$base/$rel"; [[ ! -e "$t" ]] || die "exists: $t"
  src="$ORCH_SYS/$rel"; [[ -f "$src" ]] || die "no system file: $src"
  mkdir -p "$(dirname "$t")"; cp "$src" "$t"
fi
echo "created $t"
