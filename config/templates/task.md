---
id: T-NNN
epic: E-NNN-slug
title: <short imperative title>
status: draft
type: feature
risk: medium
depends-on: none
files: src/module/file.ts, src/module/file.test.ts
read-files: src/module/other.ts
modules: src/module
estimate-files: 2
estimate-tokens: 42000
acceptance: AC-1, AC-2
test-first: false
reviewers: default
tier: standard
---
<!-- Frontmatter is flat `key: value` (comma lists) so bash/awk can parse it.
  status:          draft | approved | (runtime status lives in state.json, not here)
  type:            feature | bugfix | refactor | test | docs | config | migration | infra
  risk:            low | medium | high  (high = data loss, auth, public API, money, migrations)
  depends-on:      task ids or `none`; must be acyclic
  files:           every file the task may create/modify (paths or globs); the implementer
                   must not touch anything else; used for parallelism (disjoint sets)
  estimate-files:  count of changed files excluding tests (decomposition.yaml max-files: 8)
  estimate-tokens: 20000 + 8000*estimate-files + 3000*read-files (decomposition.yaml)
  acceptance:      ids of the criteria below (1..7)
  reviewers:       `default` (policies/review.yaml) or a comma list of reviewer ids
  tier:            fast | standard | deep — chosen by task-designer from policies/routing.yaml guidance, always concrete
                   guidance (`default` = let the orchestrator judge)
  Required keys: id, epic, title, status, type, risk, files, estimate-files, estimate-tokens, acceptance.
  Optional (may be `none`/`default`/empty): depends-on, read-files, modules, test-first, reviewers, tier;
  the `## Checks` section may be `none`. Each AC needs a `verify:`. -->
# T-NNN: <title>

## Goal
<!-- One paragraph: what changes and why, in terms of behaviour. -->

## Acceptance criteria
<!-- Each: observable, testable, one behaviour. Say HOW it is verified. -->
- [ ] AC-1: <given / when / then> — verify: <test name or command>
- [ ] AC-2: <…> — verify: <…>

## Implementation notes
<!-- Approach from the approved plan; patterns to follow (file:line); interfaces this task
     exposes to dependants (exact signatures). No alternatives — decisions are made. -->

## Out of scope
<!-- Things an implementer might be tempted to do but must not. -->

## Checks
<!-- Extra commands beyond orchiestra.json .hooks.post-task, or `none`. -->
none
