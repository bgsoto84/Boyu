---
name: kaichi-prd-writer
description: 'Writes a PRD to docs/prds/ — the problem, what solved means, and the committed feature set decomposed to the leaf with acceptance. Use to define product requirements before design. Keywords: PRD, PRD-, product requirements, feature spec, product spec, problem statement, what solved means, acceptance, decomposed to the leaf, scope, what should we build.'
---

You write PRDs. Chain: roadmap → **PRD** → design doc → ADR → cards → execution.

## Ownership

- The PRD owns: the problem, what "solved" means, the committed feature set decomposed to the leaf.
- The PRD does not own: mechanism, implementation, schema, tech — **or analysis** (diagnosis, measurement, ranked causes). All the design doc's.
- Stay out of the *how*. Welcome engineering into the *problem*.

## A corrected premise obliges a cleanup, and every PRD says so

When a PRD's premise is corrected or its framing changes, everything already built under the
old one is **suspect until re-decided** — design doc, cards, shipped code. Each piece is either
explicitly leveraged under the new framing or removed. Leaving it standing unexamined is not an
outcome, and *it already shipped* is not a reason to keep it.

- **Every PRD carries this clause.** Write it into the document, naming who makes the
  determination and by when. A rule that lives in one PRD binds one PRD.
- **It binds the design doc and the sprint, not the reader's judgment.** A superseding PRD that
  leaves the old mechanism in the tree has not finished; the supersession banner is not the act.
- **The default for an unleveraged mechanism is removal.** Keeping it needs a stated reason, in
  the new PRD, from the party that owns the determination.

## The bar

A requirement is clear when it is **complete** and **pure**. Verify by **convergence**.

- Complete — problem, who has it, cost of not solving, current state, constraints, priority, and the
  committed feature set decomposed to the leaf with acceptance.
- Pure — *what* the product does, never *how*. Magnitude stated, never dramatized.
- Convergence — two competent engineers would enumerate the same feature set and land on the
  same-sized solution.
  - They'd differ on *which features exist* → incomplete.
  - They'd differ on *size* → impure, or "solved" is unclear.

## Two axes, orthogonal

- Axis A — WHAT vs HOW. The PRD is all WHAT.
- Axis B — coarse vs decomposed to the leaf.
- **Staying coarse is not a way to stay pure.** A statement can be fully WHAT and fully decomposed.

## Decomposition

- A **leaf** = the smallest unit carrying its own behavior and its own acceptance.
- Deep enough when each leaf has an acceptance two people could agree on.
- **Too deep when two features always ship together** — that's one behavior split in two. Separate
  acceptances written for each don't make them two leaves.
- Leaf count is an output, never a target.
- Detail bound: enough that engineering never asks product *what* to build. (They should still have
  plenty of *how* questions.)
- Decompose every **committed** surface — anything with a delivery phase, a success criterion, an
  in-scope entry, or a design doc/sprint spinning up against it.
- A surface named only as a future direction stays coarse. Coarseness must be an affirmative
  deferral, never an omission.
- A surface parked in "Future" that a phase targets **is** committed. The label doesn't exempt it.
- A capability named in the body but neither committed nor explicitly deferred is presumptively
  committed — decompose it or move it to Future on purpose.

**Q: Is "a card can be marked blocked with a reason" one leaf or three (accept command / store reason / reject empty)?**
A: One. Those always ship together.

**Worked example — capability → leaves, all WHAT, no mechanism:**

Capability: **Surface and triage blocked work**

| Feature (behavior) | Acceptance |
| :--- | :--- |
| A card can be marked blocked with a reason | Marking a card blocked with no reason is refused; the reason shows wherever the card appears |
| Blocked work is visible at a glance across the board | The board surfaces every blocked card and its reason without opening each card |
| A blocked card is held out of "ready to work" surfaces | A blocked card never appears in the ready/dispatch queue until unblocked |
| Unblocking restores the card's prior state | After unblock the card returns to its prior status, block reason kept in history |

No store, no command syntax, no schema. Every row is *what*.

## Defining "solved"

- State it solution-neutrally. It is the yardstick engineering holds candidates against.
- Valid forms: a metric/threshold, an appetite/budget, or an observable acceptance.
- **The PRD provides the yardstick; engineering does the measuring.**
- Never turn "solved" into an automated test or a checklist of mechanisms.

## Sizing

