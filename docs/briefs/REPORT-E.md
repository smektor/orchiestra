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

## Docs refresh (docs2, after fix round 1)
Updated README.md, docs/flows/{planning,implementation}.md (mermaid regenerated from the current YAML: rework-tasks,
ask-user `@return`, merge/integrate stages, `exhausted` edges, final worktree), decision-algorithm.md (limits./config.
refs, defaults, read-only, new retries rule order and limits, per-gate options table, worktree rationale, recomputed
examples), config-reference.md (permission-mode, prompt-mode, placeholders, new workflow keys, hook semantics),
herdr.md (claude --agent + auto, spawn flags --output/--cwd/--attempt/--no-outlive, orch-reap, message vocabulary incl.
`answer`, orch-state incr counters, file names), extending.md (new agent/runtime/hook/policy guidance).
Scripts re-checked at the end (orch-spawn/orch-worktree help, `final` pseudo-task recorded under `state.final`).
Inconsistencies noticed, not edited (not my files):
1. `config/workflows/implementation.yaml` header and `agents/implementation-orchestrator.md` still say task branch
   `orch/<run>/<T>`; the scripts/architecture use `orch-task/<run>/<T>`. Docs use the script behaviour.
2. `architecture.md` §7 does not list the new stage keys (`cwd, counter, resets, end-status, run`, `@return`).
3. Mermaid not rendered (no mmdc); checked by hand (no `;` in diagrams, quoted labels).
4. The worktree/merge flow was documented from help text and reports; I could not run it (command denied).

## Docs refresh 3 (docs3, after fix round 2)
Updated README, docs/flows/implementation.md (worktree.dir location, checks.setup + worktree.link, exit-4 `setup-failed`
edges and options, single `final` worktree model with only `cycles.final-fix`, reap by --terminal, orchestrator as single hook
logger), planning.md (reap, handoff `>= max-handoffs-per-task` wording), decision-algorithm.md, herdr.md (orch-reap rules,
`--agents` inline effective agent, `--task final|epic` cwd, hook logging), config-reference.md (checks.setup, worktree.dir/link,
inline-agents-flag, project-init setup detection), extending.md, and docs/architecture.md §4/§5/§7/§10.
Open: whether an inline `--agents` entry overrides a same-named rendered agent is UNVERIFIED (D's note); docs say so in herdr.md.
`final-cycles`/`final-limit` remain the retries.yaml input names (= cycles.final-fix / cycles.final-limit); documented as such.
