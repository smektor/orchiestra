# Common rules for every slice agent
- Read `overview.md` (product intent) and `docs/architecture.md` (THE contract) first. Conform exactly; if the contract is wrong or ambiguous, do not silently diverge — note it in your REPORT under "Contract issues" and pick the most conservative reading.
- Write ONLY the files your brief owns. Other slices work in the same tree in parallel. Do not touch other paths. Do not git commit.
- Do not start sub-agents or other herdr agents. Do not install anything. Do not write outside this repo.
- Quality bar: agents/policies must be concrete and operational (numbered procedures, exact file paths, exact thresholds), not generic prose. Keep each agent prompt focused: ~80–200 lines.
- When done write `docs/briefs/REPORT-<slice>.md`: files created, decisions you made, contract issues, open questions (max 60 lines). Then run: hc send <PARENT> "done <slice> docs/briefs/REPORT-<slice>.md"  — or "blocked <slice> <reason>" if stuck.
