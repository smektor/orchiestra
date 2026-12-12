# agent-browser CLI contract (T-001)

Observed on this host with the tool itself; nothing below is taken from the README without a run. Version under test: **agent-browser 0.45.0** (`agent-browser --version`). Browser under test: Chrome 159.0.8154.59 (headless).

## Install

- `npm install -g agent-browser` (user-level Node 22.22.3 via asdf, no sudo) → `added 2 packages`, exit 0. Binary: `~/.asdf/installs/nodejs/22.22.3/bin/agent-browser`.
- `agent-browser install` → downloads Chrome for Testing to `~/.agent-browser/browsers/chrome-159.0.8154.59`, prints `✓ Chrome 159.0.8154.59 installed successfully`, exit 0. It prints a hint to run `agent-browser install --with-deps` if shared-library errors appear.
- `agent-browser install --with-deps` (Linux system libraries): **not run** here. Per `agent-browser install --help`, it runs the package manager directly as root and uses `sudo` otherwise, so it needs root for this host.
- Headless by default: the launched process is `chrome --headless=new`; `--headed` shows a window.
- **Launch workaround needed on this host:** without it, `open` fails with exit 1: `Auto-launch failed: Chrome exited early ... No usable sandbox!` (Chromium reports AppArmor restrictions on unprivileged user namespaces). Passing `--args "--no-sandbox"` or `AGENT_BROWSER_ARGS=--no-sandbox` launches normally. This is a host-level setting; the runner must decide when to pass it.
- Browser missing or unusable: `--executable-path /nonexistent/chrome open <url>` → `✗ Auto-launch failed: Failed to launch Chrome at "/nonexistent/chrome": No such file or directory (os error 2)`, exit 1. With `HOME` pointed at an empty temporary directory, the first command instead printed `✗ Failed to read: Resource temporarily unavailable (os error 11) ...` and exit 1; the cause was not determined, so do not rely on that message to detect a missing browser.

## Commands

Syntax (all verified in the transcript below):

- Global flag: `agent-browser --session <name> <command> [args]`. Every verified run put `--session` before the command.
- `open <url>`: prints `✓ <title>` and the URL, exit 0. Launches the browser if none runs. An HTTP 404 page still exits 0 (`✓ Error response`). An unreachable host fails: `✗ Navigation failed: net::ERR_CONNECTION_REFUSED`, exit 1.
- `snapshot -i`: one line per interactive element, `- <role> "<name>" [ref=eN]`. `-i --json` returns JSON.
- `click <selector|@ref>`: `✓ Done`, exit 0. Missing element: `✗ Element not found: <sel>`, exit 1.
- `fill <selector|@ref> <text>`: a text input → `✓ Done`, exit 0. On a checkbox → `✗ not_editable: ... use check or uncheck`, exit 1.
- `press <key>`: `✓ Done`, exit 0 (`press Tab` observed).
- `wait <selector>`, `wait <ms>`, `wait --text <text>`, `wait --state visible|hidden` (selector only), `wait --fn <js>`, all with `--timeout <ms>` (default 25000 ms observed). Success: `✓ Done` (or the value, for `--text`/`--fn`), exit 0. Timeout: `✗ Wait timed out after <n>ms`, exit 1.
- `get text|title|url|count|cdp-url [selector]`: prints the value, exit 0. `get text` on a missing element → `Element not found`, exit 1. `get count` on no match prints `0`, exit 0.
- `is visible|checked|enabled <selector>`: prints `true` or `false`, exit 0 for both. A missing element → `Element not found`, exit 1.
- `find role <role> <action> --name <n>`, `find text <t> <action>`, and `find label|placeholder|alt|title|testid|first|last|nth ...`: valid actions are `click, fill, check, hover, text` (`find text ... is visible` → `Unknown action 'is' for find`, exit 1). No match → `No element found: ...`, exit 1.
- `console [--json] [--clear]`: one line per message, `[log] <text>` / `[error] <text>`; `--json` gives `data.messages[]` with `type` and `text`.
- `errors [--json] [--clear]`: uncaught page exceptions, `✗ Error: <message>` plus the stack; `--json` gives `data.errors[]` with `text`, `line`, `column`, `url`.
- `screenshot <path>`: `✓ Screenshot saved to <path>`, exit 0.
- `close` (aliases `quit`, `exit`): `✓ Browser closed`, exit 0. Also exit 0 for a session that was never opened and for a second `close`. A command sent after `close` launches a new browser on `about:blank` (observed with `get url`).
- `session` prints the current session name; `session list` prints `Active sessions:` and each name, or `No active sessions`.
- Unknown command: `Unknown command: <x>`, exit 1. A bare `agent-browser --session <n>` prints the help text and exits **0**.

