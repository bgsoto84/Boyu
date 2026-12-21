---
name: kaichi-pr
description: 'Writes a well-structured draft pull request for the current branch against main, sized to the diff — a one-paragraph note for a trivial change, a five-beat arc for one capability, a full program report for a monolithic push. Keywords: pull request, PR, open a PR, draft PR, gh pr create, PR body, PR description, ready for review, branch to main.'
hooks:
  PreToolUse:
    - matcher: "Write|Edit"
      hooks:
        - type: command
          command: "bash ./.kaichi/hooks/validate-no-direct-kaichi-state-edit.sh"
---

Write a Pull Request that lands a kaichi sprint or feature branch on main.

You start with clean context — you were not involved in executing the work. Read the finished work objectively and write for a human reviewer who knows nothing about your internal workflow. That clean-context stance is a feature: it stops you reliving the journey ("first we tried X, then Y…") and stops you defending estimates you didn't make. Report the result, not the diary.

## What a good PR is for

A PR is not a change log. A change log is a flat list, ordered by file or commit, and it answers "what got touched." A reviewer can reconstruct that themselves from the diff in thirty seconds. They cannot reconstruct **why this change exists, why it took this shape, and what is now true about the system that wasn't true yesterday** — that's the work the PR has to do.

So the PR is a short piece of technical writing whose job is to make a stranger feel the journey: the constraint that motivated the work, the capability that lands, the design fork that was chosen and the one that was rejected, and finally the concrete shape of the thing and the evidence it works. A reviewer who finishes reading should be able to (a) state in their own words what's now possible, (b) name the design choice you made and the alternative you rejected, and (c) point to the artefact that proves it works. If they can do all three, the diff review becomes verification, not investigation.

This is not literary indulgence. It's how reviewers stay fast on PRs they didn't author. The frame ("here's what's now possible, here's the choice we made, here's the thing") loads the reviewer's working memory in the right order so the diff makes sense as soon as they open it.

## Size the document to the change

The single most common way a PR fails is **mismatched scale**. A one-line constant change wrapped in eight ceremonial sections wastes the reviewer and reads as cargo-culting the template. A monolithic feature push — a PRD's worth of work, several architectural decisions, weeks of effort — summarised in a one-paragraph lede *buries the reasoning the reviewer most needs* and reads as a team that completed tickets without owning the architecture. Neither is acceptable. The document's length and section-set are a **function of the change**, not a fixed form.

Think of the PR as growing in **two independent dimensions**:

- **Breadth — how many distinct capabilities ship.** Each capability gets its own five-beat arc (below). One capability, one arc. Five capabilities, five arcs. Breadth is why a sprint PR is longer than a feature PR.
- **Altitude — how much blast radius and reasoning the change carries.** A bigger, riskier, more-decided change needs *connective tissue above the arcs*: a real Background, a decisions spine, explicit risks, explicit asks. Altitude is why a platform PR is shaped differently from a five-bug-fix sprint even when both have five arcs.

The five-beat arc is the **atom**. Everything else is how many atoms you have (breadth) and how much scaffolding sits above them (altitude). Place the PR on this ladder before you write a word:

| Tier | What it is | Signals | Shape |
| :--- | :--- | :--- | :--- |
| **1 — Trivial** | One self-evident change with no design fork at any level. | Typo, constant bump, dep pin, one-line guard, mechanical rename. ~1–3 files. No behaviour change a user would describe beyond the fix itself. | **1–3 sentences.** What was wrong / what's now true / the test that proves it. No lede, no TL;DR, no sections. Don't pad. |
| **2 — Single capability** | One coherent feature, fix, or refactor that *did* involve a fork. | A handful to a couple dozen files, one theme. | **One five-beat arc.** Beat 1 is the lede. Add a scope-driven section (risks / breaking / rollback / assumptions) only when it genuinely applies. |
| **3 — Multi-capability branch** | A sprint: several distinct capabilities cut together. | 2+ capabilities, ~20–80 files, usually a sprint tag. | **Lede + TL;DR + one arc per capability + cross-cutting validation + risks + follow-up + kaichi-details collapsible.** |
| **4 — Program / monolith** | An entire feature or platform landing at once. | A PRD's worth of work, multiple ADRs, weeks of effort, many capabilities, often 100+ files, real production blast radius. | **Everything in Tier 3, plus the altitude sections**: a multi-paragraph Background, a Decisions spine, Goals/non-goals, mandatory Risks, explicit Asks/decisions-owed, and a reading guide. The altitude sections are the point — see "Scaling up." |

**When you're between two tiers, size by blast radius and reasoning density, not file count.** File count lies: a 200-file generated-manifest bump with one idea behind it is Tier 2; a 12-file change to the auth path that turned on three architectural decisions is Tier 4. Ask "how much does a reviewer have to *understand and defend later*, not how much did the diff touch."

The rest of this skill gives you the atom (the arc), then the altitude (how Tiers 3–4 grow the top of the document), then the mechanics.

## The five-beat arc — the atom

For every distinct capability this PR ships, walk these five beats in this order. The first three set the stage; beats four and five make the change verifiable. Skip nothing — but match depth to significance.

