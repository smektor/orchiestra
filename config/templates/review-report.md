---
skill: <skill-name>          # `final-reviewer` for the built-in epic acceptance review
step: s1                     # s<i>: index in review.task / review.final (final-reviewer: s0)
run: i-YYYYMMDD-HHMM-slug
task: T-NNN                  # or `epic`
scope: task                  # task | epic
round: 1                     # r<n>: n>1 only re-checks the previous round's blocker/major ids
base-ref: <git sha>            # task: tasks.<T>.base-ref (diff taken in the task worktree); epic: run-base
verdict: pass                # pass | fail  (fail iff open blocker or major)
counts: blocker=0, major=0, minor=0, nit=0
---
<!-- File: reviews/<task>-s<i>-<skill>.md; round n>1: reviews/<task>-s<i>-<skill>-r<n>.md;
     epic: reviews/epic-s<i>-<skill>[-r<n>].md; final-reviewer: reviews/epic-final-reviewer.md -->
# Review: <skill> — <task>

## Findings
<!-- One block per finding. Id = F-<n> (stable across rounds). Findings without file:line
     evidence are invalid (see agents/skill-reviewer.md rubric). -->
### F-1 · blocker · <short title>
- Location: `path/to/file.ts:42-48`
- Evidence: <quoted code or reproduction steps>
- Problem: <what is wrong and its concrete consequence>
- Fix: <the smallest change that resolves it>
- Acceptance criterion: <AC id affected, or none>
- Status: open            # open | fixed (set on re-check rounds)

## Follow-ups
<!-- minor/nit findings that do not block. -->

## Dropped
<!-- findings removed for missing evidence, with reason. -->