## Exit codes

| Form | Met | Not met |
| --- | --- | --- |
| `wait <sel> --state visible --timeout <ms>` | exit 0 `✓ Done` | exit 1 (timeout) |
| `wait <sel> --state hidden --timeout <ms>` | exit 0 `✓ Done` | exit 1 (timeout) |
| `wait --text "<text>" --timeout <ms>` | exit 0, prints the text | exit 1 (timeout) |
| `get text <sel>` | exit 0 | exit 1 only when the element is missing; exit 0 with any text, so it is not a content assertion |
| `is visible|checked|enabled <sel>` | exit 0 in both cases, prints `true`/`false` | exit 1 only when the element is missing. **Not usable as an assertion.** |
| `click`, `fill`, `press`, `open` | exit 0 | exit 1 (element not found, not_editable, navigation failed; no `press` failure was observed) |

Assertion forms usable by the runner (non-zero when unmet): `wait <sel> --state visible|hidden --timeout <ms>` and `wait --text "<text>" --timeout <ms>`. `wait --fn` was not tested for the unmet case, and it is rejected below.

## Console and errors

- `console` shows `console.log` and `console.error` as `[log]` and `[error]` lines. `console.error('probe console.error line')` appeared as `[error] probe console.error line`.
- `errors` shows only uncaught exceptions. The same page's `console.error` did **not** appear in `errors`, so do not treat `errors` as an error-level filter.
- Error-level messages: use `console --json` and filter `type == "error"`. The text form has no level filter.
- `--clear` on either command prints `✓ Console log cleared` / `✓ Page errors cleared`.

## Allow-list

- open
- click
- fill
- press
- wait
- snapshot
- get
- is
- console
- errors

`get cdp-url` is not allowed in UI steps: it prints the address that controls the browser.

The runner closes the session itself after the UI steps (`close`), so `close` is not a UI step.

## Rejected flags

- --fn — `wait --fn` runs a JavaScript expression in the page (observed).
- --session — chooses the session; the runner sets it, UI steps may not change it.
- --engine — chooses the browser engine (chrome or firefox).
- --executable-path — chooses the browser binary.
- --cdp — attaches to another browser over CDP.
- --auto-connect — attaches to an existing browser.
- --profile — reuses or writes a Chrome profile directory.
- --session-name — persistence key for session state.
- --state — loads saved cookies and storage from a JSON file.
- --init-script — runs a script before navigation.
- --args — changes browser launch arguments (the host workaround is set by the runner, not by steps).
- --allow-file-access — lets pages read local files.
- --screenshot-dir — writes screenshot files to a directory.

## Transcript

Commands run against a temporary static site (`index.html` with `console.error` and one uncaught error, `page2.html` with a checkbox and hidden element) served by `python3 -m http.server 8765` from a temporary directory. Generated by `verify.sh` in the scratchpad; every command prints its output and `exit=<n>`.

