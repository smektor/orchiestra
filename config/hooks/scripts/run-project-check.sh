#!/usr/bin/env bash
# run-project-check.sh <lint|typecheck|test|build|...> [WORKDIR]
# Reads checks.<name> from the effective orchiestra.json of the project (ORCH_PROJECT or nearest .orchiestra/) and runs it in WORKDIR
# (default $PWD; pass the task worktree for post-task checks). Exit 0 if no such check configured.
# `test-epic` falls back to checks.test when checks.test-epic is unset.
# Docker lock: a check listed in docker-lock.checks, in a WORKDIR with a compose file, runs one at a time on the machine (flock on
# docker-lock.file, exit 75 after docker-lock.wait-min), under COMPOSE_PROJECT_NAME=orch-<run>-<task>; then that project is `down`ed.
# Does NOT log events: the orchestrator is the single logger of `hook` results (log-event.sh is for runtime hooks only).
set -euo pipefail
name="${1:?usage: run-project-check.sh <check-name>}"
here="$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")"
oc="$here/../../../scripts/orch-config"; [[ -x "$oc" ]] || oc="$(command -v orch-config || true)"
[[ -n "$oc" ]] || { echo "orch-config not found" >&2; exit 2; }
work="${2:-$PWD}"; proj="${ORCH_PROJECT:-$work}"
cfg="$(cd "$proj" && "$oc" get orchiestra.json)"
req="$name"; cmd="$(jq -r --arg n "$name" '.checks[$n] // empty' <<<"$cfg")"
if [[ -z "$cmd" && "$name" == test-epic ]]; then name=test; cmd="$(jq -r '.checks.test // empty' <<<"$cfg")"; echo "check 'test-epic' unset: falling back to checks.test"; fi
if [[ -z "$cmd" ]]; then echo "check '$name': not configured, skipping"; exit 0; fi
echo "check '$name': $cmd"

# ORCH_DOCKER_LOCK_HELD: a check calling another check already holds the lock; the outer call also does the teardown
locked=0
if [[ -z "${ORCH_DOCKER_LOCK_HELD:-}" ]] && jq -e --arg a "$req" --arg b "$name" '."docker-lock".checks // ["test","test-epic","ui-verify"] | any(. == $a or . == $b)' <<<"$cfg" >/dev/null; then
  while IFS= read -r f; do [[ ! -f "$work/$f" ]] || locked=1; done < <(jq -r '(."docker-lock"."compose-files" // ["compose.yaml","compose.yml","docker-compose.yaml","docker-compose.yml"])[]' <<<"$cfg")
fi
envs=()
if (( locked )); then
  command -v flock >/dev/null || { echo "check '$name': flock not found, cannot take the docker lock (install util-linux)" >&2; exit 2; }
  lock="$(jq -r '."docker-lock".file // "~/.cache/orchiestra/docker.lock"' <<<"$cfg")"; lock="${lock/#\~/$HOME}"
  min="$(jq -r '."docker-lock"."wait-min" // 30' <<<"$cfg")"
  mkdir -p "$(dirname "$lock")"; exec 9>>"$lock"
  echo "waiting for docker lock (up to $min min, lock: $lock)"
  flock -w "$(jq -n --argjson m "$min" '$m * 60')" -E 75 9 || { rc=$?; (( rc != 75 )) || echo "docker lock wait timed out after $min min (lock: $lock)" >&2; exit $rc; }

  wt="$(cd "$work" && pwd -P)"; run="${ORCH_RUN:-$(basename "$(dirname "$wt")")}"; task="${ORCH_TASK:-$(basename "$wt")}"
  cproj="orch-${run,,}-${task,,}"; cproj="${cproj//[^a-z0-9_-]/-}"
  envs=(ORCH_DOCKER_LOCK_HELD=1 "COMPOSE_PROJECT_NAME=$cproj")
  teardown() { # only this compose project, never volumes; keeps the exit code
    local rc=$?; trap - EXIT; trap '' INT TERM
    (cd "$work" && docker compose -p "$cproj" down --remove-orphans) 9>&- || echo "docker-teardown: warning: 'docker compose -p $cproj down' failed" >&2
    exit $rc
  }
  trap teardown EXIT; trap 'exit $?' INT TERM # bash defers these until the check command returns
fi
# 9>&-: whatever the command leaves running must not keep the lock
set +e; (cd "$work" && env "${envs[@]}" bash -c "$cmd") 9>&-; rc=$?; set -e
exit $rc
