#!/usr/bin/env bash
# run-project-check.sh <lint|typecheck|test|build|...> [WORKDIR]
# Reads checks.<name> from the effective orchiestra.json of the project (ORCH_PROJECT or nearest .orchiestra/) and runs it in WORKDIR
# (default $PWD; pass the task worktree for post-task checks). Exit 0 if no such check configured.
# `test-epic` falls back to checks.test when checks.test-epic is unset.
# Does NOT log events: the orchestrator is the single logger of `hook` results (log-event.sh is for runtime hooks only).
set -euo pipefail
name="${1:?usage: run-project-check.sh <check-name>}"
here="$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")"
oc="$here/../../../scripts/orch-config"; [[ -x "$oc" ]] || oc="$(command -v orch-config || true)"
[[ -n "$oc" ]] || { echo "orch-config not found" >&2; exit 2; }
work="${2:-$PWD}"; proj="${ORCH_PROJECT:-$work}"
cmd="$(cd "$proj" && "$oc" get orchiestra.json | jq -r --arg n "$name" '.checks[$n] // empty')"
if [[ -z "$cmd" && "$name" == test-epic ]]; then name=test; cmd="$(cd "$proj" && "$oc" get orchiestra.json | jq -r '.checks.test // empty')"; echo "check 'test-epic' unset: falling back to checks.test"; fi
if [[ -z "$cmd" ]]; then echo "check '$name': not configured, skipping"; exit 0; fi
echo "check '$name': $cmd"
set +e; (cd "$work" && bash -c "$cmd"); rc=$?; set -e
exit $rc
