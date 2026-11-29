#!/usr/bin/env bash
# log-compaction.sh   — Claude Code PreCompact hook (stdin JSON). Logs a `cli-compaction` event when the runtime auto-compacts:
# the context-limit hook fired too late (agents hand off, they never compact on purpose). Manual compactions are not logged.
set -uo pipefail
[[ -n "${ORCH_RUN:-}" ]] || exit 0
here="$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")"
trig="$(jq -r '.trigger // "unknown"' 2>/dev/null)"
[[ "$trig" == auto ]] || exit 0
data="$(jq -nc '{trigger:"auto",source:"PreCompact"}' 2>/dev/null)" || exit 0
exec "$here/log-event.sh" cli-compaction "$trig" "$data"
