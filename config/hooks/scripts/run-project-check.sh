#!/usr/bin/env bash
# run-project-check.sh <lint|typecheck|test|build|...>
# Runs checks.<name> from the effective orchiestra.json in the project root. Exit 0 if no such check configured.
set -euo pipefail
name="${1:?usage: run-project-check.sh <check-name>}"
here="$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")"
oc="$here/../../../scripts/orch-config"; [[ -x "$oc" ]] || oc="$(command -v orch-config || true)"
[[ -n "$oc" ]] || { echo "orch-config not found" >&2; exit 2; }
proj="${ORCH_PROJECT:-$PWD}"
cmd="$(cd "$proj" && "$oc" get orchiestra.json | jq -r --arg n "$name" '.checks[$n] // empty')"
if [[ -z "$cmd" ]]; then echo "check '$name': not configured, skipping"; exit 0; fi
echo "check '$name': $cmd"
set +e; (cd "$proj" && bash -c "$cmd"); rc=$?; set -e
[[ -z "${ORCH_RUN:-}" ]] || "$here/log-event.sh" hook "check:$name" "{\"check\":\"$name\",\"exit\":$rc}" || true
exit $rc
