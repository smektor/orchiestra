# REPORT — slice E (documentation)

## Files created
- `README.md` — what it is, quickstart (apply-system dry-run/--yes, doctor, project-init, project-override, /orch-plan, /orch-implement), repo map, links.
- `docs/flows/planning.md`, `docs/flows/implementation.md` — mermaid stage graph (every stage, gate and `next` edge from the YAML), stage table, sequence diagram of a typical run.
- `docs/decision-algorithm.md` — five policies as one pipeline, decision flowchart, 2 worked examples (numbers from the yaml).
- `docs/config-reference.md` — layers/resolution, every file kind and key, per-project override recipes.
- `docs/herdr.md` — labels, naming, spawning, filtering, parent/child messages, events.
- `docs/extending.md` — agent, reviewer, runtime (pi/gemini), hook, policy rule, flow-improver lifecycle.

## Decisions
- Documented only what exists in config/ and scripts/; flows were transcribed from the YAML, outcome keys verbatim.
- Mermaid could not be rendered here (no `mmdc`); I checked by hand: quoted labels with special characters, no `;` inside diagrams, underscore node ids.
- herdr filtering examples use the real `hc ls --json` shape (`{"terminals":[{address,name,parent,state,status}]}`); labels are only in `hc get <t>`, and `hc ls --label K=V` filters server-side.
- Worked example 1 splits "OAuth login" with `over-context` (est-tokens 91 000 > 80 000), example 2 walks validate → fix-cycle → cycles-exhausted → extra-fix with routing escalation.

## Contract issues / inconsistencies noticed (not changed — not my files)
1. `config/orchiestra.json` `hooks.post-epic` is `["build","test"]` but `hooks/hooks.json` defines `test-epic` (post-epic) — which the default config never references. Either the default should list `test-epic`, or hooks.json should drop it. Both run the same `checks.test`.
2. `retries.yaml` `limits.task-gate: 3` is not referenced by any workflow `max-cycles` (planning `approve-tasks` rejected → revise-tasks has no cap besides `revise-tasks`' own `retries:task-validation`).
3. `doctor.sh` hard-codes the list of valid roles; adding an agent with a new role requires editing it (documented in extending.md).
4. `hc ls --json` has no labels (architecture §4 implies jq-by-label); documented the `--label` filter + `hc get` instead.
5. The flow-improver agent defines no proposal close-out status beyond `proposed`; extending.md states the close-out as a suggested manual convention.

## Open questions
- Should `/orch-plan` / `/orch-implement` skill text be linked from README once mcptoon registration has been verified on a real machine? (`apply-system.sh` was only read, not run.)
- gemini runtime flags remain unverified (see its `_note`).
