# Narrative arcs — editorial defaults for PRD, ADR, and design-doc decks

These are the Phase 1 arcs, derived from executive-communication research
(Minto/SCQA answer-first structure, assertion-evidence
headlines, Tufte's data-ink standard, Duarte's Slidedoc form — a document in slide
form, as long as the content requires). An arc answers one question: *what is this
audience's question, and in what order does the argument land?*

> **The arcs are editorial defaults, not fixed slide skeletons.** Slide structure,
> count, and emphasis are per-artifact editorial judgments made by the writer within
> the arc's intent; two decks of the same type should not be structurally identical
> slot-for-slot — two ADR decks from different ADRs will differ in shape because the
> ADRs differ in substance — an editorial principle preserved verbatim in intent and force.
>
> Concretely: an arc names the **movements of the argument and their order**, never a
> list of slides to fill. A movement may take one slide or three, may merge with its
> neighbor when the source is thin there, and may dominate the deck when that is
> where this artifact's weight actually sits. If you find yourself allocating "the
> alternatives slide" before reading the source, you are using this document as a
> skeleton — stop and re-read the artifact instead. What is **not** yours to vary is
> the arc's intent: an ADR deck that buries the decision, or a PRD deck that opens
> with a solution, has broken the arc no matter how well-crafted its slides are.

---

## The PRD arc — a problem-and-success-definition review

**The audience's question:** *is this the right problem, and would we recognize
"solved"?*

The arc's movements, in order:

1. **Problem and user.** Open with who is hurt and how — concrete, in the source's
   own terms. Problem framing precedes any solution talk; if the PRD names a solution
   direction, it still comes after the room has agreed the problem is real. The
   opening headline is the problem as an assertion ("Field techs lose 40 minutes per
   outage because sync requires connectivity"), never a topic label.
2. **Evidence.** Why we believe the problem is real and now: research findings, usage
   data, the current-state gap — whatever the source actually offers. Keep the
   source's hedges; evidence the PRD marks as assumed stays marked assumed.
3. **Definition of success.** What "solved" means, as outcomes the room can agree on
   — the success criteria carried intact (dropping a success criterion is a
   faithfulness failure, not a style choice). This is the deck's center of gravity:
   the review's real output is agreement on this definition.
4. **Scope boundary.** What is in, what is deliberately out, and why the line sits
   where it does. Non-goals and exclusions are decisions worth defending, not
   footnotes.
5. **Open questions.** What the PRD itself leaves unresolved, stated plainly — these
   are the discussion agenda the review should end on, so the deck ends on them.

## The ADR arc — a decision-approval argument

**The audience's question:** *should we ratify this decision?*

The arc's movements, in order:

1. **SCQA opening.** Situation (the stable context), Complication (what changed or
   hurts), Question (the decision to make) — compressed and factual, from the ADR's
   context section. This is the setup, not the argument; it earns at most the deck's
   opening movement.
2. **The decision.** State the single decision up front, as a full-sentence assertion
   with its key tradeoff visible ("We will move card state to SQLite with WAL,
   accepting a new runtime dependency to cut query latency ~20×"). Answer first: the
   destination precedes the supporting logic, always.
3. **Steelmanned alternatives.** The alternatives **as the ADR records them**, each at
   its strongest, with the actual reasons it lost. Pre-empting "did you consider X?"
   is the ratification-meeting win condition — this movement is why the pre-read
   works. Faithfulness note: every recorded alternative appears; an ADR
   with no recorded alternatives is a thin source — the deck says so plainly rather
   than inventing a comparison (see the SKILL's thin-source handling).
4. **Consequences and costs, stated honestly.** What gets worse, what is accepted,
   what is deferred — the negative consequences carry as much weight as the
   positives. Smoothing them is the hallucinated-confidence failure the review
   exists to catch.
5. **The ratification ask.** End on the single clear ask: what is being decided, by
   whom, by when ("Ratify by Friday; migration sprint starts Monday"). The `.slide--ask`
   grammar variant exists for exactly this movement.

**`NOM-*` nominations take this arc unchanged.** A nomination is an ADR awaiting
ratification — the decision-approval pre-read at its most valuable moment. The ask
movement is naturally the promotion ask.

## The design-doc arc — an approach-and-sequence approval walkthrough

**The audience's question:** *is this the right approach, and do we approve the build
sequence?*

A design doc is the lifecycle's primary deliberation: it weighs *how* to solve a
problem against real alternatives, right-sizes the solution, and lays out the build in
enough detail that sprint cards become mechanical. Its deck equips leadership to approve
the approach and its sequence — and because the sequence is the deck's payload, it
doubles as orientation for the team about to build the work (a first-class secondary
reader). Like every deck it stays accessible to a near-zero-knowledge audience; unlike
the others, its weight sits on the approach and the build order, with the alternatives
present but not carrying the deck.

The arc's movements, in order:

1. **Problem and forces.** Open with what is being built and the constraints the design
   must satisfy — the forces (scale target, existing seams, compatibility, deadlines)
   that make this hard. Compressed: the deep problem framing lives in the PRD; here it
   is the setup that makes the approach make sense. The opening headline asserts what is
   being built, never a topic label.
2. **The approach.** State the chosen design up front, as a full-sentence assertion with
   its key tradeoff visible ("Card state moves to SQLite with WAL, accepting one new
   runtime dependency to survive the 10k-card target"). Answer first: the destination
   precedes the supporting logic. This movement and the sequence (movement 5) are where
   the deck's weight sits — the `.components` shape belongs here when the design has
   parts worth mapping.
3. **Alternatives weighed and right-sizing.** The real alternatives the design
   considered — including reusing what already exists, and the simpler and bigger
   options — each with the actual reason it lost, and why this design is right-sized
   (every element earns its keep). Leadership needs to know what was ruled out and why,
   but this is **one honest movement, not the deck's center** — keep it tight, compress
   before you let it dominate. The `.rightsize` shape carries the scope-spectrum
   argument; `.vs` carries discrete alternatives.
4. **Risks and failure modes.** Where the design could break and how it survives —
   the failure modes the design names, the mitigations, what is explicitly accepted.
   Honest about what stays risky; smoothing a named risk into confidence is the failure
   the review exists to catch. Usually near the end.
5. **Implementation shape and sequencing.** The build laid out in order — components,
   phases, and the sequence in which they land, detailed enough that leadership can
   approve the sequence and the team knows what to build first and what depends on what.
   This is the deck's payload; the `.sequence` shape is built for exactly this movement.
   It is the one thing a careless deck drops and the one thing this deck exists to
   carry — so it is never compressed away.

---

## Shared editorial posture (all three arcs)

- **Headline-skim completeness.** Reading only the headlines must tell the whole
  story — and *what* story is set by the deck's purpose, not a fixed per-type formula:
  the audience's question, answered. A PRD deck's headlines land the problem and the
  definition of success; an ADR deck's, the decision and the ask; a design-doc deck's,
  the approach and the build sequence. These are the arcs' natural stories, not slots to
  force — judge the skim against what *this* deck set out to do. Every headline is an
  assertive full sentence.
- **Length follows content, not a budget.** The deck is as long as covering the
  artifact comprehensively requires; there is no slide-count limit. Granularity is a
  per-topic judgment — a weighty movement may earn several slides, a thin one may
  share a slide — but that judgment is about fitness, never about hitting a count.
- **The deck is a view.** Deep deliberation stays in the source document, which
  remains authoritative; the deck points back to it (colophon) and never becomes a
  second authority.
