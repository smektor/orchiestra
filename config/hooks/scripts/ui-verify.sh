#!/usr/bin/env bash
# ui-verify.sh (no arguments; cwd = the worktree to verify)
# Runs the `## UI verification` steps of the epic's epic.md, once per epic. Skips unless ORCH_RUN is set, ORCH_TASK=epic,
# the frontmatter says `ui-verify: on` and the section has steps.
# The app is started here (ui-verify.start.compose-service or .command), polled at ui-verify.health-url and stopped on every
# exit; a health URL that answers before the start is refused, so another stack is never verified.
# Exit: 0 pass or skip, 1 verification or config failure, 2 usage or internal, 69 environment failure.
#
# Section: empty, `none`, or exactly one fenced block. In the block, one step per line:
#   agent-browser <subcommand> [args]   # optional comment
# Blank lines and lines starting with `#` are ignored. Words may be quoted; no step goes through a shell, and the characters
# ; | & $ ` < > ( ) \ are refused outside comments.
# Allowed subcommands: open click fill press wait snapshot get is console errors (`get cdp-url` is refused).
# Allowed flags (any other word starting with `-` is refused, e.g. --session, --config, -p):
# -i -c -d -s --json --clear --text --timeout, and --state only as `wait <sel> --state visible|hidden|attached|detached`.
set -euo pipefail

# subcommands from agent-browser-cli.md (`## Allow-list`), which is not installed with this script; flags are an
# allow-list too, since a block list misses e.g. --config or --restore-check-fn
allowed=" open click fill press wait snapshot get is console errors "
flags=" -i -c -d -s --json --clear --text --timeout "

skip() { echo "ui-verify: skipped: $*"; exit 0; }
fail() { echo "ui-verify: $*" >&2; exit 1; }
die() { echo "ui-verify: $*" >&2; exit 2; }
# errors name the line, never quote it: a mistyped step may hold a secret
bad() { fail "$file line $1: $2"; }

(( $# == 0 )) || die "usage: ui-verify.sh (no arguments)"
[[ "${ORCH_TASK:-}" == epic ]] || skip "not an epic run (ORCH_TASK is not 'epic')"
[[ -n "${ORCH_RUN:-}" ]] || skip "not an epic run (ORCH_RUN is unset)"

here="$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")"
oc="$here/../../../scripts/orch-config"; [[ -x "$oc" ]] || oc="$(command -v orch-config || true)"
[[ -n "$oc" ]] || die "orch-config not found"
proj="${ORCH_PROJECT:-$PWD}"
cfg="$(cd "$proj" && "$oc" get orchiestra.json)" || die "cannot read orchiestra.json"
run_dir="$proj/$(jq -r '.paths.state // ".orchiestra/runs"' <<<"$cfg")/$ORCH_RUN"
plans="$proj/$(jq -r '.paths.plans // ".orchiestra/plans"' <<<"$cfg")"

epic="${ORCH_EPIC:-}"
if [[ -z "$epic" && -f "$run_dir/state.json" ]]; then
  epic="$(jq -r '.epic // empty' "$run_dir/state.json")" || fail "cannot read the epic id from $run_dir/state.json"
fi
[[ -n "$epic" ]] || fail "no epic id: ORCH_EPIC is unset and $run_dir/state.json has no .epic"
# the live plan first, so a mid-run edit is honoured; else the run's copy
file="$plans/$epic/epic.md"
[[ -f "$file" ]] || file="$run_dir/plans/epic.md"
[[ -f "$file" ]] || fail "epic file not found: neither $plans/$epic/epic.md nor $run_dir/plans/epic.md"

value="$(awk '{ sub(/\r$/, "") }
  NR == 1 { if ($0 != "---") exit; next }
  $0 == "---" { exit }
  sub(/^ui-verify:/, "") { sub(/[[:space:]]+#.*$/, ""); gsub(/^[[:space:]]+|[[:space:]]+$/, ""); print; exit }' "$file")"
case "$value" in
  on) ;;
  off) skip "ui-verify is off in $file" ;;
  '') skip "ui-verify is absent from $file" ;;
  *) fail "$file: ui-verify must be 'on' or 'off', got '$value'" ;;
