---
reviewer: review-<id>        # or `summary` for the aggregated report
run: i-YYYYMMDD-HHMM-slug
task: T-NNN                  # or `epic`
scope: task                  # task | fixed-findings | epic
base-ref: <git sha>            # task: tasks.<T>.base-ref (diff taken in the task worktree); epic: run-base
verdict: pass                # pass | fail  (fail iff open blocker or major)
counts: blocker=0, major=0, minor=0, nit=0
---
<!-- File: reviews/<task>-<reviewer>.md; re-review round n: reviews/<task>-<reviewer>-r<n>.md;
     summary: reviews/<task>-summary.md (epic: reviews/final-summary.md) -->
# Review: <reviewer> — <task>

## Summary
<!-- <= 5 lines: what was reviewed (files, lines changed), overall judgement. -->

## Findings
<!-- One block per finding. Id = <reviewer-short>-<n> (summary keeps original ids).
     Findings without evidence are invalid (policies/review.yaml aggregation.evidence). -->
### SEC-1 · blocker · <short title>
- Location: `path/to/file.ts:42-48`
- Evidence: <quoted code or reproduction steps>
- Problem: <what is wrong and its concrete consequence>
- Fix: <the smallest change that resolves it>
- Acceptance criterion: <AC id affected, or none>
- Reviewers: <summary only: all reviewers that reported it>
- Status: open            # open | fixed | not-fixed | disputed (set by re-review)

## Checked and fine
<!-- Checklist items examined with no finding (one line each) — proves coverage. -->

## Follow-ups
<!-- minor/nit findings that do not block; summary report collects them for the epic. -->

## Dropped
<!-- summary only: findings removed by dedupe or for missing evidence, with reason. -->
