# REPORT — Slice B (implementation agents + reviewers)

## Files created
- config/agents/: implementation-orchestrator.md (142 lines), task-implementer.md, review-orchestrator.md,
  fix-agent.md, log-analyzer.md, final-reviewer.md
- config/reviewers/: review-architecture.md, review-security.md, review-performance.md,
  review-code-quality.md, review-tests.md (each ~95–100 lines: checklist, severity rubric,
  evidence requirement, "Do not report", output per templates/review-report.md, read-only rules)
- `scripts/doctor.sh` → 0 failures (2 env warnings: mcptoon/apply not run).

## Decisions
- implementation-orchestrator procedure is keyed to slice C's actual stage ids in
  workflows/implementation.yaml (start, dispatch, implement, review, checks, diagnose, validate,
  fix, re-review, task-done, ask-user, final-*, approve-final, memory-update, retrospective);
  the YAML is declared authoritative. Added `flow-improver` to its delegates-to (retrospective stage).
- `orch-state` calls use slice D's syntax (`new implementation <slug> --epic`, `event <run> <type>`,
  `set <run> <jq-path> <json>`). State is only written via `orch-state set`.
- Per-task diff isolation: orchestrator records `tasks.<T>.base-ref` (HEAD at dispatch); reviewers use
  `git diff <base-ref> -- <files-changed>` + read untracked files. No agent commits.
- Epic scope uses literal `{task}=epic`: reports `reviews/epic-<reviewer>.md`, summary
  `reviews/final-summary.md`, fix output `results/epic-fix-<n>.json` (matches workflow).
- Review aggregation: dedupe = same file, line ranges overlap ±3, same problem → keep highest
  severity, list `raised-by`; ids `F-n`; verdict fail iff any open blocker/major (or a missing
  reviewer on risk high). Findings without file:line are moved to "Rejected (no evidence)".
- Re-review = scope `fixed-findings` (C's term): only reviewers in `raised-by`, appended as a
  `## Revision <n>` section in the same summary.
- fix-agent per-item status uses C's vocabulary `fixed | not-fixed | disputed`; design changes →
  `not-fixed` with `reason: "needs-user: …"`.
- log-analyzer owner rules (first match): flaky → user (env/secrets/tooling) → fix (local, in changed
  files) → implementer (approach wrong) → user (unknown, low confidence). Never invents file:line.
- Handoff names follow context.yaml: `handoffs/<role>[-<task>]-<n>.md`.
- Tiers: log-analyzer fast, final-reviewer deep, all others standard (routing may escalate).

## Contract issues
1. Reviewers are "read-only" but must write their report: given `capabilities: read, write, shell`
   with a prompt rule "write only your own report; read-only shell". A runtime could not enforce
   this; consider a `write-scope` frontmatter key or letting review-orchestrator write reports.
2. Pack path conflict inside slice C: workflows/implementation.yaml says `packs/{task}.md`,
   policies/context.yaml says `packs/<role>[-<task>].md`. I used `packs/{task}.md` (workflow). C/E should pick one.
3. `templates/review-report.md` did not exist when I finished. My agents assume it contains:
   frontmatter `reviewer, task, run, verdict, counts`; per finding `id, severity, location (file:line),
   title, evidence, recommendation`; a checklist trace line. Slice C should match or I adjust.
4. Architecture §10 lists `results/`, `reviews/`, `handoffs/` but not `packs/`, `logs/`, `analysis/`
   run subdirs (used by the workflow and by me) — add them to §10.
5. `delegates-to:` is empty for leaf agents (written as `delegates-to:` with no value); doctor accepts it.

## Open questions
- Should a task's changes be committed after `task-done` (cleaner per-task diffs, safer parallelism)?
  Currently nothing commits; parallel tasks rely on disjoint file sets only.
- Should security review be auto-tiered `deep` for `risk: high` in routing.yaml (I left it to policy)?