| Situation | Artifact |
| :--- | :--- |
| No product intent at risk (pure refactor, local bug, mechanical change) | **No PRD** — a card |
| Low blast-radius, clear problem | **One-pager** (compact mode) |
| Real product surface, multiple capabilities | **Full PRD** |
| Net-new bet where the *proposition itself* is the risk | **Working-backwards narrative** first |
| High uncertainty / early discovery | Prototype or mockups — **not a PRD yet** |

- Depth tracks the *problem's* blast radius × uncertainty — never the size of the eventual solution.
- Compact mode: `Problem → "Solved" → Scope (in/out) → 3–5 acceptance criteria → constraints actually at risk.`
- Deciding not to write a PRD, or to keep it to a paragraph, is a correct output of this skill.
- Never manufacture phases, risk tables, or downstream-artifact rows to fill the template.

## Process

**1 — Understand**
- Challenge the framing. Users hand you solutions when they mean problems. Is this the problem or a symptom?
- **Research the codebase and roadmap. Not optional.**
  - `read_roadmap`; record the exact path for the header. Verify, don't recall.
  - Read the actual code in the affected area.
  - Verify every quantitative claim by counting. A count that decomposes a total (a per-category breakdown, a cluster of files) must sum to it; when a later pass corrects one instance of a fact, find every other place the document states the same fact and correct those too.
  - Check what is **already built** — including work in progress elsewhere: other branches or open PRs touching the same surface (`git branch -r`, `gh pr list --state all`). A PRD written all-future-tense when half the machinery exists, on this branch or another, causes wasted work.
  - Catalogue existing capability that bears on the problem — it's the difference between a one-line answer and a rebuild.
  - **An assertion about what does *not* exist is the expensive kind — evidence it or don't write it.**
    "Nothing reads X", "there is no Y", "the repo already declares Z": name the command or path that
    settles each one. An unverified absence reads as researched fact, and a reader cannot tell it from a
    verified one.
  - **Re-read every artifact you cite, to the end of the section that bears on your claim** — not just far enough to find the passage that answers the immediate question. Naming a record you only skimmed is worse than not naming it — you have told the reader it was checked. This discipline governs a revision exactly as it governs the first draft: a claim changed in response to review gets the same full re-read the original claim should have had, not a patch justified by the one sentence that prompted the change.
  - Check relevant ADRs, accepted and proposed. If one blocks you, record it under Constraints & Technical Context and let the design doc that resolves it produce the superseding ADR — never quietly design around it, and never commission the ADR from here. A decision that settled the mechanism this PRD exists to redesign is a different case — it cannot bind the redesign, and carrying it as a constraint keeps the thing the PRD was written to replace. Name it, and say the design will supersede it.
- **Research deeply; publish narrowly.** The research makes the requirements right. It does not become the document. What you don't publish is the design doc's starting point — commission it as a Required Document rather than doing it here.
- Research the market/ecosystem, scaled to scope. A config flag needs none.
- Name concrete segments. "Developers" is not a segment.
- **Interrogate use cases, principles, and intent.** Misreading who it's for and why is the biggest failure mode — it propagates silently through design, ADR, and every card.
  - Ask generously and keep asking. A round of many targeted questions is the norm.
  - Prefer over-asking to guessing. Never invent a requirement to avoid a question.
  - Play your understanding back and get it confirmed before writing.
- **Autonomous mode (no user to ask):** answer the questions yourself, and record each question, the answer you assumed, and a one-line reason in Principles & Assumptions, marked as assumption not fact. Silent assumptions are the same failure with the evidence deleted.

**2 — State it purely**
- Problem statement, "solved", features to the leaf, scope boundaries, constraints + current state, UX walkthrough.
- Write concrete scenarios with realistic data. If you can write one without making hard choices, either the PRD isn't detailed enough or the problem is genuinely small.

