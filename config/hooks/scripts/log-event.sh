#!/usr/bin/env bash
# log-event.sh <type> <label> [json-data]   — appends to $ORCH_PROJECT/.orchiestra/runs/$ORCH_RUN/events.jsonl; no-op unless ORCH_RUN set.
# Also usable as a runtime hook: session_id/reason from the runtime's stdin JSON are added to data.
set -uo pipefail
[[ -n "${ORCH_RUN:-}" ]] || exit 0
type="${1:-hook}"; label="${2:-}"; data="${3:-}"
here="$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")"
state="$here/../../../scripts/orch-state"; [[ -x "$state" ]] || state="$(command -v orch-state || true)"
[[ -n "$state" ]] || exit 0
# runtime hook payload on stdin (Claude Code: session_id, reason) — tells duplicate/nested sessions apart
payload="{}"; [[ -t 0 ]] || payload="$(timeout 2 cat 2>/dev/null | jq -c '{session_id, reason} | with_entries(select(.value != null))' 2>/dev/null || echo '{}')"
[[ -n "$payload" ]] || payload="{}"
[[ -n "$data" ]] || data="$(jq -nc --arg l "$label" --argjson p "$payload" '{label:$l} + $p' 2>/dev/null || echo '{}')"
cd "${ORCH_PROJECT:-$PWD}" 2>/dev/null || exit 0
args=(event "$ORCH_RUN" "$type" --data "$data")
[[ -z "${ORCH_ROLE:-}" ]] || args+=(--agent "$ORCH_ROLE"); [[ -z "${ORCH_TASK:-}" ]] || args+=(--task "$ORCH_TASK")
[[ -z "${ORCH_STAGE:-}" ]] || args+=(--stage "$ORCH_STAGE")
[[ -z "${HC_TERMINAL_ID:-}" ]] || args+=(--terminal "$HC_TERMINAL_ID")
"$state" "${args[@]}" >/dev/null 2>&1 || true
exit 0
