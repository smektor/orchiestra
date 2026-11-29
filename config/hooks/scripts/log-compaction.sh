#!/usr/bin/env bash
# log-compaction.sh   — Claude Code PreCompact hook (stdin JSON). Logs a `compaction` event when the runtime compacts, so
# compactions without a handoff are visible (a deliberate orchestrator compaction logs its own event after the handoff).
set -uo pipefail
[[ -n "${ORCH_RUN:-}" ]] || exit 0
here="$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")"
trig="$(jq -r '.trigger // "unknown"' 2>/dev/null)"
n="$(ls "${ORCH_PROJECT:-$PWD}/.orchiestra/runs/$ORCH_RUN/handoffs/${ORCH_ROLE:-}"* 2>/dev/null | wc -l)"
data="$(jq -nc --arg t "$trig" --argjson n "${n:-0}" '{auto:($t=="auto"),trigger:$t,source:"PreCompact",handoffs_written:$n}' 2>/dev/null)" || exit 0
exec "$here/log-event.sh" compaction "$trig" "$data"
