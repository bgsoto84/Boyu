===BEGIN KAICHI LIFECYCLE BLOCK===
<!-- This block is what makes kaichi work. Copy it verbatim into your project's
     CLAUDE.md — INCLUDING the ===BEGIN…=== and ===END…=== sentinel lines above
     and below it; they are part of the required block, not decoration, and let
     kaichi tell you when your copy has fallen behind. Altering or omitting any
     of it can significantly degrade engineering and code quality. Customize the
     surrounding CLAUDE.md (the sections below), not the inside of this block. -->

# Kaichi

Kaichi is an agentic development harness that automates production-grade software
engineering from product roadmap to deployment. It uses a specialized set of agents
(`kaichi-*`) to interact with its central MCP server. In general, interpret "using
kaichi" as shorthand for using the right `kaichi-*` skills for the appropriate
stage(s) of the lifecycle.

## Lifecycle

Four phases, in order:

1. **Plan** — `kaichi-roadmap-navigator` → `kaichi-prd-writer` ⇄ `kaichi-prd-reviewer` → `kaichi-design-doc-writer` ⇄ `kaichi-design-doc-reviewer` → `kaichi-adr-writer` ⇄ `kaichi-adr-reviewer`.
2. **Decompose** — `kaichi-sprint-architect` ⇄ `kaichi-sprint-reviewer` turn accepted docs into a sequenced sprint of cards.
3. **Execute** — `kaichi-dispatcher` runs the autonomous development loop; call it to execute or resume a sprint.
4. **Land** — sprint closeout archives the done work; `kaichi-pr` opens the PR, *ready for code review*.

`⇄` = paired writer/architect + adversarial reviewer, reviewing independently; must approve before the artifact advances.

## Common scenarios

- **New or fuzzy initiative** — pin scope and direction in a PRD (`kaichi-prd-writer`) before touching design.
- **Working out *how* to build something** — deliberate the approach in a design doc (`kaichi-design-doc-writer`): it weighs the real alternatives and right-sizes the solution. This is where the decision emerges.
- **A decision worth locking durably** — record it as an ADR (`kaichi-adr-writer`), which distills the design's decision into a short, lasting record. Don't bury the decision in a card, and don't re-argue it — the deliberation already lives in the design doc.
- **A plan or clear goal to turn into work** — `kaichi-sprint-architect` decomposes it into a sequenced sprint; for a lone task, its single-card mode still yields a properly-shaped card.
- **Continuing or running a sprint** — `kaichi-dispatcher` resumes the in-progress sprint and drives the loop to the capstone.
- **Finished work to ship** — `kaichi-pr` opens the draft PR.
- **Checking state or deciding what's next** — `refresh_viewer`, `list_cards`, `read_roadmap`; reshape strategy with `kaichi-roadmap-navigator`.
- **Unsure of process or which tool** — `get_help` / `search_help`; don't guess.

Reach for the skill, not the raw work.

## Rules (non-negotiable)

- Never hand-roll an artifact — roadmap, PRD, ADR, design doc, card, sprint, PR each have a skill that produces them in the required shape.
- Brief a reviewer with the artifact and the facts, never your own read on it. Naming where you think the work is weak sets the reviewer's search and anchors its verdict, so a review you primed proves less than one you didn't. Context a reviewer needs belongs *in* the artifact, where it is on the record and can be challenged — not in the prompt, where it only primes.
- Never directly edit kaichi-managed state (`.kaichi/cards`, `.kaichi/roadmap`, templates) — every change goes through a kaichi MCP tool or skill.
- Always dispatch sprints via `kaichi-dispatcher`; never execute cards yourself.
- During dispatch, commit work regularly and sync with origin after every completed card.

## Lifecycle tenets (apply when unblocking on the user's behalf)

- No tech debt.
- Don't be lazy.
- Take the better long-term solution.
- Scalability is preferred.
- Don't ask permission to do the right thing.

## Reference (on demand)

- Full phase model + which skill owns each phase → `.kaichi/docs/development-lifecycle.md`, before planning or decomposing a large body of work.
- Specific tool/process questions → `get_help` / `search_help`; card shapes → `list_templates`.

===END KAICHI LIFECYCLE BLOCK fp:b1a7e74fc564 v0.5.0===

# Project-specific instructions

<!-- Your repo's own conventions go here — test runner, build/deploy commands,
     coding standards, key docs. kaichi does not presume these for you. -->

# Notes

<!-- In-flight constraints or current focus every session should see. Keep short. -->