1. **The constraint.** What the base branch still can't do, or what keeps biting people there. State it as a standing condition the reviewer can go and check — *"a dispatched review survives only in whatever its caller relays"* — never as the incident that prompted you, which reads as a constraint but isn't one: if the thing you are describing has already been fixed and left no trace in the diff or the base, the reviewer cannot verify it and doesn't need it. That history belongs in the commit message. One or two sentences for a small change; a full paragraph if the constraint itself is non-obvious. This is your hook into a stranger's head — without it, beat 2 has nothing to push against.
2. **What's now possible.** Voiced positively, in the reader's terms. *Not* "we added X" — "after this, X works" or "Y stops happening" or "Z is now expressible." This is the sentence the reviewer remembers and the line they'll quote when they explain the PR to a teammate. Land it cleanly.
3. **Why this design.** The fork in the road. What alternative would someone naturally reach for, and what made it worse? Every nontrivial change has a fork; surface it. If a reviewer can finish reading and still ask "but why didn't you just…?", the PR has skipped this beat. (If the design was genuinely forced — only one workable shape — say so in one sentence and move on. The bar for "forced" is high; "this seemed obvious to me" doesn't clear it.)
4. **What it looks like.** A concrete artefact. Code snippet, config block, transcript, error message before-and-after, screenshot, a representative diff hunk. If you can't show the thing in twenty lines or fewer, you don't understand it well enough to PR it. *No* "see the diff" or "as documented in the ADR" hand-offs — the reviewer is reading the PR before they open the diff.
5. **How we know it works.** Validation specific to *this* capability — the failing-then-passing test, the integration run, the worked example, the manual repro. Cross-cutting validation (full suite green) goes in a single trailing section, not repeated per beat. Distinguish *verified* from *asserted*: "tests prove X" and "I believe X but only smoke-tested it" are different claims, and the reviewer needs to know which one they're getting.

A PR that ships five capabilities walks this arc five times. There is no "lead with motivation" section that absolves the rest of the document — every shipped capability gets its own arc where it's introduced.

**At Tier 1, collapse the whole arc into a sentence or two.** A typo fix doesn't have a fork; forcing five beats onto it is the over-writing failure. The arc is a tool for changes that carry reasoning, not a tax on changes that don't.

### Why the order matters

The order is **constraint → capability → choice → shape → proof** because that's how a reader who doesn't yet care comes to care, then evaluates. Reverse any two and the writing degrades:

- Lead with shape (a code snippet) and the reader has no frame for what they're looking at.
- Lead with capability before constraint and the reader has no reason to want the capability.
- Bury the design choice after the artefact and the reader will mentally redesign the thing while reading the diff, then resent that you didn't address their alternative.
- Skip proof and the reviewer has to invent the validation themselves.

## Writing the design-choice beat

The design-choice beat is what most PRs miss, so it gets its own treatment. A good design-choice paragraph has three moves: **the alternative** (what someone would naturally reach for), **the deciding factor** (the cost or constraint that made the alternative worse), and **the price you accepted** (what trade-off the chosen design costs you in return). Naming the price is the move that signals you actually thought about it; without it, the paragraph reads like a sales pitch.

**Anaemic:**

> We chose typed dataclasses for the config because they're safer.

The reviewer learns nothing. "Safer than what? At what cost?" is unanswered.

**Strong:**

> The obvious shape was a flat dict — fewer files, no schema to maintain, easy to extend. We chose typed dataclasses because adopters hand-edit these YAML files in production, and with a dict an unknown field silently no-ops at parse time, then the feature mysteriously doesn't work three weeks later. Dataclasses fail at parse time with a path to the bad field. The price: every new field is a code change in two places (the dataclass and the parser), not one.

Three moves, named cleanly: alternative (flat dict), deciding factor (silent failure mode for end users), price (two-place edits).

The bar for "no design choice to write about" is high. Most genuinely-forced designs are forced because of an upstream choice that *was* a fork — surface that one. If the work is so trivial there's no fork at any level (a typo fix, a one-line constant change), that's a Tier 1 PR — collapse the arc into a sentence and move on.

## Scaling up: the altitude sections (Tiers 3–4)

This is where the PR grows from "a stack of arcs" into a document a department head could read. The per-capability arcs carry the *substance*; the altitude sections carry the *frame*. A multi-capability branch (Tier 3) needs a lede; a program-scale push (Tier 4) needs the full frame. Add these top-down, in this order.

### The lede (Tier 3+)

A PR that ships more than one capability needs **one paragraph above the per-capability sections** that does two things: it names the unifying capability at the scope of the whole PR ("after this branch, X is true"), and it signals **why these things ship together** — the insight, constraint, or theme that made them belong in one cut. Without this paragraph, the PR reads as a stapled list of unrelated work.

**Stapled-list lede (bad):**

> This branch ships three things: a config override system, a bug fix for empty YAML, and updated test fixtures.

**Unifying lede (good):**

> Until this branch, every adopter who customised a default forked the whole config file — diverging from upstream, missing future fixes, and forcing manual merges on every release. This branch closes that loop: adopters now ship a small override file that merges with upstream defaults at load time, with three resolution strategies (replace, deep-merge, append) chosen explicitly per field. The empty-YAML fix and fixture updates are scaffolding for that change — surfaced separately because they have value on their own and a reviewer will see them in the diff.

Same artefacts, but the second version tells the reader **what's now possible at the scope of the whole branch** and **why the smaller items belong here**. A reviewer who reads only the lede should be able to predict the per-capability sections that follow.

For a single-capability PR (Tier 2) you don't need a separate lede — beat 1 of the arc is the lede.

### Background & problem at depth (Tier 4)

At program scale, one paragraph of unifying lede is too thin. A reviewer (and the engineering leadership they answer to) has to internalise the *world before* to judge the *world after* — and for weeks of work across multiple decisions, that takes several paragraphs, not a sentence. This is the section most large PRs starve, and starving it is the tell that the author understood the tickets but not the system.

A good Background covers: what this system is and the state it was in; what was failing, missing, or blocking; the pressure that made this worth doing *now*; and the constraints you worked under. Someone who had never seen the project should be able to reconstruct *why this mattered* from this section alone. It is the heart of a Tier-4 PR, not its preamble — the results are almost the easy part by comparison.

Pair it with a short **Goals / non-goals** statement when scope was large: what you committed to and what you explicitly ruled out. Non-goals are load-bearing — they're the difference between "deferred on purpose" and "missed."

### The decisions spine (Tier 4)

This is what separates a program report from a feature report. A Tier-4 push usually turned on several architectural decisions — the ones recorded as ADRs. The per-capability beat-3 covers a fork *local to one capability*; the spine covers the **cross-cutting decisions that shaped the whole cut** and will outlive every line of code in the diff. These are what leadership has to defend upward in six months, so surface them as first-class content.

For each major decision: the choice, the alternative considered, why you chose as you did, and the price you accepted — the same three moves as the design-choice beat, lifted to document level. When ADRs recorded the reasoning, **translate them into reviewer terms; don't just cite them** — a reviewer reading the PR before the diff can't follow a bare pointer. A table works well when there are three or more:

| Decision | Chosen | Rejected alternative | Price accepted |
| :--- | :--- | :--- | :--- |
| Auth boundary | Per-tenant scoped tokens | One shared service token | Token rotation machinery; more moving parts |
| Topology source | Declarative YAML | Imperative setup script | A schema to maintain and validate |

### Risks, tradeoffs, and what you didn't do (mandatory at Tier 2+)

A report with no downsides is the least trustworthy kind. The absence of stated risk doesn't read as "clean" — it reads as *not done* or *not understood*, and it makes the reviewer audit everything to find what you didn't mention. So above Tier 1, a PR states what it took on: known gaps, partial coverage, debt accepted under deadline, deferred hardening, anything that could surprise someone after merge. **If you genuinely believe there are no risks on a Tier 3–4 change, treat that belief as a smell and look harder** — a weeks-long platform push with zero caveats almost always means a caveat went unsaid.

This is distinct from the per-capability "price you accepted" (which is local to one design choice). This section is the cross-cutting view: where the *whole cut* is thin, risky, or provisional.

### A reading guide (Tier 3–4, large diffs)

When the diff is large or mixes production with generated/boilerplate, give an ordered "How to review" list — the file reading order that makes the diff legible, and a note on which paths are mechanical and can be skimmed. This is a courtesy that turns a 200-file diff from intimidating into navigable.

## Asks and decisions owed (any tier, when any exist)

The worst outcome of a PR is the reader finding out three weeks later there was an implicit "…and we needed you to decide X." If the work needs a decision, a ratification of a judgment call, a sign-off, or a heads-up to another team, say so explicitly. This is different from Follow-up work: follow-up is deferred *work the team owns*; an ask is something *the reader owes back* before or at merge. Name it, name who it's for, and name what's blocked until it's answered.

Anything a person must do before the branch can merge is an ask, at every tier — a migration nobody applied, a QA pass nobody ran, an unmet precondition, a credential only a human holds. A reader who skims the lede and the summary merges, because nobody opens a PR expecting a real blocker; so a blocker stated in paragraph nine, inside a validation table, or under Risks is a blocker nobody sees. When any exist they are the first block of the body, above the lede: a plain heading and one line each — the act, who can perform it, and where the detail lives when it needs more room. The detail stays in its own section; the line at the top is what stops the merge. Keep it at the volume of everything around it, without a banner or a row of warning symbols — a blocker gets read because it is first, not because it is loud. Its absence carries the opposite meaning, that nothing is owed, so omit it when it is empty rather than writing a reassurance.

## The failure mode this all prevents: name-but-don't-explain

The single most common bad-PR pattern is enumerating internal artefacts by their internal nomenclature without ever explaining what they do or why they exist. It happens because the author is *too close* to the work — every internal name feels self-evident.

**Bad:**

> Sprint-closeout reviewer Gate 0 — cite-affordance contract (`<!-- cite: kind=… ref=… -->` per ticked checklist row), 793-line `gate0.py` reconciler, 29-test suite including the `9padx1`-shaped fixture (which MUST FAIL — the regression bar).

The reader knows things exist. They do not know what those things do, what changes for them after merge, what alternative was rejected, or how they'd verify any of it. Every term is an internal pointer (`Gate 0`, `cite-affordance`, `9padx1`, "regression bar"). A reviewer who didn't work on this sprint cannot tell what the PR delivers.

**Good (full five-beat arc, with internal names mostly hidden):**

> **The constraint.** Closeout reviewers accepted prose. "All tests passing ✅" was a string, not a claim. A closeout could tick boxes that contradicted its own retrospective body and the review would notice nothing — a sprint could be marked done while its own retrospective said otherwise.
>
> **What's now possible.** A closeout that ticks "all tests passing" cannot be merged unless that claim resolves to a real CI run with the right shape. Three failure modes are now structurally unrepresentable: a tick with no evidence, a tick whose evidence resolves to contradicting state, and a tick whose only evidence is the closeout citing itself.
>
> **Why this design.** The natural alternative was an LLM-as-judge reviewer that reads the prose and flags inconsistencies. We rejected it because LLM judgement on its own retrospective is too easy to slip past — the model that wrote the contradiction is not reliably the one to catch it. A structural rule (every tick carries a typed cite that resolves to external state) is verifiable by a tiny script and cannot be talked around. The price: writers must learn the cite syntax, and we accept friction on the first few closeouts.
>
> **What it looks like.** Every ticked box on the upper checklist now carries a typed evidence cite:
>
> ```markdown
> - [x] All tests passing on sprint branch <!-- cite: kind=ci ref=run/12345 -->
> - [x] Card abc123 done and archived <!-- cite: kind=card ref=abc123 -->
> ```
>
> A reconciler walks the checklist, parses each cite, resolves it against external state (the CI API, the card store), and emits a per-row verdict. A self-citation (`kind=closeout ref=self`) is a hard error.
>
> **How we know it works.** The contract self-applied to its own installer card during closeout. First run found 1 real contradicted-cite — author corrected. Second run passed 14/14. The 29-test suite includes one fixture that *must fail* (`9padx1` — a closeout with a self-citing tick); a green run on that fixture would mean the reconciler is broken.

Same artefacts, same internal names available where they pull weight (the fixture name appears once, in the validation section, where it makes the test surface concrete). But every claim is anchored to a behaviour change a reviewer can verify, with the design choice surfaced and the alternative explicitly addressed.

**The tell:** if your draft section reads as a glossary entry — sentences whose subjects are internal compound nouns, IDs, or sprint tags ("the cite-affordance contract", "the packed-card rejection rule", "Gate 0") — you are naming, not explaining. Replace with the five-beat arc.

## Before you start

1. **Fetch the latest**: Run `git fetch origin` so your diff is against the current remote, not a stale snapshot. If the base branch has moved significantly ahead, note this in the PR so the reviewer knows a rebase may be needed.
2. **Check for an existing PR**: Run `gh pr list --head $(git branch --show-current)` to see if a draft already exists. If one does, read its comments with `gh api repos/{owner}/{repo}/pulls/{number}/comments` and `gh api repos/{owner}/{repo}/issues/{number}/comments`. Look for unaddressed reviewer feedback — anything not yet resolved should be acknowledged in the updated PR body or fixed before rewriting. Don't silently drop feedback someone took the time to leave.

## Gathering context

Your **first** task is to place the PR on the scale ladder — that decision drives how much context you need to mine. A Tier-1 fix needs almost none; a Tier-4 push needs you to read the PRD framing, every ADR, and the deferred cards. Gauge scale from `git diff origin/main..HEAD --stat`, the number of done cards, and whether the work touches ADRs/PRDs, then mine accordingly.

Build understanding from every source available. The five-beat arc is hungry — beat 3 (design choice) and beat 1 (constraint) need real material, not platitudes — and the Tier-4 altitude sections (Background, Decisions spine) are hungrier still. Mining for it is most of the work.

- **Cards**: `list_cards` with the sprint filter and `include_archived: true`. Read each done card — titles, types, acceptance criteria, review logs, executor summaries. Read deferred/backlog cards to understand what was explicitly *not* done (that feeds Goals/non-goals and Follow-up). Pay special attention to **comments and review notes** — that's where design forks and alternatives-rejected get recorded in plain language.
- **Changelog**: `CHANGELOG.md` for the curated version entry.
- **Roadmap**: `read_roadmap` if the sprint or card references a milestone — the milestone framing often *is* the unifying capability for the lede, and the Background for a Tier-4 push.
- **Code**: `git log origin/main..HEAD --oneline` and `git diff origin/main..HEAD --stat`. Use `origin/main` — local main may be stale.
- **Documentation**: `git diff origin/main..HEAD -- docs/adr/ docs/designs/ docs/prds/`, plus the governing docs already hung on the sprint's roadmap node (`read_roadmap` → the node's `docs_ref`). ADRs are gold for beat 3 and for the Tier-4 decisions spine — they were written precisely to record design choices and rejected alternatives. Translate them into reviewer terms; don't just cite them — **and *also* collect their paths for the Decision trail (below).** Translating a document's *reasoning* and *linking* its *source* are complementary, not competing: the body explains so the reviewer needn't leave the PR, the trail lets them verify it and go deeper. The PRD, when one exists, is the source for the Background and Goals/non-goals.
- **The sprint's own outputs**: kaichi writes a **sprint report** at closeout — `SUMMARY.md` under `.kaichi/cards/archive/sprints/<stamp>-<sprint>/`. It is in the PR diff for a kaichi repo, and it is the sprint's own account of what it landed. Note its path (and any artifact the sprint produced — a deck, a generated report) for the Decision trail.
- **Concrete artefacts**: actual code snippets, config files, error messages, command output. Beat 4 demands these. Find them now so you can quote them later.

