# Slice E — Documentation (owner: README.md at repo root (overwrite the empty one), docs/flows/, docs/*.md except architecture.md and briefs/)
The config is complete (config/, scripts/). Document what EXISTS — read the files; do not invent features.
- README.md: what orchiestra is, a 1-screen quickstart (apply-system.sh --dry-run then --yes; project-init.sh; project-override.sh; /orch-plan; /orch-implement), repo map, links.
- docs/flows/planning.md and docs/flows/implementation.md: mermaid flowchart generated faithfully from config/workflows/*.yaml (every stage, gate and outcome edge), then a stage table (stage, agent/gate, inputs, outputs, outcomes), then a sequence diagram of one typical run including herdr spawns, hc send reports and state events.
- docs/decision-algorithm.md: explain policies/*.yaml as one algorithm (routing tiers, split/merge, parallelism, compaction/handoff, retries/escalation, reviewer selection) with a mermaid decision diagram and 2 worked examples with concrete numbers taken from the yaml.
- docs/config-reference.md: every file kind, its keys, layer resolution (§1), with short examples; how to override per project (full file vs .patch.md vs JSON deep merge, local/ layer).
- docs/herdr.md: label schema, naming, how to filter/track sessions in herdr (hc ls --json | jq by labels), parent/child messages (done/blocked/question/handoff).
- docs/extending.md: add an agent, a reviewer, a runtime (gemini/pi example), a hook, a policy rule; flow-improver proposals lifecycle.
Mermaid must be valid (quote labels with special chars). Keep each doc focused; no filler.
