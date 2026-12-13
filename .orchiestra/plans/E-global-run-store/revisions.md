# Revisions — E-global-run-store

| cycle | task | finding/feedback | change |
|---|---|---|---|
| 1 | epic | E2 warn: T-004 probe differs from plan P-1 | Substitution and reason stated in Decisions (V-1) and Risks; probe method unchanged |
| 1 | T-003 | T3 warn: AC-1 exit code and AC-2 `--dry-run` not observed | AC-1 captures doctor's exit code (without `PIPESTATUS`, which zsh lacks); AC-2 runs `--dry-run` and lists the dir |
| 1 | T-004 | T3 fail: AC-1, AC-2 verify were prose | `SCRATCH`/`PROBE <mode> [flags]` functions defined; exact commands; AC-2 split into AC-2 (no denial), AC-3 (`auto` fix), AC-4 (`acceptEdits` fix) |
| 1 | T-005 | T3 fail: AC-1 selection command not stated | Exact `jq` command in Implementation notes; AC-1 verify is a full shell line with fixtures |
| 1 | T-005 | T9 warn: AC-2 grep did not check the rules | Three required phrases listed; verify prints both steps and reports any missing phrase |
| 1 | T-007 | T3 fail: AC-4 checksum check was prose, report not checked | `INV`/`SUMS` functions and two exact calls with `diff` and `test -s` on the report. "After" reads moved runs from the store and unmoved ones in place, so skips and conflicts do not show as differences |

Not run: the new verify snippets (T-003, T-004, T-005, T-007) were not executed. A smoke test on throwaway data was attempted and the Bash permission was denied.