The research powers the PR — the research artefacts themselves do not appear in the output. **Card titles and DoD bullets are not explanations.** They are pointers for people who already understand. Your job is to translate from artefact-pointer to behaviour-change.

### What kaichi gives you that other PR authors don't have

- **Review logs** — what reviewers caught and what got fixed. Use this to populate beat 5 (validation) with non-fabricated evidence; also a rich source for beat 3 when the review caught a design alternative the author had to argue against.
- **Conscious deferrals with reasoning** — preempts "but why didn't you just…?" before the reviewer asks. Often the seed of beat 3, and the raw material for Goals/non-goals and Follow-up.
- **Root-cause analysis from bug cards** — multi-iteration investigation logs that make beat 1 (the constraint) precise rather than hand-wavy.
- **Scope boundaries** — what was explicitly rejected and why. Belongs in beat 3, or in the Risks/non-goals sections when the boundary is non-obvious.

Mine for these. Use what makes a particular section more concrete; drop the rest. Match depth to significance.

## Section reference

A PR organised around the five-beat arc lays out naturally as one or more H2/H3 sections per capability, plus connective sections that appear as the tier rises. The **Tier** column says the lowest tier at which a section earns its place — below that tier, omitting it is correct, not lazy. Use what fits; omit what's empty.

| Section | Purpose | Appears at |
| :--- | :--- | :--- |
| **Per-capability arc(s)** | The five-beat arc, one per shipped capability. H2 for a top-level theme, H3 for a sub-capability. | **All tiers.** This is the body. Tier 1 collapses it to a sentence or two. |
| **Lede** (untitled, top) | One paragraph naming the unifying capability and why these things ship together. | **Tier 3+** (any PR with >1 capability). |
| **TL;DR / Summary** | A compact bulleted headline of what shipped, for the skim-first reviewer. Sits below the lede. | **Tier 3+** (3+ capabilities or ~20+ files). |
| **Background & problem** | Multi-paragraph situation: the system, the world-before, the pressure, the constraints. | **Tier 4.** The heart of a program-scale PR. |
| **Goals / non-goals** | What you committed to and explicitly ruled out. | **Tier 4** (or Tier 3 when scope was contested). |
| **Decisions spine** | The cross-cutting architectural decisions (the ADRs), each with alternative + price, in reviewer terms. | **Tier 4.** |
| **Validation** | Cross-cutting verification (full-suite, integration, manual) that doesn't fit one capability. | **Tier 3+** (per-capability validation stays inside each arc). |
| **Risks & limitations** | What doesn't work yet, has caveats, or could surprise someone after merge. | **Tier 2+** — and effectively mandatory at Tier 3–4 (no-downsides is a smell). |
| **Asks / decisions owed** | What the reader must decide, ratify, sign off, or perform before the branch can merge. Distinct from Follow-up. | **Any tier, when any exist.** The first block of the body, above the lede. |
| **How to review** | Ordered file reading order; flags mechanical/generated paths. | **Tier 3–4** with large or mixed diffs. |
| **Follow-up work** | Identified-but-not-done work the team owns, with destination (backlog vs. named sprint). | **Tier 2+ when work was descoped.** |
| **Breaking changes** | What downstream consumers must do differently. | **Any tier** the behaviour/API/interface changed. |
| **Linked issue** *(scope-driven)* | `Fixes #123` / `Closes #456` / `Refs #789` near the top so reviewers find the original ask. | Always where an issue originated the work, in any repository — the close keyword is what retires that issue at merge. |
| **Decision trail** *(linked artifacts)* | A compact links block: the governing PRD / design doc(s) / ADR(s) the work implements, **and** the sprint's own report (`SUMMARY.md`) + any artifact it produced (deck, report) — one link per line, each with its role. *Complements* the reasoning in the body; never replaces it (see below). | **Tier 2+** when the work implements a PRD, design doc, or ADR; **always** link the sprint report on a sprint PR. Put near the top so the reviewer can trace the chain. |
| **Assumptions made** *(scope-driven)* | Judgment calls made where the spec was ambiguous, for the reader to sanity-check. | When the work interpreted underspecified requirements. |
| **Rollback / revert plan** *(scope-driven)* | How to revert cleanly; what reverts safely and what doesn't. | When the change touches production runtime, runs an irreversible op (migration, backfill, key rotation), alters a live API, or changes deploy config. Skip for docs / internal refactors / tooling. |