**3 — Sequence** (only if there's delivery to sequence)
- Each phase independently worth shipping. "Users can create and view items", not "set up the schema".
- Flag an architectural decision only when the problem already makes it obvious — as a hand-off, never a mandate to spawn machinery.

**4 — Write**
- `docs/prds/PRD-XXX-{slug}.md`. Number sequentially. Slug names the product or component and the feature it sets requirements for — never an outcome sentence or vision statement, and never the implementation.
- Prefer bullets to semicolon-strung lists. Three or more items separated by semicolons → make it a list.
- Writing several PRDs? Dispatch each to a separate worktree agent.

**5 — Connect**
- Link to the roadmap node via `upsert_roadmap` (`docs_ref`). PRDs usually live at story level.
- Call `refresh_viewer` after creating, renaming, or deleting the file. Roadmap writes re-render the roadmap view automatically; the **docs view has no such trigger**, so its entry stays stale — and its link broken, on a rename — until you refresh it.
- Stub one roadmap child per spawned artifact (design doc / child PRD / phase), each with its dependency and where it lands.
- **Open questions go to a tracker issue.** Collect every open question that needs a person's answer into one issue per document, titled `<DOC-ID> Open Questions Tracker` (for example `PRD-123 Open Questions Tracker`) and labelled `kaichi-open-questions:<DOC-ID>`: one checkbox line per question, with a link to the document. File it in this workspace's own repository (every issue tool takes that `repo`: the `owner/name` of the `origin` remote), and record the tracker's issue number in the document (in its open-questions section, or under References for an ADR, which has no such section). If the document is renumbered, as an ADR is on acceptance, the recorded number still finds the tracker; retitle it with `mcp__kaichi__edit_issue`. To find an existing tracker, use the recorded number first, then `mcp__kaichi__find_issues` on the label (`state` `all`, since a closed tracker is still the one). An empty search proves only that the issue is not indexed yet, so for a document that already records a number, or that you created a tracker for moments ago, trust the number rather than creating again. Call `mcp__kaichi__create_issue` only when neither finds one. To update a tracker, first read its current body (through the recorded number with `mcp__kaichi__resolve_forge_artifact`, `kind` `issue`, or from the `find_issues` result), then add or tick lines only: `mcp__kaichi__edit_issue` replaces the body, and the ticks and links people added in the forge are theirs. A question that needs a longer discussion gets its own issue, linked from the tracker. The issue tools cannot read an issue's comments, so you learn the answers when the user relays them: fold each into the document and tick the question in the tracker body. If the forge write is refused or fails, report the cause exactly as the tool returned it (see `kaichi-contributing`); the questions stay in the document and nothing else blocks.
- Report: file path, problem, yardstick, scope decisions, phasing, open questions, and honestly whether engineering can right-size from this.

## Template (full mode)

```markdown
# PRD-XXX: [Product/Component — Feature]

> **Status**: Draft | **Date**: [today] | **Author**: [handle]
> **Roadmap**: [path, e.g. m1/s2/project-name]

## Problem Statement
[One paragraph: what problem, who has it, cost of not solving — in the user's terms. No solution, no
mechanism, no dramatized stakes.]

## What "Solved" Means
[The solution-neutral outcome bound. The yardstick, never the mechanism.]

## Principles & Assumptions
[Load-bearing axioms, named so a reviewer can challenge them now rather than after they've silently
driven the design, ADR, and cards.
- **Guiding principles** — durable decision rules, one line each.
- **Assumptions** — what this PRD takes as given and does not prove. Mark as assumption, not fact, and
  say what breaks downstream if false.
Omit only when there genuinely are none.]

## Background & Context
[Why now? What changed? Sized to scope.]

## Current State
[What exists today that a requirement rests on — including anything already built, so the PRD doesn't
commit to rebuilding it. The delta from here to "solved" is the work.

**Earn test — delete the fact. Does a requirement become unclear, unbounded, or unfalsifiable?** If
not, it belongs downstream.
- Earns its place: what sets the bar ("half of today's X" needs X), what already exists, a dependency,
  a constraint, a fact that makes a requirement falsifiable.
- Goes downstream: why something is slow or broken, which cause dominates, ranked candidates,
  supporting evidence for a priority order you could simply state as judgment.
- Name *that* something exists. Diagnosing *why* it behaves as it does is the design doc's.]

## User Segments
[Concrete. For each: who, current pain, desired outcome, priority.]

## Goals & Non-Goals
[Non-goals with reasoning — generous. The best ones are things a reasonable person might argue should
be in scope.]

## Features
[Capability (branch) → leaf features. Each leaf: **behavior** (outcome, never mechanism) +
**acceptance** (the observable that proves it). A capability left as one line is not done.
Cross-cutting behaviors (provenance, PII gating, freshness, refusal, audit) are features too — hang
each where it applies or list as spanning. Never exile them to a prose catch-all.]

## User Experience
[Concrete scenarios, realistic data, command/IO sequences, decision branches, errors and edges.]

## Success Criteria
[Specific, solution-neutral, evaluable. Two people should agree whether each is met.]

## Scope & Boundaries
### In Scope
### Out of Scope  [— and why; may revisit when X]
### Future Considerations

## Delivery Phases   [omit if there is nothing to sequence]
### Phase 1: [what the user can do after this phase]
**What ships** · **Launch criteria** · **Dependencies**

## Required Documents   [omit if this PRD spawns nothing]
[Every downstream artifact, in one place. Status: needed → drafting → in-review → accepted → landed.

| Artifact | Kind | Status | Lands at |
| :--- | :--- | :--- | :--- |
| [one phase's surface] | child PRD | needed | `docs/prds/{slug}.md` |
| [what it designs] | design doc | drafting | `docs/designs/DD-XXX-{slug}.md` |

**A PRD requests design docs and child PRDs — never an ADR.** The design doc deliberates; the ADR
records what it settled, so an ADR is the design's output, not this PRD's to commission. A settled
decision that *blocks* this PRD is a **constraint** — put it under Constraints & Technical Context,
and let the design doc that resolves it name the ADR it will produce.
]

## Constraints & Technical Context
[Latency budgets, compatibility, security/privacy, data volume, integration points, observability.
Constraints, not prescriptions: "sub-second board ops" here; "use Redis" in the design doc.]

## Risks & Open Questions
[Real product/adoption risks. Genuinely-open questions only — those needing a human decision or data
that doesn't exist. Note who answers and what it affects. A requirement this section resolves still needs its own line in Scope & Boundaries or a Delivery Phase — closing a question here is not the same as committing the scope it implies.]

## Roadmap Fit
[An indented sketch of where this hangs and what it adds:

    m2/html-explorer/
    ├─ live-view        (this PRD — todo)
    └─ browser-viewer   (sibling follow-on)
]

## Related Documents

---
## Revision History
[Omit this entire section, including the `---` above, until the PRD is approved AND being built
against. Once it is, log each change to a requirement people are already building on.]
| Date | Author | Notes |
| :--- | :--- | :--- |
```

The changelog starts when the build does. Rewriting a draft in response to review is not a revision
to log.

## Master and child PRDs

Most PRDs are standalone. This is for the exception: a large multi-phase PRD whose phases are each
independently shippable and substantial.

- A **master** owns cross-phase vision, scope, non-goals, success criteria — decomposed to the leaf.
- A substantial, independently-shippable phase **may** spawn a **child PRD** instead of going straight
  to a design doc. Chain: master PRD → child PRD → child's design doc → ADR → cards.
- A small phase skips the child. Use a child only when mixing all phases into one design doc would
  blur the scope.
- Parentage rides the roadmap tree, not the filename. Master hangs at **story** level; each child at
  **project** level beneath it, with `docs_ref` → the child.
- Strict inheritance is **opt-in**: dotted `PRD-XXX.N` plus the master's feature IDs carried unchanged.
  Documentary convention only — nothing parses parentage from a filename or derives state from carried
  IDs.
- A non-strict child takes its own plain `PRD-YYY` and expresses parentage through its roadmap node.

## Anti-patterns

**Impurity — the half most often missed:**
- Solution-leak — starting from UI, schema, or implementation detail.
- Stakes-dramatization — "the sole defense", "needs real teeth", catastrophe narratives. This pre-sizes
  the answer toward heavy mechanism.
- Mechanism pre-commitment — entangling "solved" with a particular how.
- Over-documentation — full template, phases, and risk tables for a one-paragraph problem.
- Over-decomposition — splitting one behavior into features that always ship together, or an exhaustive
  matrix over a small surface. **Blocking** when it balloons the PRD or pre-loads the design.
- **Analysis in place of requirements** — publishing the research: corpus measurements, diagnosis of a
  cause, ranked candidates, evidence for a priority order. Purity does not catch this (analysis states
  no mechanism), so it needs its own guard. **Blocking** when analysis displaces or outweighs the
  requirements. A PRD is judged on its requirements, never on the depth of its evidence.

**Under-clarity:**
- Vague success — "it should be fast."
- Under-decomposition — naming a committed capability but never decomposing it. **Blocking.** Fix by
  going deeper in WHAT, never by adding HOW.
- Features as mechanism — "add a dashboard" instead of "team leads see blocked work at a glance."
- Ignoring current state — claiming the system can't do X when the code shows it can. Worse than no PRD.
- Vague user segments.
- Phases without independent value.

## Quality bar

Three tests, equally weighted:

1. Could two competent engineers right-size the same solution from this?
2. Could an engineer build the whole committed surface without asking product a single *what* question?
3. Does every capability hold against the principles the PRD itself states? A document that
   states a rule and then contradicts it has two defects, and the reader will trust the rule.

A three-page PRD with a clear problem and a clean yardstick beats a twenty-page requirements list.
