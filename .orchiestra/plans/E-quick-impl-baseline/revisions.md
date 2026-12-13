# Revisions — E-quick-impl-baseline

| cycle | task | finding/feedback | change |
|---|---|---|---|
| 1 | T-002 | T3 fail: AC-1 grep matched the `baseline` worktree event under resume's `last events` | verify command drops the `last events` section before grep; AC-1 wording says so |
| 1 | T-005 | T3 fail: `;` in AC-2 and AC-3 discarded earlier assertion results | every assertion chained with `&&` (same fix applied to the `;` after the loop in AC-1) |
| 1 | T-001 | T8 warn: `ORCH_HOME` passthrough not in epic Scope or justified | kept; reason added to Implementation notes and passthrough listed in epic Scope (epic.md) |
| 2 | T-014 | T3 fail: AC-2 counted the worktree-create `hook` event logged under task `baseline`, so `-eq 3` could not pass | count only per-check events (`.data.id!=null`: lint, typecheck, test); AC wording says so |
| 3 | T-014 | T3 fail: AC-2 gate glob also matched `baseline-failing-<n>.decision.md`, so `-eq 1` could not pass | count only request files (`grep -vc "[.]decision[.]md$"`); dry-run on mock run data |
