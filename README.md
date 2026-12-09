# Agent Skills
Contains skills to make AI Agents - so far, claude and mistral vibe have been used - act like an engineering team.

## Claude Skills

### Claude Skills Overview

- **sw-team-product-manager** — Refines a GitHub issue and, if needed, breaks it down into small, agile sub-issues ready for implementation. Asks the user to clarify anything ambiguous rather than guessing. Run this first.
- **sw-team-manager** — Implementation orchestrator. Takes a GitHub issue (or a set of sub-issues), plans parallel vs. sequential work, and dispatches sub-agents to implement, test, and close each one.

Typical flow: refine an issue with `sw-team-product-manager`, then hand the resulting issue(s) to `sw-team-manager` for implementation.

### Claude Cost Optimized Routing

Cost-tiered routing: run the biggest model where the context exploration and judgment happens, the smallest where the work is well-specified.

| Role | Model | Why |
|---|---|---|
| `sw-team-product-manager` | sonnet or fable/opus | Explores the largest context (issue history, codebase, user intent) and its decisions steer everything downstream — including each issue's model recommendation. |
| `sw-team-manager` | sonnet | Mostly plans, dispatches, and verifies; doesn't write code itself. |
| Implementation sub-agents | haiku by default (per issue) | Chosen from the `## Model recommendation` section the product manager writes into each issue. Haiku unless the issue names concrete evidence it would fail (then sonnet); defaults to haiku if the section is absent. Opus is never dispatched upfront — escalation only. |
| Design-review sub-agent | sonnet | Reviews every verified commit for design/architecture smells, so haiku-first routing doesn't quietly accumulate design debt. |

The skills only control the sub-agent tier: the model for the product manager and manager is whatever the session invoking the skill runs on (set via `/model`). If verification or the design review of an implementation fails, `sw-team-manager` mandatorily escalates that issue one tier up (haiku → sonnet → opus) before involving you, adds the "Claude-Model-Escalation" label, and records the escalation reason as an issue comment — querying that label pulls up all escalated issues, and those comments are the data for refining the haiku/sonnet criteria over time.

### Claude Labels

The Claude skills tag issues with the `Claude-*` scheme, always additively (never replacing existing labels): `Claude` (skill-touched / needs attention), `Claude-Edited` (issue body refined by the product manager), `Claude-<Tier>-Solved` (solved at that model tier, e.g. `Claude-Haiku-Solved`), and `Claude-Model-Escalation` (escalated one tier up after a failed attempt).

## Mistral Vibe Skills

### Mistral Vibe Skills Overview

The same two skills ported for the [Mistral Vibe CLI](https://github.com/mistralai/mistral-vibe) (issue #14):

- **mistral-sw-product-manager** — same refinement/breakdown flow as `sw-team-product-manager`, but with all GitHub I/O via the `gh` CLI, clarifying questions via Vibe's `ask_user_question`, and a two-tier `Model: devstral|large` recommendation (devstral default).
- **mistral-sw-team-manager** — same orchestration flow as `sw-team-manager`, but dispatching Vibe sub-agents (`agents_spawn`, one per issue, parallel = multiple spawns in one message), verifying via `gh`, running the mandatory design review on `mistral-large-4`, and escalating devstral → large on failure.

Both ported skills use the `Mistral-*` label scheme — `Mistral`, `Mistral-Edited`, `Mistral-<Tier>-Solved` (e.g. `Mistral-Devstral-Solved`), `Mistral-Model-Escalation` — applied additively via `gh issue edit --add-label`. (The original Claude skills keep the `Claude-*` names, so `scripts/escalation-stats.py` and the accumulated routing evidence keep working.)

**Prerequisite:** the [`gh` CLI](https://cli.github.com/) installed and authenticated (all GitHub reads/writes in these skills go through `gh`; the GitHub app connector is not used for writes). Vibe github connector currently allows read-only access and therefore is not usable for the skills here.

**Installation:** a Vibe skill is a directory containing a `SKILL.md`, so either symlink/copy the two directories into `~/.vibe/skills/`, or add this repo's root to `skill_paths` in your Vibe `config.toml`:

```bash
ln -s "$(pwd)/mistral-sw-product-manager" ~/.vibe/skills/mistral-sw-product-manager
ln -s "$(pwd)/mistral-sw-team-manager" ~/.vibe/skills/mistral-sw-team-manager
```
More Information about Mistral Vibe skills can be found [here](https://docs.mistral.ai/vibe/code/cli/skills) in the Vibe documentation.

Typical flow in Vibe: refine an issue with `mistral-sw-product-manager`, then hand the resulting issue(s) to `mistral-sw-team-manager` for implementation.

## Electronics Skills

Three skills that make Mistral Vibe simulate and design electronic circuits end-to-end (issue #18), following the same PM → designer pattern as the software skills above. They require the `spice` (ngspice) and `kicad` MCP servers to be configured — see [`Electronics.md`](./Electronics.md) for setup.

- **mistral-electronics-product-manager** — refines an electronics design request: asks clarifying questions (target specs, constraints, topology preferences), breaks the circuit design into sub-steps, and defines explicit acceptance criteria per sub-step. Run this first.
- **mistral-electronics-circuit-designer** — designs an analog building block (filter, amplifier, oscillator, power supply) from the refined spec: writes the ngspice netlist, simulates and optimizes via the `spice` MCP server (`mcp_spice_*`) until acceptance criteria are met, then exports the validated result as a KiCAD schematic via the `kicad` MCP server (`mcp_kicad_*`).
- **mistral-electronics-pcb-designer** — takes a validated KiCAD schematic and produces a PCB layout (component placement, routing, DRC) via `mcp_kicad_*`.

Typical flow: describe the circuit you want → `mistral-electronics-product-manager` refines the spec → `mistral-electronics-circuit-designer` simulates and exports to KiCAD → `mistral-electronics-pcb-designer` lays out the PCB.

**Installation:** same as the other Vibe skills — symlink the three directories into `~/.vibe/skills/`:

```bash
ln -s "$(pwd)/mistral-electronics-product-manager" ~/.vibe/skills/mistral-electronics-product-manager
ln -s "$(pwd)/mistral-electronics-circuit-designer" ~/.vibe/skills/mistral-electronics-circuit-designer
ln -s "$(pwd)/mistral-electronics-pcb-designer" ~/.vibe/skills/mistral-electronics-pcb-designer
```

## Issue ↔ code traceability

Issues and code are linked through the commit messages, in both directions:

- **Issue → code:** every implementation commit ends with `Closes #N` (plus `Refs #M` for issues it touches without resolving), and the closing comment on the issue states the commit SHA and branch. Once pushed, GitHub also links the commit into the issue's timeline automatically.
- **Code → issues:** derived from git history on demand — no ticket annotations in source files (they bloat and go stale).

Note that a SHA written into an issue comment can go stale if history is rewritten before pushing (rebase, squash-merge); the `Closes #N` text in the commit message survives rewrites and is the durable link. So treat the commit message as the source of truth and the SHA in the comment as a convenience.

Useful queries:

```bash
# Which files did a commit modify?
git show --stat <sha>

# Which commits touched a file (following renames)?
git log --follow --oneline -- path/to/file

# Which issues contributed to a file?
git log --follow --format='%s%n%b' -- path/to/file | grep -oE '#[0-9]+' | sort -u

# All commits for a given issue
git log --oneline --grep='#42'
```
