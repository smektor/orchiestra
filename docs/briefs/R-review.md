# Review — integrated orchiestra config (READ-ONLY: do not edit any file except your report)
Review the whole repo against overview.md (intent) and docs/architecture.md (contract). Focus on things that would break or mislead in a real run:
1. Cross-file consistency: stage ids, agent ids, output paths, state keys, event types, report message formats, template keys used by agents vs defined in templates — list every mismatch with file:line on both sides.
2. Scripts (bash): correctness bugs, quoting, set -e pitfalls, jq errors, idempotency of apply-system.sh managed settings merge, uninstall completeness, anything that writes outside the repo without --yes. You may run scripts only with --dry-run or against temp dirs under $TMPDIR / the scratchpad; never run apply-system.sh without --dry-run.
3. Decision policies: are rules evaluable literally by an LLM with the declared inputs? unreachable/contradictory rules, missing defaults, numbers that conflict across files.
4. Agent prompts: ambiguity that would make an agent improvise; missing stop conditions; context-hygiene gaps.
5. Requirements coverage vs the user's goals: system-level apply, per-project override, runtime-neutral (any LLM), herdr labels on every agent/subagent, predefined delegation/model/split/compaction algorithm, self-improvement.
Output docs/briefs/REVIEW.md: findings ranked blocker/major/minor with file:line, evidence and concrete fix; then a coverage table for point 5. Max ~150 lines.
