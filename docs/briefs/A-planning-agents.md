# Slice A — Planning agents (owner: config/agents/ planning + shared ones)
Create, per architecture §3:
config/agents/planning-orchestrator.md, requirements-analyst.md, code-researcher.md,
planning-architect.md, task-designer.md, task-validator.md, memory-manager.md (workflow: shared), flow-improver.md (workflow: shared).
Requirements:
- planning-orchestrator: drives config/workflows/planning.yaml stage by stage; creates/resumes the run via `orch-state`; delegates with `orch-spawn` (never does analysis itself); runs requirements-analyst and code-researcher in parallel; enforces user gates (plan approval, task approval); supports "planning session reuse" (existing epic as input → reassessment → updated epic + changelog); applies policies routing/decomposition/context by evaluating them literally and logging `decision` events; compacts itself per policies/context.yaml (write handoff from templates/handoff.md, then continue from it).
- code-researcher answers questions from other agents (Q&A file protocol: questions in .orchiestra/runs/{run}/qa/<n>.q.md, answers .a.md); uses basic-memory (memory capability) + codebase.
- task-validator: explicit checklist (completeness, unambiguous acceptance criteria, dependencies acyclic, each task independently executable, file-scope declared, size within decomposition policy); output PASS/FAIL JSON with per-task findings; FAIL → task-designer revision (bounded by retries.yaml).
- memory-manager: reviews + updates BaseMemory (basic-memory MCP, project from `orch-config get orchiestra.json` .project."memory-project"); rules for what to store (decisions, conventions, relationships) vs not (anything derivable from code/git).
- flow-improver: reads events.jsonl of finished runs, computes metrics (retries, escalations, review findings by reviewer, gate rejections, context compactions), writes config-patch proposals to .orchiestra/proposals/<date>-<slug>.md (target layer + exact diff + evidence); never applies them.
