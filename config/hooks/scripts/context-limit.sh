#!/usr/bin/env bash
# context-limit.sh   — Claude Code PostToolUse hook (stdin JSON). Measures the session's real context size from the
# transcript and, at/over the agent's token limit, tells the agent to hand off. Silent otherwise; never fails the tool call.
# Limit: $ORCH_CONTEXT_LIMIT, else orchiestra.json context.per-agent.$ORCH_ROLE -> context.handoff-at-tokens -> 120000.
# Warns once per crossing (marker file), then again every +10k tokens.
set -uo pipefail
[[ -n "${ORCH_ROLE:-}" ]] || exit 0
in="$(cat)"
tp="$(jq -r '.transcript_path // empty' <<<"$in" 2>/dev/null)"; sid="$(jq -r '.session_id // "x"' <<<"$in" 2>/dev/null)"
[[ -f "$tp" ]] || exit 0
limit="${ORCH_CONTEXT_LIMIT:-}"
if [[ -z "$limit" ]]; then
  here="$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")"
  cfg="$here/../../../scripts/orch-config"; [[ -x "$cfg" ]] || cfg="$(command -v orch-config || true)"
  [[ -n "$cfg" ]] && limit="$("$cfg" get orchiestra.json 2>/dev/null | jq -r --arg a "$ORCH_ROLE" '.context."per-agent"[$a] // .context."handoff-at-tokens" // 120000' 2>/dev/null)"
fi
[[ "$limit" =~ ^[0-9]+$ ]] || limit=120000
tokens="$(tail -n 200 "$tp" | jq -rs '[.[] | select(.type=="assistant" and .message.usage) | .message.usage] | last
  | if . then (.input_tokens // 0) + (.cache_read_input_tokens // 0) + (.cache_creation_input_tokens // 0) + (.output_tokens // 0) else empty end' 2>/dev/null)"
[[ "$tokens" =~ ^[0-9]+$ ]] || exit 0
dir="${TMPDIR:-/tmp}"
[[ -z "${ORCH_RUN:-}" ]] || dir="${ORCH_PROJECT:-$PWD}/.orchiestra/runs/$ORCH_RUN/handoffs"
mark="$dir/.limit-warned-$sid"
if (( tokens < limit )); then rm -f "$mark" 2>/dev/null; exit 0; fi   # below limit (or compacted): re-arm
last="$(cat "$mark" 2>/dev/null)"; [[ "$last" =~ ^[0-9]+$ ]] || last=-1
(( last >= 0 && tokens < last + 10000 )) && exit 0
mkdir -p "$dir" 2>/dev/null && echo "$tokens" > "$mark" 2>/dev/null
jq -nc --arg m "Context limit reached: $tokens/$limit tokens. Follow your Context section now: write the handoff (worker: send \`handoff <path>\` and stop; orchestrator: compact)." \
  '{hookSpecificOutput:{hookEventName:"PostToolUse",additionalContext:$m}}' 2>/dev/null
exit 0