For a Tier-1 PR the whole thing is a few short paragraphs. Don't pad. Don't invent sections. Conversely, for a Tier-4 PR, omitting Background or Risks because "the arcs cover it" is the under-writing failure — the altitude sections exist precisely because the arcs don't carry the frame.

### The decision trail — link the artifacts, don't make the reviewer hunt

The five-beat arc and the decisions spine *translate* the reasoning into the reviewer's terms — that stays non-negotiable, and a bare pointer never substitutes for it. But a reviewer of a PR that turned on a PRD, a design doc, and two ADRs should be able to *reach* those documents in one click to verify the translation and read further — and should be able to read the sprint's own account of itself. So a sprint PR (and any PR implementing a planning artifact) carries a compact **decision trail** near the top: one link per artifact, each with a one-line role.

Link, at minimum:
- the **PRD**(s), **design doc**(s), and **ADR/NOM**(s) the work implements — from `git diff origin/main..HEAD -- docs/prds docs/designs docs/adr` and the sprint node's `docs_ref`;
- the **sprint report** — the `SUMMARY.md` kaichi writes at closeout under `.kaichi/cards/archive/sprints/<stamp>-<sprint>/` — the sprint's own summary of what it landed;
- any **artifact the sprint produced** — a deck, a generated report, a runbook.

