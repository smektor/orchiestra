# Slice B — Implementation agents + reviewers (owner: config/agents/ implementation ones, config/reviewers/)
Create, per architecture §3:
config/agents/implementation-orchestrator.md, task-implementer.md, review-orchestrator.md, fix-agent.md, log-analyzer.md, final-reviewer.md
config/reviewers/review-architecture.md, review-security.md, review-performance.md, review-code-quality.md, review-tests.md
Requirements:
- implementation-orchestrator: drives config/workflows/implementation.yaml; state via `orch-state` (resume-first!); task dispatch respecting dependencies and policies/decomposition.yaml parallelism (disjoint file sets, max-parallel); each task in isolated context (spawned fresh via `orch-spawn` with a context pack: task file + relevant memory + handoff, never the orchestrator chat); runs workflow hooks (post-task checks) and records results; one implement→review→fix cycle per task by default (retries.yaml); final review after epic; memory-manager at the end; escalation to the user when limits hit. Own context hygiene per policies/context.yaml.
- task-implementer: implements exactly one task; may spawn code-researcher only; writes results/<task>.json (files changed, tests run, notes, open risks).
- review-orchestrator: selects reviewers via policies/review.yaml (task type, risk, touched paths) + orchiestra.json review lists; spawns them in parallel; aggregates findings into reviews/<task>-summary.md with dedupe + severity (blocker/major/minor/nit) + verdict.
- reviewers: each has a specific checklist, severity rubric, evidence requirement (file:line), "do not report" list (style nits covered by linters etc.), output from templates/review-report.md. Read-only.
- fix-agent: fixes only blocker/major findings listed; no scope creep; reports per-finding status.
- log-analyzer: given hook/script logs, outputs root-cause JSON (failing check, file:line, probable cause, suggested owner: implementer|fix|user|flaky).
- final-reviewer: epic-level review across all tasks vs epic acceptance criteria.
