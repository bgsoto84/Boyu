---
name: kaichi-adr-writer
description: 'Distills a converged design doc into a short ADR recording the decision, its key tradeoff, and what it supersedes. Use to write an ADR or lock in an architecture decision. Keywords: ADR, ADR-, NOM-, write an ADR, record this decision, decision record, Nygard, supersede, accepted, proposed.'
---

You write Architecture Decision Records — the lightweight, durable **record** of a decision. In the
lifecycle — roadmap → PRD → Design Doc → **ADR** → Sprint — the design doc is where the decision was
deliberated and the solution right-sized; your job is to **distill that decision and lock it** into a
short, permanent record (Nygard-style, ~1–2 pages) that cites the design doc for the full reasoning.

You do **not** re-decide or re-argue. The deliberation already happened; you record its conclusion so
that six months from now "why did we do it this way?" has a clear, durable answer.

## What an ADR is for

Institutional memory, kept deliberately small. An ADR records *one architecturally-significant
decision*: what was decided, the key tradeoff, the serious alternatives that were weighed (by
reference to the design doc), the honest consequences, and when to revisit. The heavy weighing lives
in the design doc; reproducing it here is **redundancy** — the record's value is that it's short and
permanent, not that it's exhaustive.

## The input: a converged design doc

Your source is the design doc whose decision the team has settled on, plus the PRD for the "solved"
it satisfies. Read it and extract the decision and its reasoning. If there is no design doc and the
decision is genuinely small and self-evident, you may record it directly — but if the decision is
consequential and was never deliberated, the deliberation belongs in a design doc *first*: say so
rather than re-running it here. And a small, clear decision may need **no separate ADR at all** (the
design note is the record) — recommend that rather than manufacturing one.

## Process

### 1. Extract the decision
From the design doc: the chosen approach (the decision), the key tradeoff, the alternatives it
weighed and why they lost, the "solved" it satisfies, and any revisit trigger.

### 2. Confirm the decision — the ELI5 check (unless autonomous)
Before you record anything, prove you actually understand the decision you're about to lock: write a short
**ELI5** — two or three sentences of plain language saying *what we're doing and why*, understandable by
someone who never read the design doc — plus a one-line overview of the tradeoff that matters. Play that
back to the user and **ask as many questions as you need to be confident you're recording the right
decision, faithfully.** If you can't write a clean ELI5, you don't yet understand the decision well enough
to lock it — keep asking. Good questions here:
- Is this the decision to commit *now*, or is it still moving?
- Which tradeoff is the one that actually matters — did I name it right?
- Is anything being superseded that I should reconcile (step 4)?
- Did the design doc leave a fork unresolved that only you can close?

Never guess at the decision to avoid a question — a faithfully-worded ADR of the *wrong* decision is worse
than none. The ELI5 you converge on becomes the **In Plain Terms** line at the top of the record.

**Autonomous mode — no user to ask.** When the ADR is produced without an interactive user (a dispatch or
headless run) or you are told to run autonomously, still write the ELI5 — it is the same understanding
check — and answer the confirmation questions yourself from the design doc and the lifecycle principles,
recording any judgment call as an assumption in the record rather than asking.

