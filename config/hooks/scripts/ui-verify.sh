#!/usr/bin/env bash
# ui-verify.sh (no arguments; cwd = the worktree to verify)
# Runs the `## UI verification` steps of the epic's epic.md, once per epic. Skips unless ORCH_RUN is set, ORCH_TASK=epic,
# the frontmatter says `ui-verify: on` and the section has steps.
# The app is started here (ui-verify.start.compose-service or .command), polled at ui-verify.health-url and stopped on every
# exit; a health URL that answers before the start is refused, so another stack is never verified.
# Steps run through agent-browser in the session orch-<run>-epic (`open /path` is prefixed with ui-verify.base-url); a failed
# step, an error-level console message or a page error fails. Evidence: <paths.state>/<run>/evidence/ui-verify/epic/.
# A host that forbids the Chrome sandbox needs AGENT_BROWSER_ARGS=--no-sandbox in the environment; never set here.
# Exit: 0 pass or skip, 1 verification or config failure, 2 usage or internal, 69 environment failure.
#
# Section: empty, `none`, or exactly one fenced block. In the block, one step per line:
#   agent-browser <subcommand> [args]   # optional comment
# Blank lines and lines starting with `#` are ignored. Words may be quoted; no step goes through a shell, and the characters
# ; | & $ ` < > ( ) \ are refused outside comments.
# Allowed subcommands: open click fill press wait snapshot get is console errors (`get cdp-url` is refused).
# Allowed flags (any other word starting with `-` is refused, e.g. --session, --config, -p):
# -i -c -d -s --json --clear --text --timeout, and --state only as `wait <sel> --state visible|hidden|attached|detached`.
# {{ui-user}} and {{ui-password}} inside a word are replaced with ui-verify.credentials.user/.password when that step runs,
# one argument each; a step that uses one with no value configured fails before anything starts. Every such value is
# written as *** in the runner's output and in the evidence text files.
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

setting() { jq -r ".\"ui-verify\"$1 // empty" <<<"$cfg"; }
base_url="$(setting '."base-url"')"
cred_user="$(setting '.credentials.user')"; cred_pass="$(setting '.credentials.password')"