```text
# agent-browser 0.45.0; Chrome 159.0.8154.59 headless; pages served by python3 -m http.server 8765 from a temp dir
# steps with AGENT_BROWSER_ARGS=--no-sandbox are the launch workaround for this host

$ env -u AGENT_BROWSER_ARGS agent-browser --session t001final close
✓ Browser closed
exit=0

$ env -u AGENT_BROWSER_ARGS agent-browser --session t001final open http://127.0.0.1:8765/index.html
✗ Auto-launch failed: Chrome exited early (exit code: unknown) without writing DevToolsActivePort
(also tried parsing stderr) Chrome exited before providing DevTools URL
Chrome stderr:
  [2997094:2997094:1212/201204.813150:FATAL:content/browser/zygote_host/zygote_host_impl_linux.cc:145] No usable sandbox! If you are running on Ubuntu 23.10+ or another Linux distro that has disabled unprivileged user namespaces with AppArmor, see https://chromium.googlesource.com/chromium/src/+/main/docs/security/apparmor-userns-restrictions.md. Otherwise see https://chromium.googlesource.com/chromium/src/+/main/docs/linux/suid_sandbox_development.md for more information on developing with the (older) SUID sandbox. If you want to live dangerously and need an immediate workaround, you can try using --no-sandbox.
Hint: try --args "--no-sandbox" (required in containers, VMs, and some Linux setups)
exit=1

$ env AGENT_BROWSER_ARGS=--no-sandbox agent-browser --session t001final open http://127.0.0.1:8765/index.html
[agent-browser] launched browser
✓ T-001 probe
  http://127.0.0.1:8765/index.html
exit=0

$ env AGENT_BROWSER_ARGS=--no-sandbox agent-browser --session t001final snapshot -i
- heading "Probe page" [level=1, ref=e1]
- button "Go" [ref=e2]
- textbox "Name" [ref=e3]
exit=0

$ env AGENT_BROWSER_ARGS=--no-sandbox agent-browser --session t001final get title
T-001 probe
exit=0

$ env AGENT_BROWSER_ARGS=--no-sandbox agent-browser --session t001final get text #out
idle
exit=0

$ env AGENT_BROWSER_ARGS=--no-sandbox agent-browser --session t001final click #go
✓ Done
exit=0

$ env AGENT_BROWSER_ARGS=--no-sandbox agent-browser --session t001final get text #out
clicked
exit=0

$ env AGENT_BROWSER_ARGS=--no-sandbox agent-browser --session t001final is visible #out
true
exit=0

$ env AGENT_BROWSER_ARGS=--no-sandbox agent-browser --session t001final console
[log] probe log line
[error] probe console.error line
exit=0

$ env AGENT_BROWSER_ARGS=--no-sandbox agent-browser --session t001final errors
✗ Error: probe uncaught error
    at http://127.0.0.1:8765/index.html:11:30
exit=0

$ env AGENT_BROWSER_ARGS=--no-sandbox agent-browser --session t001final get text #missing
✗ Element not found: #missing. Verify the selector, role, or name is correct and the element exists in the DOM.
exit=1

$ env AGENT_BROWSER_ARGS=--no-sandbox agent-browser --session t001final wait --text never-here --timeout 2000
✗ Wait timed out after 2000ms
exit=1

$ env AGENT_BROWSER_ARGS=--no-sandbox agent-browser --session t001final is checked #missing
✗ Element not found: #missing. Verify the selector, role, or name is correct and the element exists in the DOM.
exit=1

$ env AGENT_BROWSER_ARGS=--no-sandbox agent-browser --session t001final open http://127.0.0.1:8765/page2.html
✓ T-001 page2
  http://127.0.0.1:8765/page2.html
exit=0

$ env AGENT_BROWSER_ARGS=--no-sandbox agent-browser --session t001final is checked #cb
false
exit=0

$ env AGENT_BROWSER_ARGS=--no-sandbox agent-browser --session t001final is visible #hidden
false
exit=0

$ env AGENT_BROWSER_ARGS=--no-sandbox agent-browser --session t001final wait --text shown text --timeout 2000
shown text
exit=0

$ env AGENT_BROWSER_ARGS=--no-sandbox agent-browser --session t001final wait #hidden --state visible --timeout 2000
✗ Wait timed out after 2000ms
exit=1

$ env AGENT_BROWSER_ARGS=--no-sandbox agent-browser --session t001final wait #hidden --state hidden --timeout 2000
✓ Done
exit=0

$ env AGENT_BROWSER_ARGS=--no-sandbox agent-browser --session t001final wait #shown --timeout 2000
✓ Done
exit=0

$ env AGENT_BROWSER_ARGS=--no-sandbox agent-browser --session t001final wait --fn document.readyState === 'complete' --timeout 3000
true
exit=0

$ env AGENT_BROWSER_ARGS=--no-sandbox agent-browser --session t001final fill #cb x
✗ not_editable: Element #cb (<input type="checkbox">) cannot be filled; use check or uncheck
exit=1

$ env AGENT_BROWSER_ARGS=--no-sandbox agent-browser --session t001final open http://127.0.0.1:8799/nothing-listening
✗ Navigation failed: net::ERR_CONNECTION_REFUSED
exit=1

$ env AGENT_BROWSER_ARGS=--no-sandbox agent-browser --session t001final open http://127.0.0.1:8765/no-such-page.html
✓ Error response
  http://127.0.0.1:8765/no-such-page.html
exit=0

$ env AGENT_BROWSER_ARGS=--no-sandbox agent-browser --session t001final screenshot /tmp/claude-1000/s/373504931330/scratchpad/page2.png
✓ Screenshot saved to /tmp/claude-1000/s/373504931330/scratchpad/page2.png
exit=0

$ env AGENT_BROWSER_ARGS=--no-sandbox agent-browser --session t001final bogus-command
Unknown command: bogus-command
exit=1

$ env AGENT_BROWSER_ARGS=--no-sandbox agent-browser --session t001final close
✓ Browser closed
exit=0

$ env AGENT_BROWSER_ARGS=--no-sandbox agent-browser --session t001final close
✓ Browser closed
exit=0

$ agent-browser --session t001final-nobrowser --executable-path /nonexistent/chrome open http://127.0.0.1:8765/page2.html
✗ Auto-launch failed: Failed to launch Chrome at "/nonexistent/chrome": No such file or directory (os error 2)
exit=1

```