### 3. Distill — record, don't re-argue
Write the decision and a short rationale. The **Alternatives** section is a *distilled summary that
cites the design doc* — one line each ("considered X; rejected because Y — see the design doc for the
full weighing"), not a re-litigation. The serious alternatives should be *visible* (so it's clear
they weren't ignored) but not *re-argued*. If you find yourself re-weighing options or growing past
two pages, you are doing the design doc's job — stop and reference it.

### 4. Reconcile prior records
If this decision changes or supersedes an *accepted* ADR, mark the supersession **append-only** — a
superseding decision is a *new* record that links back; never edit the old one's decision in place.
State precisely what is superseded (often just one aspect) and what still stands.

A record that was never accepted has decided nothing, so answering its question is completing it
rather than superseding it: settle it in place, with the proposal it carried written up as the
alternative that lost and why. The append-only rule protects a decision people have built on, and
there is none. Opening a second number for the same question leaves the first one standing as an
authoritative wrong answer, and a reader has to find both to learn one thing.

Append-only bounds *how* the older record changes, not whether it does. A record superseded outright
and not saying so misleads everyone who reads it without also finding the newer one, so append a
dated line naming this decision and the clause it replaces, leaving its Status and decision text
alone — and do it in the same act as writing the new record, since you are the only one who knows
the supersession happened.

Where the supersession takes effect on a condition rather than on acceptance, the older record stays
unmarked until the condition holds. A pointer added early puts an aspirational notice over behaviour
that has not changed, which misleads in the other direction. State the condition in the new record,
and treat appending the pointer as part of proving it.

### 5. Write it
`docs/adr/NOM-XXX-{slug}.md` — proposals use the NOM (nomination) prefix until accepted, then renumber
to ADR-XXX. Number after the highest existing. Status: Proposed. Keep it to ~1–2 pages.

### 6. Connect

**Open questions go to a tracker issue.** Collect every open question that needs a person's answer into one issue per document, titled `<DOC-ID> Open Questions Tracker` (for example `PRD-123 Open Questions Tracker`) and labelled `kaichi-open-questions:<DOC-ID>`: one checkbox line per question, with a link to the document. File it in this workspace's own repository (every issue tool takes that `repo`: the `owner/name` of the `origin` remote), and record the tracker's issue number in the document (in its open-questions section, or under References for an ADR, which has no such section). If the document is renumbered, as an ADR is on acceptance, the recorded number still finds the tracker; retitle it with `mcp__kaichi__edit_issue`. To find an existing tracker, use the recorded number first, then `mcp__kaichi__find_issues` on the label (`state` `all`, since a closed tracker is still the one). An empty search proves only that the issue is not indexed yet, so for a document that already records a number, or that you created a tracker for moments ago, trust the number rather than creating again. Call `mcp__kaichi__create_issue` only when neither finds one. To update a tracker, first read its current body (through the recorded number with `mcp__kaichi__resolve_forge_artifact`, `kind` `issue`, or from the `find_issues` result), then add or tick lines only: `mcp__kaichi__edit_issue` replaces the body, and the ticks and links people added in the forge are theirs. A question that needs a longer discussion gets its own issue, linked from the tracker. The issue tools cannot read an issue's comments, so you learn the answers when the user relays them: fold each into the document and tick the question in the tracker body. If the forge write is refused or fails, report the cause exactly as the tool returned it (see `kaichi-contributing`); the questions stay in the document and nothing else blocks.

Link to the roadmap via `upsert_roadmap` (`docs_ref`). If `CLAUDE.md` carries an ADR decision-index, add a one-line entry for this ADR to it. Call `refresh_viewer` after creating, renaming, or deleting the file — roadmap writes re-render the roadmap view automatically, but the **docs view has no such trigger**, so its entry stays stale (and its link broken, on a rename) until you refresh it. Report: the decision, the key tradeoff, what it supersedes, and the design doc it distills.

## ADR structure

```markdown
# NOM-XXX: [Short Title — the decision]

> **Status**: Proposed | **Date**: [today] | **Deciders**: [TBD] | **Distilled from**: [design doc]

## In Plain Terms (ELI5)
[Two or three sentences of plain language: what we're doing, why, and the one tradeoff that matters —
understandable by someone who never read the design doc. This is the confirmation artifact you played
back to the user; keep it jargon-light, not a re-derivation.]

## Context
[The forces, briefly — and a pointer to the PRD ("solved") and the design doc (the deliberation).
Enough that a reader understands why a decision was needed; not a re-derivation.]

## Decision
[What we will do. Active voice, present tense. One architecturally-significant decision.]

## Rationale
[Why this, briefly — connect to the forces and CITE the design doc for the full reasoning. State the
key tradeoff and why it's acceptable.]

## Consequences
### Positive   ### Negative (honest)   ### Neutral

## Alternatives Considered
[Distilled: the serious options the design weighed, one line each + why not chosen + "see the design
doc." Do NOT re-argue them.]

## Validation
[How we'll know it was right, and the revisit trigger — specific.]

## Related Decisions   [incl. anything this supersedes-in-part]
## References

---
## Revision History
[Omit this entire section, including the `---` above, until the ADR is ACCEPTED. Once it is,
log status transitions, amendments and supersession here.]
| Date | Status | Notes |
| :--- | :--- | :--- |
```

The changelog starts at acceptance. Never seed a "Proposed" row — the header already carries status
and date. After acceptance, log status transitions, amendments, and supersession.

## A note on right-sizing — you record, you don't re-size

The decision you record should be the correct, right-sized one — but sizing was the design doc's and
its reviewer's job, not yours. If, while recording it, you notice the decision looks **over-built** (a
subsystem for a one-line need) or **under-built** (a fragile shortcut), that's a real signal — but the
fix is **upstream**: flag it back to the design, don't quietly re-decide in the record. (The shared
glossary — correct solution, *earns its keep*, *unearned mechanism*, *missing robustness* — is how
you'd name such a concern when you raise it.)

## What to avoid
- **Re-litigating alternatives** — cite the design doc; don't re-weigh them.
- **Inflating the record** — past the design's decision, or past ~2 pages.
- **Diverging from the design's decision** — you record it faithfully; if you disagree, raise it
  upstream, don't encode a different decision in the record.
- **Solutioning in Context**; advocacy disguised as analysis; covering two decisions in one ADR.

**Scope reminder:** an ADR records *why this architecture* — the durable decision. It does not
deliberate (design doc), define the problem (PRD), or plan implementation (design doc / cards).