meta='[;|&$`<>()\]'
steps=(); step_nrs=()
for entry in "${lines[@]}"; do
  nr="${entry%% *}"; line="${entry#* }"
  [[ -n "$line" && "$line" != '#'* ]] || continue # blank or comment line
  line="${line%%[[:space:]]#[[:space:]]*}"; line="${line%[[:space:]]#}"
  [[ ! "$line" =~ $meta ]] || bad "$nr" "shell metacharacter in step"
  if [[ "$line" == *"{{ui-user}}"* && -z "$cred_user" ]]; then
    bad "$nr" "uses {{ui-user}}, but ui-verify.credentials.user is not set"
  fi
  if [[ "$line" == *"{{ui-password}}"* && -z "$cred_pass" ]]; then
    bad "$nr" "uses {{ui-password}}, but ui-verify.credentials.password is not set"
  fi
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
  if [[ "$sub" == open && -z "$base_url" ]]; then
    for word in "${words[@]:2}"; do
      [[ "$word" != /* ]] || bad "$nr" "ui-verify.base-url is not set, so 'open' needs an absolute http(s) URL"
    done
  fi
  steps+=("$line"); step_nrs+=("$nr")
done
(( ${#steps[@]} )) || bad "${blocks[0]}" "the fenced block has no step"

session="orch-${ORCH_RUN,,}-${ORCH_TASK,,}"; session="${session//[^a-z0-9_-]/-}"
install="npm install -g agent-browser && agent-browser install --with-deps"
ab_pid=""; daemon_pid=""
ab() { # ab <output file> <args>...: one agent-browser call in this run's session, output appended
  local out="$1" rc=0; shift
  # in the background, so `wait` lets a signal trap run at once; 9>&- keeps the browser daemon off the docker lock
  agent-browser --session "$session" "$@" </dev/null >>"$out" 2>&1 9>&- &
  ab_pid=$!
  wait "$ab_pid" || rc=$?
  ab_pid=""
  redact_file "$out"
  return "$rc"
}
# one word with its placeholders replaced, in one pass so a value is never scanned again; result in $sw_out
subst_word() {
  local rest="$1" before
  sw_out=""
  while [[ "$rest" == *"{{ui-"* ]]; do
    before="${rest%%"{{ui-"*}"
    sw_out+="$before"; rest="${rest:${#before}}"
    if [[ "$rest" == "{{ui-user}}"* ]]; then sw_out+="$cred_user"; rest="${rest:11}"
    elif [[ "$rest" == "{{ui-password}}"* ]]; then sw_out+="$cred_pass"; rest="${rest:15}"
    else sw_out+="{{ui-"; rest="${rest:5}"
    fi
  done
  sw_out+="$rest"
}
# rewrites a text file with each credential value replaced by ***; literal match (awk index), binary files are skipped
redact_file() {
  local f="$1" tmp="$1.redact"
  [[ -f "$f" ]] || return 0
  grep -qI . "$f" 2>/dev/null || return 0
  R_USER="$cred_user" R_PASS="$cred_pass" awk '
    function hide(s, v,   out, i) {
      if (v == "") return s
      out = ""
      while ((i = index(s, v)) > 0) { out = out substr(s, 1, i - 1) "***"; s = substr(s, i + length(v)) }
      return out s
    }
    { print hide(hide($0, ENVIRON["R_PASS"]), ENVIRON["R_USER"]) }' "$f" >"$tmp" && cat -- "$tmp" >"$f"
  rm -f -- "$tmp"
  return 0
}
redact_evidence() { # every text file the run left under the evidence folder
  local f
  while IFS= read -r -d '' f; do redact_file "$f"; done < <(find "$ev" -type f -print0)
}
close_browser() { timeout 30 agent-browser --session "$session" close </dev/null >/dev/null 2>&1 9>&-; }
# the daemon serves one command at a time, so `close` would wait behind an interrupted one. It leads its own process session,
# which holds the browser too; TERM is not honoured while busy, and killing the daemon alone orphans the browser.
kill_daemon() {
  [[ -n "$daemon_pid" ]] || return 0
  pkill -KILL -s "$daemon_pid" 2>/dev/null || true
  kill -KILL "$daemon_pid" 2>/dev/null || true
}
shot() { ab "$log" screenshot "$ev/$1.png" || echo "ui-verify: warning: could not save $1.png" >&2; }

# writes $ev/<console|errors>.txt from the session's --json output, one line per jq result; non-zero if unreadable
collect() { # collect <console|errors> <jq filter on .data>
  local raw="$ev/.$1.json" rc=0
  ab "$raw" "$1" --json || rc=1
  # -R and fromjson?: stderr lines share the file
  jq -Rrn "first(inputs | fromjson? | select(.success == true)) // error(\"no result\") | .data | $2" \
    "$raw" >"$ev/$1.txt" || rc=1
  rm -f -- "$raw"
  redact_file "$ev/$1.txt"
  return "$rc"
}

run_steps() {
  local i j n rc w failed=0
  local -a args call
  for i in "${!steps[@]}"; do
    n=$(( i + 1 ))
    tokenise "${steps[i]}"
    args=("${words[@]:1}") # placeholder form: this is what is logged and shown
    if [[ "${args[0]}" == open ]]; then
      for (( j = 1; j < ${#args[@]}; j++ )); do
        [[ "${args[j]}" != /* ]] || args[j]="${base_url%/}${args[j]}"
      done
    fi
    call=()
    for w in "${args[@]}"; do subst_word "$w"; call+=("$sw_out"); done
    printf '== step %d: agent-browser %s\n' "$n" "${args[*]@Q}" >>"$log"
    rc=0; ab "$log" "${call[@]}" || rc=$?
    printf 'exit=%d\n' "$rc" >>"$log"
    shot "$(printf '%02d' "$n")-${args[0]}"
    if (( rc )); then
      echo "ui-verify: step $n failed (exit $rc), $file line ${step_nrs[i]}: ${steps[i]}" >&2
      # this step's redacted output, for diagnosis
      awk -v h="== step $n:" 'index($0, h) == 1 { p = 1 } p { print } p && /^exit=/ { exit }' "$log" >&2
      failed=1; break
    fi
  done
  shot final

  # an unreadable log fails too: errors could be hidden in it
  if ! collect console '.messages[] | "[\(.type)] \(.text)"'; then
    echo "ui-verify: could not read the browser console" >&2; failed=1
  elif grep '^\[error\] ' "$ev/console.txt" >&2; then
    echo "ui-verify: error-level console message (see console.txt)" >&2; failed=1
  fi
  if ! collect errors '.errors[] | .text'; then
    echo "ui-verify: could not read the page errors" >&2; failed=1
  elif [[ -s "$ev/errors.txt" ]]; then
    cat "$ev/errors.txt" >&2
    echo "ui-verify: page error (see errors.txt)" >&2; failed=1
  fi
  (( failed == 0 )) || exit 1
  echo "ui-verify: passed: ${#steps[@]} step(s)"
}

health_url="$(setting '."health-url"')"
service="$(setting '.start."compose-service"')"
start_cmd="$(setting '.start.command')"
timeout_s="$(setting '."health-timeout-s"')"; timeout_s="${timeout_s:-120}"
[[ -n "$health_url" ]] || fail "ui-verify.health-url is not set"
[[ -n "$service" || -n "$start_cmd" ]] || fail "ui-verify.start is not set: give compose-service or command"
[[ -z "$service" || -z "$start_cmd" ]] || fail "ui-verify.start has both compose-service and command: give only one"
[[ "$timeout_s" =~ ^[1-9][0-9]*$ ]] || fail "ui-verify.health-timeout-s must be a positive whole number of seconds"
command -v curl >/dev/null || die "curl not found"
if ! command -v agent-browser >/dev/null; then
  echo "ui-verify: environment failure: agent-browser not found on PATH" >&2
  echo "ui-verify: install: $install" >&2
  exit 69
fi

# any HTTP response counts: whatever answers now was not started by this run
if curl -s -g -o /dev/null --max-time 5 --url "$health_url"; then
  echo "ui-verify: environment failure: $health_url already answers before start" >&2
  exit 69
fi

app_pid=""; cproj=""; browser=""
stop_group() { # TERM the command's process group, KILL what is left after 10 s
  # the plain pid covers a signal that arrives before setsid has made the group
  kill -TERM -- "-$app_pid" 2>/dev/null || kill -TERM "$app_pid" 2>/dev/null || return 0
  for (( i = 0; i < 100; i++ )); do
    kill -0 -- "-$app_pid" 2>/dev/null || return 0
    sleep 0.1
  done
  kill -KILL -- "-$app_pid" 2>/dev/null || ! kill -0 -- "-$app_pid" 2>/dev/null
}
cleanup() { # closes the browser, then stops only what this run started; keeps the exit code
  local rc=$?
  trap - EXIT; trap '' INT TERM HUP PIPE
  if [[ -n "$ab_pid" ]]; then # a signal interrupted this call
    kill "$ab_pid" 2>/dev/null || true
    kill_daemon
  fi
  if [[ -n "$browser" ]] && ! close_browser; then
    echo "ui-verify: warning: could not close the browser session $session" >&2
    kill_daemon
  fi
  if [[ -n "$app_pid" ]]; then
    stop_group || echo "ui-verify: warning: could not stop the app (process group $app_pid)" >&2
  fi
  if [[ -n "$cproj" ]]; then # never -v: volumes stay
    [[ -z "${ev:-}" || ! -d "$ev" ]] || docker compose -p "$cproj" logs --no-color >"$ev/app.log" 2>&1 || true
    docker compose -p "$cproj" down --remove-orphans ||
      echo "ui-verify: warning: 'docker compose -p $cproj down' failed" >&2
  fi
  if [[ -n "${ev:-}" && -d "$ev" ]]; then # last, so the app's log is final: raw JSON may hold escaped values
    rm -f -- "$ev/.console.json" "$ev/.errors.json"
    redact_evidence || true
  fi
  exit "$rc"
}
# fixed codes: $? in a signal trap is the last command's status, often 0
trap cleanup EXIT; trap 'exit 129' HUP; trap 'exit 130' INT; trap 'exit 143' TERM

ev="$(realpath -m -- "$run_dir/evidence/ui-verify/epic")"
mkdir -p "$ev" && rm -f -- "$ev"/* "$ev"/.[!.]* || die "cannot prepare the evidence directory $ev"
log="$ev/steps.log"

# launch the browser before the app, from a fresh session: a host that cannot is an environment problem
browser=1
close_browser || true
if ! ab "$log" get url; then
  reason="$(grep -m1 . "$log" || true)"
  echo "ui-verify: environment failure: agent-browser cannot launch a browser: ${reason:-no output}" >&2
  echo "ui-verify: install: $install" >&2
  ! grep -qi sandbox "$log" || echo "ui-verify: if this host forbids the Chrome sandbox, set AGENT_BROWSER_ARGS=--no-sandbox" >&2
  exit 69
fi
daemon_pid="$(timeout 10 agent-browser --session "$session" session info --json 2>/dev/null 9>&- |
  jq -Rr 'fromjson? | .data.pid // empty' || true)"
[[ "$daemon_pid" =~ ^[1-9][0-9]*$ ]] || daemon_pid=""
: >"$log"
echo "ui-verify: evidence: $ev"

if [[ -n "$service" ]]; then
  command -v docker >/dev/null || die "docker not found"
  # under the docker lock the caller names the project; else the same name run-project-check.sh would give it
  name="$session"
  [[ -z "${ORCH_DOCKER_LOCK_HELD:-}" ]] || name="${COMPOSE_PROJECT_NAME:-$name}"
  cproj="$name" # set before `up`, so a failed or interrupted start is taken down too
  docker compose -p "$cproj" up -d "$service" || fail "ui-verify.start.compose-service: 'docker compose up' failed for '$service'"
else
  command -v setsid >/dev/null || die "setsid not found"
  app_log="$ev/app.log"
  setsid bash -c "$start_cmd" </dev/null >"$app_log" 2>&1 9>&- &
  app_pid=$!
fi

deadline=$(( SECONDS + timeout_s ))
until curl -fsS -g -o /dev/null --max-time 5 --url "$health_url" 2>/dev/null; do
  (( SECONDS < deadline )) || fail "health check timed out after $timeout_s s: $health_url"
  sleep 1
done

run_steps