esac

# records "<type> <line number> <text>": H section heading, F fence opened in it, S line inside a fence, P text outside,
# U unclosed fence or comment anywhere (it could hide the section)
records="$(awk '{ sub(/\r$/, "") }
  NR == 1 && $0 == "---" { fm = 1; next }
  fm { if ($0 == "---") fm = 0; next }
  !fence {
    if (comment) { i = index($0, "-->"); if (!i) next; $0 = substr($0, i + 3); comment = 0 }
    while ((i = index($0, "<!--")) && (j = index(substr($0, i + 4), "-->"))) $0 = substr($0, 1, i - 1) substr($0, i + j + 6)
    if ($0 ~ /^[[:space:]]*<!--/) { comment = NR; next }
    if ($0 ~ /^## /) { sec = ($0 ~ /^## UI verification[[:space:]]*$/); if (sec) print "H", NR; next }
    if ($0 ~ /^[[:space:]]*```+[^`]*$/) {
      match($0, /```+/); fence = RLENGTH; opened = NR; if (sec) print "F", NR; next
    }
    if (sec && NF) print "P", NR, $0
    next
  }
  /^[[:space:]]*```+[[:space:]]*$/ { match($0, /```+/); if (RLENGTH >= fence) { fence = 0; next } }
  sec { print "S", NR, $0 }
  END { if (fence) print "U", opened; else if (comment) print "U", comment }' "$file")"

heading=0; blocks=(); prose=(); lines=()
while read -r type nr text; do
  case "$type" in
    H) heading=1 ;;
    F) blocks+=("$nr") ;;
    P) prose+=("$nr $text") ;;
    S) lines+=("$nr $text") ;;
    U) bad "$nr" "unclosed fenced block or HTML comment" ;;
  esac
done <<<"$records"

(( heading )) || skip "no '## UI verification' section in $file"
if (( ${#blocks[@]} == 0 )); then
  (( ${#prose[@]} )) || skip "'## UI verification' is empty in $file"
  [[ ${#prose[@]} -gt 1 || "${prose[0]#* }" != none ]] || skip "'## UI verification' is none in $file"
fi
(( ${#prose[@]} == 0 )) || bad "${prose[0]%% *}" "text outside the fenced block (the section is 'none' or one fenced block)"
(( ${#blocks[@]} == 1 )) || bad "${blocks[1]}" "more than one fenced block"

# split a step into words like a shell would quote them, without a shell; non-zero on an unmatched quote
tokenise() {
  mapfile -d '' -t words < <(printf '%s\n' "$1" | xargs printf '%s\0' 2>/dev/null)
  wait $!
}

meta='[;|&$`<>()\]'
steps=()
for entry in "${lines[@]}"; do
  nr="${entry%% *}"; line="${entry#* }"
  [[ -n "$line" && "$line" != '#'* ]] || continue # blank or comment line
  line="${line%%[[:space:]]#[[:space:]]*}"; line="${line%[[:space:]]#}"
  [[ ! "$line" =~ $meta ]] || bad "$nr" "shell metacharacter in step"
  tokenise "$line" || bad "$nr" "unmatched quote"
  [[ "${words[0]:-}" == agent-browser ]] || bad "$nr" "a step must start with 'agent-browser'"
  sub="${words[1]:-}"
  [[ "$sub" =~ ^[a-z]+$ && "$allowed" == *" $sub "* ]] || bad "$nr" "subcommand is not allowed (allowed:$allowed)"
  for (( i = 2; i < ${#words[@]}; i++ )); do
    word="${words[i]}"; flag="${word%%=*}"
    [[ "$sub" != get || "$word" != cdp-url ]] || bad "$nr" "'get cdp-url' is not allowed"
    [[ "$word" == -* ]] || continue
    [[ "$flag" != *" "* && "$flags" == *" $flag "* ]] && continue
    # after `wait`, --state names an element state; anywhere else it loads a file
    [[ "$sub" == wait && "$word" == --state && "${words[i+1]:-}" =~ ^(visible|hidden|attached|detached)$ ]] ||
      bad "$nr" "flag is not allowed (allowed:$flags--state after wait)"
  done
  steps+=("$line")
done
(( ${#steps[@]} )) || bad "${blocks[0]}" "the fenced block has no step"

run_steps() {
  echo "ui-verify: step execution not implemented"
  return 2
}

setting() { jq -r ".\"ui-verify\"$1 // empty" <<<"$cfg"; }
health_url="$(setting '."health-url"')"
service="$(setting '.start."compose-service"')"
start_cmd="$(setting '.start.command')"
timeout_s="$(setting '."health-timeout-s"')"; timeout_s="${timeout_s:-120}"
[[ -n "$health_url" ]] || fail "ui-verify.health-url is not set"
[[ -n "$service" || -n "$start_cmd" ]] || fail "ui-verify.start is not set: give compose-service or command"
[[ -z "$service" || -z "$start_cmd" ]] || fail "ui-verify.start has both compose-service and command: give only one"
[[ "$timeout_s" =~ ^[1-9][0-9]*$ ]] || fail "ui-verify.health-timeout-s must be a positive whole number of seconds"
command -v curl >/dev/null || die "curl not found"

# any HTTP response counts: whatever answers now was not started by this run
if curl -s -g -o /dev/null --max-time 5 --url "$health_url"; then
  echo "ui-verify: environment failure: $health_url already answers before start" >&2
  exit 69
fi

app_pid=""; cproj=""
stop_group() { # TERM the command's process group, KILL what is left after 10 s
  # the plain pid covers a signal that arrives before setsid has made the group
  kill -TERM -- "-$app_pid" 2>/dev/null || kill -TERM "$app_pid" 2>/dev/null || return 0
  for (( i = 0; i < 100; i++ )); do
    kill -0 -- "-$app_pid" 2>/dev/null || return 0
    sleep 0.1
  done
  kill -KILL -- "-$app_pid" 2>/dev/null || ! kill -0 -- "-$app_pid" 2>/dev/null
}
stop_app() { # stops only what this run started; keeps the exit code
  local rc=$?
  trap - EXIT; trap '' INT TERM HUP PIPE
  if [[ -n "$app_pid" ]]; then
    stop_group || echo "ui-verify: warning: could not stop the app (process group $app_pid)" >&2
  fi
  if [[ -n "$cproj" ]]; then # never -v: volumes stay
    docker compose -p "$cproj" down --remove-orphans ||
      echo "ui-verify: warning: 'docker compose -p $cproj down' failed" >&2
  fi
  exit "$rc"
}
# fixed codes: $? in a signal trap is the last command's status, often 0
trap stop_app EXIT; trap 'exit 129' HUP; trap 'exit 130' INT; trap 'exit 143' TERM

if [[ -n "$service" ]]; then
  command -v docker >/dev/null || die "docker not found"
  # under the docker lock the caller names the project; else the same name run-project-check.sh would give it
  name="orch-${ORCH_RUN,,}-${ORCH_TASK,,}"; name="${name//[^a-z0-9_-]/-}"
  [[ -z "${ORCH_DOCKER_LOCK_HELD:-}" ]] || name="${COMPOSE_PROJECT_NAME:-$name}"
  cproj="$name" # set before `up`, so a failed or interrupted start is taken down too
  docker compose -p "$cproj" up -d "$service" || fail "ui-verify.start.compose-service: 'docker compose up' failed for '$service'"
else
  command -v setsid >/dev/null || die "setsid not found"
  app_log="$(mktemp "${TMPDIR:-/tmp}/ui-verify-app.XXXXXX")" || die "cannot create the app log file"
  setsid bash -c "$start_cmd" </dev/null >"$app_log" 2>&1 9>&- &
  app_pid=$!
  echo "ui-verify: app log: $app_log"
fi

deadline=$(( SECONDS + timeout_s ))
until curl -fsS -g -o /dev/null --max-time 5 --url "$health_url" 2>/dev/null; do
  (( SECONDS < deadline )) || fail "health check timed out after $timeout_s s: $health_url"
  sleep 1
done

run_steps