Second run, same versions and `AGENT_BROWSER_ARGS=--no-sandbox` (not repeated on each line), against a similar temporary page (heading, `Go` button, `Name` input, image, two list items, the same `console.error` and uncaught error).

```text
$ agent-browser --session t001fix open http://127.0.0.1:56235/index.html
[agent-browser] launched browser
✓ T-001 fix probe
  http://127.0.0.1:56235/index.html
exit=0

$ agent-browser --session t001fix snapshot -i
- heading "Probe page" [level=1, ref=e1]
- button "Go" [ref=e2]
- textbox "Name" [ref=e3]
exit=0

$ agent-browser --session t001fix snapshot -i --json
{"success":true,"data":{"lifecycle":{"effectiveLaunch":{"browserLaunched":true,"engine":"chrome","launchHash":5987913417400401602},"launched":false,"relaunchedBrowser":false,"restartedBackground":false,"restoreStatus":"not_configured","reused":true,"saveStatus":"not_attempted"},"origin":"http://127.0.0.1:56235/index.html","refs":{"e1":{"name":"Probe page","role":"heading"},"e2":{"name":"Go","role":"button"},"e3":{"name":"Name","role":"textbox"}},"removedRefs":[],"snapshot":"- heading \"Probe page\" [level=1, ref=e1]\n- button \"Go\" [ref=e2]\n- textbox \"Name\" [ref=e3]"},"error":null}
exit=0

$ agent-browser --session t001fix fill #name Ada
✓ Done
exit=0

$ agent-browser --session t001fix fill @e3 Ada
✓ Done
exit=0

$ agent-browser --session t001fix press Tab
✓ Done
exit=0

$ agent-browser --session t001fix click @e2
✓ Done
exit=0

$ agent-browser --session t001fix wait 200
✓ Done
exit=0

$ agent-browser --session t001fix wait --text clicked --timeout 2000
clicked
exit=0

$ agent-browser --session t001fix wait #go --state hidden --timeout 2000
✗ Wait timed out after 2000ms
exit=1

$ agent-browser --session t001fix wait #missing
✗ Wait timed out after 25000ms
exit=1

$ agent-browser --session t001fix get url
http://127.0.0.1:56235/index.html
exit=0

$ agent-browser --session t001fix get count li
2
exit=0

$ agent-browser --session t001fix get count #missing
0
exit=0

$ agent-browser --session t001fix get cdp-url
ws://127.0.0.1:39605/devtools/browser/6d051199-26b8-412e-b961-186df6dafbcd
exit=0

$ agent-browser --session t001fix is enabled #go
true
exit=0

$ agent-browser --session t001fix find role button click --name Go
✓ Done
exit=0

$ agent-browser --session t001fix find text Go click
✓ Done
exit=0

$ agent-browser --session t001fix find label Name fill Ada
✓ Done
exit=0

$ agent-browser --session t001fix find placeholder Your name fill Ada
✓ Done
exit=0

$ agent-browser --session t001fix find alt Logo click
✓ Done
exit=0

$ agent-browser --session t001fix find title Go title hover
✓ Done
exit=0

$ agent-browser --session t001fix find testid go-id text
Go
exit=0

$ agent-browser --session t001fix find first li text
one
exit=0

$ agent-browser --session t001fix find last li text
two
exit=0

$ agent-browser --session t001fix find nth 1 li text
two
exit=0

$ agent-browser --session t001fix find label Name check
✗ not_checkable: Element <input type="text"> is not a checkbox, radio or element with a checkbox-like role, so it cannot be checked
exit=1

$ agent-browser --session t001fix find text Go is visible
✗ Unknown action 'is' for find. Valid actions: click, fill, check, hover, text.
exit=1

$ agent-browser --session t001fix find text never-here click
✗ No element found by text 'never-here'. Verify the selector, role, or name is correct and the element exists in the DOM.
exit=1

$ agent-browser --session t001fix console --json
{"success":true,"data":{"lifecycle":{"effectiveLaunch":{"browserLaunched":true,"engine":"chrome","launchHash":5987913417400401602},"launched":false,"relaunchedBrowser":false,"restartedBackground":false,"restoreStatus":"not_configured","reused":true,"saveStatus":"not_attempted"},"messages":[{"args":[{"type":"string","value":"probe log line"}],"text":"probe log line","type":"log"},{"args":[{"type":"string","value":"probe console.error line"}],"text":"probe console.error line","type":"error"}]},"error":null}
exit=0

$ agent-browser --session t001fix errors --json
{"success":true,"data":{"errors":[{"column":14,"line":9,"text":"Error: probe uncaught error\n    at http://127.0.0.1:56235/index.html:10:15","url":null}],"lifecycle":{"effectiveLaunch":{"browserLaunched":true,"engine":"chrome","launchHash":5987913417400401602},"launched":false,"relaunchedBrowser":false,"restartedBackground":false,"restoreStatus":"not_configured","reused":true,"saveStatus":"not_attempted"}},"error":null}
exit=0

$ agent-browser --session t001fix console --clear
✓ Console log cleared
exit=0

$ agent-browser --session t001fix errors --clear
✓ Page errors cleared
exit=0

$ agent-browser --session t001fix session
t001fix
exit=0

$ agent-browser --session t001fix session list
Active sessions:
→ t001fix
exit=0

$ agent-browser --session t001fix-never close
✓ Browser closed
exit=0

$ agent-browser --session t001fix quit
✓ Browser closed
exit=0

$ agent-browser --session t001fix get url
[agent-browser] launched browser
about:blank
exit=0

$ agent-browser --session t001fix exit
✓ Browser closed
exit=0

$ agent-browser --session t001fix session list
No active sessions
exit=0

$ agent-browser --session t001fix

agent-browser - fast browser automation CLI for AI agents

Usage: agent-browser <command> [args] [options]
[rest of help text cut]
exit=0

$ agent-browser --session t001fix close
✓ Browser closed
exit=0

$ agent-browser session list
No active sessions
exit=0

$ agent-browser --session t001fix open http://127.0.0.1:56235/index.html
[agent-browser] launched browser
✓ T-001 fix probe
  http://127.0.0.1:56235/index.html
exit=0

$ agent-browser --session t001fix click #missing
✗ Element not found: #missing. Verify the selector, role, or name is correct and the element exists in the DOM.
exit=1

$ agent-browser --session t001fix wait --text idle --state hidden --timeout 2000
--state can only be used with a selector wait
Usage: agent-browser wait <selector> --state <visible|hidden|attached|detached>
exit=1

$ agent-browser --session t001fix close
✓ Browser closed
exit=0
```
