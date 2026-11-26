#!/usr/bin/env bash
# Labels the current herdr terminal with orch.* from ORCH_* env. Silent no-op outside herdr / without ORCH_RUN.
set -uo pipefail
[[ -n "${HC_TERMINAL_ID:-}" && -n "${ORCH_RUN:-}" ]] || exit 0
command -v hc >/dev/null || exit 0
l=(orch=1 "orch.run=$ORCH_RUN")
add() { [[ -z "${2:-}" ]] || l+=("orch.$1=$2"); }
add project "${ORCH_PROJECT_NAME:-}"; add workflow "${ORCH_WORKFLOW:-}"; add stage "${ORCH_STAGE:-}"; add role "${ORCH_ROLE:-}"
add epic "${ORCH_EPIC:-}"; add task "${ORCH_TASK:-}"; add model "${ORCH_MODEL:-}"; add tier "${ORCH_TIER:-}"
hc label "$HC_TERMINAL_ID" "${l[@]}" >/dev/null 2>&1 || true
exit 0