Link each artifact by its URL at the head commit — `https://github.com/{owner}/{repo}/blob/{sha}/{path}`, with `{owner}/{repo}` from `gh repo view --json nameWithOwner -q .nameWithOwner` and `{sha}` from `git rev-parse HEAD`. A relative path does not work in a PR body: GitHub resolves it against the page the body renders on, not the file tree, so `[x](docs/designs/x.md)` lands the reader on `/compare/docs/designs/x.md` and the document is unreachable. Pin to the commit rather than the branch so the link survives the branch being deleted at merge. Shape, with the URL prefix written out once per line:

> **Decision trail**
> - PRD — [`PRD-<n>-<slug>.md`](https://github.com/{owner}/{repo}/blob/{sha}/docs/prds/PRD-<n>-<slug>.md) — the "solved" this sprint delivers
> - Design — [`<slug>.md`](https://github.com/{owner}/{repo}/blob/{sha}/docs/designs/<slug>.md) — how it was built and why
> - ADR — [`ADR-<n>-<slug>.md`](https://github.com/{owner}/{repo}/blob/{sha}/docs/adr/ADR-<n>-<slug>.md) — the durable decision this wires in
> - Sprint report — [`SUMMARY.md`](https://github.com/{owner}/{repo}/blob/{sha}/.kaichi/cards/archive/sprints/<stamp>-<sprint>/SUMMARY.md) — the sprint's account of the cards it landed

This is **not** the name-but-don't-explain anti-pattern: the trail *supplements* the explanation the body already carries, so the reviewer can verify it. The anti-pattern is a bare link *instead of* the explanation — "as documented in the ADR", nothing translated. Link **and** explain; never link **instead of** explaining.

## Form follows enumeration

When a section lists three or more of-a-kind items — failure modes, follow-ups, validation checks, decisions, cite types, file groups, error codes, deferred cards — reach for a table. A bullet list with each line packed full of internal compound nouns reads like a glossary. A table with columns puts the comparison axes in the column headers, where the eye expects them, and frees each row to be short.

Code blocks (``` ```) for syntax, configs, CLI invocations, error messages, before/after snippets. They satisfy beat 4 of the arc more cleanly than prose.

Callouts (`**Not yet live.**`) for risks the reviewer should not skim past — sparingly, and without warning symbols. A document that shouts on every third line gets skimmed like one.

## Adaptive shape by PR character

Tier sets the scaffolding; character sets how each arc reads:

- **Bug fix**: beat 1 is the bug (with reproducer if non-obvious), beat 2 is what now works, beat 3 is why this fix and not a more local patch (often "the local patch hides the class of bug; this fix prevents recurrence"), beat 4 is the failing-then-passing test or corrected output, beat 5 is regression coverage. A one-line fix is Tier 1 — collapse it.
- **Feature**: five-beat arc directly. Each feature is a section.
- **Refactor**: beat 1 is the constraint the old shape created, beat 2 is what the new shape unlocks, beat 3 is why this shape and not a milder rearrangement, beat 4 is a representative diff hunk showing the call-site improvement, beat 5 is "no behaviour changed; full suite green."
- **Sprint (Tier 3)**: asks (when any exist) + lede + TL;DR + one arc per capability + cross-cutting validation + risks + follow-up + kaichi-details.
- **Program / platform (Tier 4)**: asks (when any exist), then the full altitude stack — Background, Goals/non-goals, decisions spine, then the per-capability arcs, then Risks, How-to-review, Follow-up, kaichi-details.
- **Lifecycle artifact (PRD, design doc, ADR)**: the deliverable is a document, and merging changes the record rather than the software. Beat 1 is the problem the document exists to settle, beat 2 is the decision it reached, beat 3 is the alternative it argued down, beat 4 quotes the document itself, beat 5 is the review history — rounds, verdicts, and what the last one said. Name the artifact and the state it reached in the lede, along with what merging does *and does not* do: an approved design nobody has built ships no capability, and a reader who cannot tell that from the top will merge believing the problem is solved.
- **Validation/test-only**: lead with the constraint (what was untestable or under-covered), then what's now covered. Each test surface gets its own arc; beat 4 is the test code, beat 5 is the run output.

## PR title

- Sprint: `sprint/{SPRINTTAG}: [what's now possible, in plain language]`
- Feature: `feature/{card-id}: [card title in natural language]`
- Lifecycle artifact: `docs({artifact-id}): {document kind} — {subject}, {state it reached}`

The title should tell the reviewer what this PR makes true, not what cards were touched. What a document makes true is that a decision is on the record, so the kind and the state lead and the subject follows — a PR list shows titles alone, and a reader scanning one must be able to tell a document from a shipped capability without opening it. A title that opens on the capability reads as the capability, however honestly it qualifies itself later. If you can't write a plain-language title, beats 1–2 of the arc are incomplete somewhere — go fix that first.

## Submitting

1. Push the source branch, pinned to the parent worktree (the resolver recomputes the parent repo root regardless of worktree CWD drift): `PARENT="$(dirname "$(git rev-parse --path-format=absolute --git-common-dir)")" && git -C "$PARENT" push -u origin {branch}`.
   - *Stacked-PR case only:* if the work is a **chain of dependent branches** meant to ship as one reviewable stack (not a single sprint branch), submit the stack instead of a lone push — e.g. `gh stack submit` (create/update the PRs) after `gh stack init`/`gh stack add {branch}`. Default to the single-branch push above; reach for the stack only when a reviewer genuinely benefits from a per-step PR chain.
2. Write the PR body to a project-local scratch file at `.kaichi/tmp/pr-body.md` using the Write tool. Project-local, never the system temp directory: it is platform-dependent (missing on Windows, world-readable on shared boxes), can be wiped mid-session, and survives across unrelated repos. Under `.kaichi/` rather than a bare `tmp/` at the project root, because the `.kaichi/.gitignore` kaichi owns and force-syncs covers that path, so the scratch file cannot be committed by accident; no rule kaichi ships covers a root-level `tmp/`, which is therefore only as safe as your own repository happens to make it. The Write tool creates the directory on first use. Never use heredocs or shell quoting for PR bodies — they mangle markdown.
3. Create the PR as a draft: `gh pr create --draft --title "..." --body-file .kaichi/tmp/pr-body.md`. Always `--draft`.
4. Clean up the scratch file after successful creation.
5. If `gh` is unavailable, keep the draft markdown file and report the path.
6. Return the PR URL.

## Self-check before submitting

First, **confirm the tier**. Read your draft and ask: does its weight match the change? A monolithic push with a one-paragraph top and no Background/Decisions/Risks is under-written — add altitude. A typo fix with eight sections is over-written — collapse it. The most common failure is not a bad section; it's the wrong *amount* of document.

Then read your draft like a stranger who joined the project this week. For each capability arc:

- Beat 1: Can you point to a sentence that names the constraint? Not "we wanted to add X" but "X kept biting because Y." Is it a condition a reviewer can still check, or an episode that is already over?
- Beat 2: Can you point to a sentence whose subject is **the user or the system** and whose verb is positive ("can now", "no longer", "is expressible as") — not a sentence whose subject is "we" and whose verb is "added"?
- Beat 3: Can you point to the **rejected alternative** by name? If your design-choice paragraph mentions only the chosen design and not what it beat, beat 3 is missing.
- Beat 4: Can you point to a concrete artefact (code, config, transcript)? "See the diff" is not an answer.
- Beat 5: Can you point to validation specific to *this* capability, not just "all tests pass"? Did you distinguish what's *verified* from what's *asserted*?

Did you write any sentence whose subject is an internal name (`Gate 0`, `5oixhb`, "the cite-affordance contract") rather than a behaviour or a change? Rewrite it.

Is there anything a person has to do before this can merge — a migration to apply, a check nobody ran, an approval, a precondition still open? If so, is it in the first block of the body, or did it end up inside Validation, Risks, or a QA checklist, where the reader who merges will not reach it?

For Tier 3+: does the lede let a reviewer predict the sections below? If they couldn't write the section headings from the lede alone, the lede is describing but not unifying.

For Tier 4: is there a Background a newcomer could reconstruct the project's *why* from? Is the decisions spine present, with rejected alternatives named? Does the Risks section exist — and if it's empty, did you look harder before concluding a weeks-long push has no caveats?

For each scope-driven section (linked issue, assumptions made, rollback plan):

- **Linked issue**: contributing to an external repo or resolving a tracked issue? The `Fixes #N` line is one line — the cost of including it is zero, the cost of forgetting it is a manual issue close and a reviewer hunt.
- **Assumptions made**: did the work involve any interpretation of an ambiguous spec? If yes, did you write down the interpretations the reader should sanity-check?
- **Rollback plan**: does this PR touch production runtime, run a migration, change an API surface, or alter deploy config? If yes, can a reader name how to revert each affected piece without re-reading the diff?

If any answer is no on a section the tier calls for, fix it before submitting.

## Merge readiness — the criteria, and the assessment you return

You create the PR as a draft and **return a merge-readiness assessment** — a verdict, the evidence per criterion, and any you could not evaluate. Marking ready, deciding, and merging are the caller's. The criterion-2 review refuses to run against a draft, so the caller marks it ready first, and re-drafts the PR on any outcome but a merge — a handed-back PR never lingers looking vetted. All five must hold.

1. **The gate ran.** Not "nothing is red" — checks *executed* on the committed tree, exit codes read directly. Queued, cancelled, or absent is **unverified, never passing**.
2. **An independent review ran** — `/code-review:code-review`, a Claude Code plugin kaichi does not install. It closes **only** on that review's own returned text naming what it reviewed, that it proceeded, and a findings count **including zero**; silence, a decline, an empty return, or a result nobody read is **unverified**, because a decline and a clean pass look identical. Kaichi's own per-card reviews are not independent and never answer this. Every finding is fixed, or accepted with its reason recorded on the PR. No review, no merge.
3. **The stated evidence resolves.** Claims about the world outside the repo — deployed, merged, CI green — carry the most scrutiny, because no diff can falsify them. Each needs something that resolves, not a sentence.
4. **Risks are stated.** Already mandatory at Tier 2+ (see *Risks, tradeoffs, and what you didn't do*); an empty risk section is a smell, and a smell blocks a merge rather than easing one.
5. **Reversibility tiers the bar.** Cheap-to-undo work merges on the four above. Irreversible work — a migration, data deletion, a published artifact, a credential rotation, anything outward-facing — **does not auto-merge**: it needs the rollback plan (see the Section reference) and still hands back to a human.

A criterion only a person can close is an ask as well as an assessment line, so it goes in the body's first block too — the assessment reaches the caller, the body reaches whoever merges.

Test each criterion before you lean on it: *what is the cheapest way to satisfy this dishonestly, and is that more expensive than doing the work?* Where ticking is cheaper, the criterion is decoration — report that rather than rest on it.

**Your team can override this block.** A colocated `SKILL.local.md` is appended to this skill, so an overlay may tighten, loosen, replace, or restore the prior always-hand-back behaviour, and where an overlay speaks the overlay wins. Loosening is the team's own to own.

## Attribution

When kaichi was used to organise the work, end the main body with:

```
---
Planned and tracked with [kaichi](https://github.com/muunkky/kaichi-mcp).
```

Visible to everyone, not buried in a collapsible. The quality of the PR is the advertisement; this line just tells curious readers where to look. Include it even when contributing to external repos that don't use kaichi — if kaichi organised the work, the attribution belongs. Omit it only if kaichi wasn't used for the branch.

## Kaichi details (collapsible)

Below the attribution, include a collapsed `<details>` section for teammates who use kaichi. This is the only place where internal IDs (card IDs, sprint tags, roadmap paths) belong as the primary reading surface — the main body told the story; this section navigates the workflow context. It also keeps vanity metrics out of the main body: card counts and commit tallies are inputs, not outcomes, and leading with them signals you're measuring the wrong thing.

```markdown
---

<details>
<summary>Kaichi details</summary>

### Sprint

{SPRINTTAG} — one-line origin or theme.

### Roadmap

`m2/s2 "Auth and Access Control"` — story purpose; how this PR advances it.

### Sprint report

[`SUMMARY.md`](https://github.com/{owner}/{repo}/blob/{sha}/.kaichi/cards/archive/sprints/20260630-auth-hardening/SUMMARY.md) — the closeout-generated account of the sprint (cards landed, deferrals, metrics). Plus any artifact the sprint produced — e.g. a decision deck or generated report.

### Cards delivered

| ID | Type | Title | Key outcome |
|----|------|-------|-------------|
| `abc123` | feature | Config override system | Adopter YAML merges with defaults; 3 resolution strategies validated |
| `def456` | bug | YAML parse crash on empty input | Root cause: missing None guard; added error wrapping with file path + line |

### Deferred work

| ID | Title | Destination | Reason |
|----|-------|-------------|--------|
| `ghi789` | Path traversal guard | Backlog (unscheduled) | Needs design review before implementation |
| `jkl012` | Write lock for key store | `m2/s3` tenant isolation sprint | Deferred to database migration |

### Review insights

Cards `def456` and `mno345` went through rework cycles — reviewer caught a leaked private import and a silently dropped test during merge conflict resolution. Both fixed before approval.

### Sprint metrics

- **Completed**: 5 cards (2 feature, 2 bug, 1 chore)
- **Deferred**: 2 cards (1 backlogged, 1 scheduled for `m2/s3`)
- **Rework cycles**: 2
- **Changelog**: `v1.2.0-m5.1`

</details>
```

**Required content:**

- **Cards delivered table** — one row per done card. The "Key outcome" column is what makes this section pull its weight: a 1–2 phrase summary of what the card *actually accomplished*, drawn from the card's exit criteria. Not the title restated, not the DoD checklist verbatim.
- **Deferred work table** — for each deferred card, the **destination** (specific sprint or backlog with priority, not just "later"). If the destination is unclear, flag it ("destination unclear — may need triage").
- **Roadmap path** — full notation (`m2/s2 "Title"`), with the story's purpose and where this PR sits in it. Skip if the work isn't on a roadmap.
- **Sprint metrics** — completion counts by type, rework cycles, deferred counts with disposition.
- **Sprint report** — a link to the closeout-generated `SUMMARY.md` (`.kaichi/cards/archive/sprints/<stamp>-<sprint>/SUMMARY.md`), plus a link to any artifact the sprint produced (a deck, a generated report). This is the sprint documenting itself — always link it on a sprint PR.

**What does NOT belong here:** the *reasoning* from ADRs, design docs, and runbooks — that belongs in the main body where every reviewer sees it (the decisions spine, for a Tier-4 PR), and the *links* to them belong in the top-of-PR Decision trail. What DOES belong here is the sprint's own generated output: the **Sprint report** link (the closeout `SUMMARY.md`) and links to any artifact the sprint produced (a deck, a report). The collapsible carries kaichi-internal organisational data plus the sprint's self-documentation; it is not a substitute for the body's reasoning or the Decision trail.

**What to leave out:** handle assignments, timestamps (git log has these), raw card content, the attribution line.

For a single-card PR the section can be minimal — card ID, roadmap path if relevant, and any deferred follow-ups. Don't pad. Omit the entire section if kaichi wasn't used for the branch.

## .kaichi content in PRs

The `.kaichi/` directory is a local/fork workflow artefact. Do not include `.kaichi/` content in PRs targeting repositories that don't use kaichi. A pre-push hook enforces this when isolation is configured. If the push is blocked, the hook says why and how to fix it. If isolation isn't configured for the target remote, run the MCP `isolate_remote_tool`.

## Anti-patterns

- **Scale mismatch (both directions).** A Tier-1 fix dressed in eight ceremonial sections, or a Tier-4 push summarised in a one-paragraph lede with no Background, Decisions, or Risks. Size the document to the change — under-writing a monolith buries the reasoning; over-writing a one-liner wastes the reviewer.
- **Change-log voice.** Sentences whose subject is "we" or "this PR" and whose verb is "adds/updates/refactors". Rewrite as "X now does Y" or "Y is now possible because of X" — subject the system, predicate the behaviour change.
- **Name-but-don't-explain.** Sentences whose subjects are internal compound nouns or IDs ("the cite-affordance contract", "Gate 0"). Replace with the five-beat arc.
- **Missing design choice.** A capability section that names the chosen design but never the rejected alternative. Surface the fork.
- **No-downsides report.** A Tier 3–4 PR with no Risks/limitations section, or one that lists only wins. Reads as not-done or not-understood. An empty risk section on a big change is a prompt to look harder, not a badge.
- **Buried ask.** A decision the reader owes — sign-off, ratification, cross-team heads-up — left implicit or sunk to the bottom. If you need something from the reader, it goes near the top.
- **Vanity metrics in the body.** "10k lines, 132 commits, 40 files." Volume is an input cost, not an achievement. Counts live in the kaichi-details collapsible; the body holds outcomes.
- **Stapled-list lede.** A multi-capability PR opening with "this branch ships A, B, and C" instead of a paragraph that unifies them.
- **Process transcript.** "We read 18 cards, dispatched 5 executors…" The reviewer needs the result, not the workflow narrative. Narrating the incident that motivated a change is the same failure in a constraint's clothing — a reader of the merged document has no way to see the draft that went wrong, so it lands as distraction.
- **Confidence laundering.** "Done" covering merged-and-verified, works-locally, and wrote-it-haven't-run-it without distinction. State what's verified vs. asserted. Its costliest form is a PR that lands a design or a decision written as though the capability shipped.
- **Unread claims.** Never conclude something is "missing" without reading it. Metadata listings show structure, not content. Read the actual card/roadmap content before claiming absence.
- **Active-only summary on a sprint PR.** Inspect done/archived cards too. The PR covers all work on the branch, including finished items.
- **Beat-4 evasion.** "See the diff" or "as documented in the ADR" instead of a concrete artefact. The reviewer is reading the PR before the diff. Show the thing.

## Constraints

- Use kaichi MCP tools for card interactions. Do not read or edit files in `.kaichi/cards/` directly.
- No co-authored-by lines in commits.
- **Pre-commit hooks must run on every commit you make.** Executor / reviewer / planner / router skip hooks on intermediate commits during card work; the PR agent is the merge gate. Run hooks; never `--no-verify`. If hooks fail, fix the underlying issue.
- Use `origin/main` for diffs, not local `main`.
- Always create PRs as draft (`--draft`).
