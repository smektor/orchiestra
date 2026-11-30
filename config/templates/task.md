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
estimate-files: 2
acceptance: AC-1, AC-2
tier: fast
reviewers: default
---
<!-- Frontmatter is flat `key: value` (comma lists) so bash/awk can parse it.
  status:          draft | approved | (runtime status lives in state.json, not here)
  type:            feature | bugfix | refactor | test | docs | config | migration | infra
  risk:            low | medium | high  (high iff a decomposition.yaml risk-trigger applies; name it in notes)
  depends-on:      task ids or `none`; must be acyclic
  files:           every file the task may create/modify, tests included; explicit paths (glob only for a
                   new test dir); the implementer touches nothing else; parallel tasks need disjoint sets
  estimate-files:  = count(files)
  acceptance:      ids of the criteria below
  tier:            fast | standard | deep — judged from decomposition.yaml `tiers`, never `default`;
                   deep only when the task cannot be split (reason in Implementation notes)
  reviewers:       `default` (policies/review.yaml) or a comma list of reviewer ids
  Required keys: id, epic, title, status, type, risk, files, estimate-files, acceptance, tier.
  Optional (may be `none`/`default`/empty): depends-on, read-files, reviewers;
  the `## Checks` section may be `none`. Each AC needs `verify: <level>: <test name | command>`. -->
# T-NNN: <title>

## Goal
<!-- One paragraph: what changes and why, in terms of behaviour. -->

## Acceptance criteria
<!-- Each: observable, testable, one behaviour. Level per decomposition.yaml `tests`; each test names its AC id. -->
- [ ] AC-1: <given / when / then> — verify: integration: <test name>
- [ ] AC-2: <…> — verify: <level>: <test name | command>

## Implementation notes
<!-- Approach from the approved plan; patterns to follow (file:line); interfaces this task
     exposes to dependants (exact signatures). No alternatives — decisions are made. -->

## Out of scope
<!-- Things an implementer might be tempted to do but must not. -->

## Checks
<!-- Extra commands beyond orchiestra.json .hooks.post-task, or `none`. -->
none
