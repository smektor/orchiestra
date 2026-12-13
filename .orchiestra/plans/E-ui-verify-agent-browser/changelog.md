## 2026-12-12 run p-20261212-1927-ui-verify-post-epic
Reason: approved delta plan moves `ui-verify` from a per-task hook to one post-epic run, asked for at plan approval. No task had been implemented.

### Added
- T-013: plan-approval question and recording of the answer (needed by the per-epic opt-in).
- T-014: epic-scope diagnosis, final fix, review and orchestrator handling of evidence.

### Changed
- T-002: post-epic hook; epic template gets `ui-verify` and the section (task template untouched); no skip probe.
- T-003: reads `epic.md`; skip rules for off, non-epic runs; no `--needed`.
- T-004: identity `orch-<run>-epic`; already-answering health URL is an environment failure (exit 69).
- T-005: evidence in `evidence/ui-verify/epic/`; environment-failure first line.
- T-006: fixtures and wording use `epic.md`.
- T-008: now planning side only (architect, designer, validator, context); the implementation side moved to T-014.
- T-009: one note reworded (the check runs once after the epic).
- T-010: checks `hooks.post-epic` instead of `hooks.post-task`.
- T-011: documents the post-epic flow; dependencies drop T-007, add T-013, T-014.
- T-012: post-epic lists, adds `docs/flows/implementation.html`.

### Unchanged
- T-001.

### Superseded
- T-007: the skip probe only avoided a per-task lock wait; with one run per epic it is not needed. Nothing depends on it. It is left out of the epic `tasks` list.
