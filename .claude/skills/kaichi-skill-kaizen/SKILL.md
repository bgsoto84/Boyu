---
name: kaichi-skill-kaizen
description: Turn a discovered failure into the smallest set of skill edits that would have prevented it — trace the failure upstream through the agent chain, find every touchpoint that could have caught it, and write net-neutral changes that leave no trace of having been changed. Use this whenever a sprint closes, a review misses something it existed to catch, a card gets reworked, an agent repeats a mistake, or an operator says "we should update the skill", "add a rule for that", "why did that get through", "make sure this doesn't happen again", or "kaizen". Also use it when a finding feels like a win — a good catch is evidence something upstream produced a defect, and that origin is what this skill goes after. Operator-invoked only; never wire it into the dispatch loop.
---

# Improving the loop from a failure

## A finding is not a win

When a reviewer catches a defect, the instinct is to credit the catch. Resist it. **The catch is
evidence that something upstream produced something that needed catching**, and the reviewer is
the last place to look, not the first.

So the opening question is never *did the loop work?* It is: **why was there something to find?**

A loop where reviewers catch a lot is not a healthy loop. It is a loop paying for defects at the
most expensive point, and every catch is a receipt for work already wasted.

## Operator-invoked, deliberately

Nothing triggers this — not a closeout card, not a router verdict, not a planner classification.
An operator runs it when they judge it worth running.

That restraint is the point. A loop that edits its own instructions on every finding accumulates
rules faster than anyone reads them, and skills grow toward the length where nobody holds them in
their head and they stop changing behaviour.

## The procedure

### 1. State the failure and what it cost

What happened, and what it cost in work that had to be redone or thrown away. Cite commits,
review rounds, card ids. A failure that cost nothing is usually not worth an edit.

### 2. Trace it upstream to its origin

The catch tells you where it *surfaced*. The edit belongs where it *originated*, and usually at
several points in between. Walk back along the chain:

```
planner → router → reviewer → executor → dispatcher → sprint architect
        → ADR writer → design-doc writer → PRD writer
```

with each writer's reviewer beside it. A station is not only a `SKILL.md` — the behaviour may be
specified in an agent definition under `.claude/agents/`, or in the card or document template the
stage fills in. Check all three, because the right fix is often the one furthest from prose: a
question nobody remembers to ask becomes a field somebody has to fill, and its absence is then a
structural failure rather than an oversight.

At every station ask two things:

- **Could this stage have caught it?** If yes, that is a touchpoint even if the defect did not
  originate there. Defence in depth is cheap when the change is small.
- **Did this stage cause it?** Keep walking until the answer is yes. That is the origin, and the
  edit there matters most.

The common shape: a defect originates in a writer, survives its reviewer, is decomposed into cards
by the sprint architect, and is caught by a code reviewer six steps later. Five touchpoints, not
one.

### 3. Name the smallest change at each touchpoint

For every touchpoint, write the smallest edit that would plausibly have changed the outcome. A
sentence added. A clause narrowed. A question inserted into a list that already exists.

The scale to aim for is smaller than it feels. A step that told an agent to commit to a named branch,
without saying which repository the branch was in, sent the work into a repository nobody meant to
touch. The edit was four words — `in the local repo` — inserted into the sentence that already named
the branch. Rewriting that sentence, or adding a paragraph forbidding the other repositories, would
have carried the same rule at several times the weight.

Small is not modesty — it is what makes the change testable. A large edit that coincides with an
improvement teaches nothing, because you cannot tell which part worked. And a small edit that
fails is cheap to remove.

**Prefer narrowing an existing rule over adding a new one.** When a skill already says something
correct that nonetheless permitted the failure, the fix is usually a carve-out inside that rule,
not another rule beside it. Two rules that overlap will eventually disagree.

**Consider removal.** If a rule fired and produced the wrong behaviour, or describes a problem that
no longer exists, deleting it is an improvement. A skill that only grows is this process failing.

### 4. Write it so nobody can tell it was written

Two constraints govern the prose, and they are what separates a good edit from a scar.

**Net neutral.** Remove problematic text, or add helpful text — but do not add weight. No bold on a
sentence whose neighbours are plain. No capitals, no "CRITICAL", no "ALWAYS", no third exclamation
of a point the paragraph already made. Emphasis is a fixed budget spread across the document, and
every emphasised sentence quietly demotes the ones around it. A new instruction should read at
exactly the volume of the instructions beside it.

**No archaeology.** A reader of the current version must not be able to tell it changed. That means
no dates, no "previously this said", no "as of the X incident", no paragraph that only makes sense
as a changelog entry. The rule stands on its own reasoning or it does not stand.

This is harder than it sounds, because the incident is vivid while you are writing and the
temptation is to bring the evidence along. Put the evidence in the commit message, where the
history belongs. The skill is a set of instructions, not a record of how they came to be.

The test: read the paragraph you wrote as though you had never seen the failure. If it still
justifies itself, it is finished. If it reads as a reaction to something, it is not.

### 5. Dogfood, then preserve

Edit the skill in place and run with it — including skills the kaichi package ships. Dogfooding is
the point: a rule that has not been used is a suggestion.

Edits to kaichi's own skills are force-synced away by `kaichi update`, so the change has to live
somewhere that survives. That place is `skills/kaichi-loop-amendments`, the branch in the local repo that carries the
`.claude/skills/` and `.claude/agents/` trees with their own history. Commit the change there
directly. The operator points kaichi at that branch, so there is no hand-off to arrange and nobody
to notify. `send_feedback` carries the failure the rule came from, which a diff on its own does not.

A deployed skill is kaichi's artifact, not the adopting repository's source, so in a repository that
consumes kaichi the amendment branch is the only place these commits go. They do not reach that
repository's `main` — not by a merge, not by riding along in a feature branch, and not by branching
later work off the amendment branch. A skill change committed into an adopter's own history is one
the next `update` overwrites and the kaichi team never sees. Where the scaffold source itself lives,
the source file is the durable home and the amendment branch is unnecessary.

The exception is a rule that is only true here — one turning on this repository's layout, its
team's conventions, or its own infrastructure. Shipping that would make the skill wrong for
everyone who does not share the assumption, so it belongs in the colocated `SKILL.local.md`, which
update appends to and never overwrites. That case is rare. Most of what this procedure produces is
about the skill's own reasoning, and it travels.

Do not keep a second copy in a backup directory. A mirrored folder is a copy that drifts from the
one actually being loaded, and then two files disagree about what the rule is — which is the defect
this process exists to catch, reproduced by the process itself. One copy in the tree, history on
the branch.

### 6. Commit so the history carries what the skill does not

The skill has no archaeology, so the commit message is where it lives. Say what failed, what it
cost, which touchpoints you changed, and which you considered and left alone — a touchpoint
deliberately not changed is a finding worth keeping.

Subject line states the rule, not the act: `the smallest change at each touchpoint` rather than
`update skill with new rule`.

## When to stop

Most failures should end here without an edit. Stopping is a good outcome, and these are the
reasons for it:

- **It happened once and cost little.** One agent, one card, no rework. Noise.
- **No skill could have caught it.** A tool broke, an API failed, information was genuinely absent.
  Fix the tool.
- **You cannot write the question the stage should have asked.** If the edit will not come out as
  a specific sentence, the failure is not yet understood well enough to encode. Say so and stop.
