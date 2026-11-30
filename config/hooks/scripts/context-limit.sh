#!/usr/bin/env bash
# context-limit.sh   — Claude Code PostToolUse hook (stdin JSON). Measures the session's real context size from the
# transcript and, at/over the agent's token limit, gives the agent the full handoff procedure (exact path + commands), so agent
# prompts only say "follow the hook". Silent otherwise; never fails the tool call.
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
if (( tokens < limit )); then rm -f "$mark" 2>/dev/null; exit 0; fi   # below limit (or respawned): re-arm
last="$(cat "$mark" 2>/dev/null)"; [[ "$last" =~ ^[0-9]+$ ]] || last=-1
(( last >= 0 && tokens < last + 10000 )) && exit 0
mkdir -p "$dir" 2>/dev/null && echo "$tokens" > "$mark" 2>/dev/null
base="$ORCH_ROLE${ORCH_TASK:+-$ORCH_TASK}"; n=1
while [[ -e "$dir/$base-$n.md" ]]; do n=$((n+1)); done
hp="$dir/$base-$n.md"; run="${ORCH_RUN:-<run>}"
msg="Context limit reached: $tokens/$limit tokens. Hand off now:
1. Finish only the step in progress so files stay consistent (no half-applied edit); start no new one. If that step is large, stop now and mark it partial.
2. Write $hp from \`orch-config get templates/handoff.md\` (max 80 lines; include the handoff contents your prompt lists).
3. orch-state event $run handoff --stage ${ORCH_STAGE:-<stage>} --agent $ORCH_ROLE${ORCH_TASK:+ --task $ORCH_TASK} --data '{\"handoff\":\"$hp\"}'
4. orch-report \"handoff $hp\" and stop. Never compact or continue in place; never report this as \`blocked\`."
jq -nc --arg m "$msg" '{hookSpecificOutput:{hookEventName:"PostToolUse",additionalContext:$m}}' 2>/dev/null
exit 0
