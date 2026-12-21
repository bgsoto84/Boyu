# Calibration — reading a repo before you contribute to it

## Contents

- How to classify (the decision procedure)
- What the measurement can and can't tell you
- Worked example — archetype A, measured
- Archetype B — triage-at-scale
- Archetype C — governed
- Quick-reference: what flips per archetype

---

## How to classify (the decision procedure)

Run the measurement script:

```bash
python3 .claude/skills/kaichi-contributing/scripts/kaichi-contributing-measure.py
```

It writes `baseline.json` under `.kaichi/contrib/<target>/`, plus the readable projection
`UPSTREAM.md` beside it. Then walk these in order — the first match wins, because the gates are
strictly ordered by what blocks you soonest:

1. **Is there a signature gate?** A CLA bot, a DCO check, or a `CONTRIBUTING` that names an RFC
   process for design changes: **C · Governed**. Nothing else matters until it is satisfied.
2. **Is the external merge share a low single-digit percentage, with median external merges in the
   single-digit lines?** **A · Internal-core**. The core team ships the substance; your problem is
   permission.
3. **Otherwise** **B · Triage-at-scale**. External contribution is a normal, working pipeline;
   your problem is being worth someone's attention.

There is a fourth answer, and it is a real one rather than a failure: **unmeasured**. A repository
whose pull-request record could not be read, and one that has never merged anything, look
identical from outside — so the measurement reports `unmeasured` in the baseline and in both
projections rather than calling it a working pipeline, which would be the most permissive reading
available. Take **A**'s posture until it is measured.

A repository can be C *and* A/B underneath — satisfy C's gate first, then apply the inner archetype
for everything else. **When ambiguous, assume A.** Its discipline is never wrong anywhere; the
reverse is not true — running B's playbook on an A repository is exactly how a cold feature pull
request gets closed as "already being done."

## What the measurement can and can't tell you

Small numbers are real information, but they aren't rates. On a young repository the
external-merge count is often single-digit — that is a **floor** on what is possible, not a
probability. Report it as N, not as a percentage you would bet on.

Three things the measurement can never see, so check them by hand:

- **Whether a maintainer is already building your change in-house.** No query surfaces unpushed
  work. This is the single most common reason good external work gets closed. Only the issue
  thread hints at it.
- **Why a pull request was *really* closed.** `closed-unmerged` counts lump "wrong venue",
  "duplicate", "bad code", and "author went quiet" together. Read the operative sentence on a
  handful of closes.
- **Whether an unwritten bar exists.** Signing, commit-message shape, and test-placement
  conventions frequently live nowhere but in a maintainer's head, surfacing once as a comment on a
  superseded pull request.

One more, and it is a live failure mode rather than a theoretical one: a transient rate limit
during measurement can record an AI-policy field as absent when a policy exists. An absent field
**relaxes** the disclosure rule for that upstream until someone re-measures, so treat "no policy"
as a claim to verify by hand on the repository's own contributing doc, not as a measured fact.

## Worked example — archetype A, measured

A real repository, measured 2026-07-21. This is what an archetype-A readout looks like and how
each line changed a decision.

| Measurement | Value | What it changed |
|---|---:|---|
| Merged, all time | 325 | — |
| Merges from external (non-core, non-bot) authors | ~7 (**≈2%**) | Killed the plan to open a feature pull request cold. |
| Median **external merge** size | **+7 lines, 3 files** | Reset "small" from *a few hundred lines* to *a handful*. |
| Median **closed-unmerged** pull request | **+159 lines** | ~3.5× a median merge — big PRs are where rejection concentrates. |
| External closed PRs that got a **human** comment | 6 of 11 | ~45% closed on bot review alone; silence is not a verdict. |
| Median time-to-first human response | ~2.2 days | Stopped reading a 24-hour silence as rejection. |

The commands that produced these are in the measurement script; it regenerates the whole table.

**The qualitative reads that mattered more than the table:**

- *Every* external **feature** pull request in the sample was closed as superseded, duplicate, or
  "please fork." The recurring closure message is **"already being done / already exists / please
  fork"** — not "your code is bad." Venue and duplication, decided fast, dominate.
- The one external non-docs merge in the sample came from a maintainer **redirecting the approach
  in a thread**, after which the author opened the blessed pull request. That is the whole
  reliable path in one event.
- **No AI policy, no anti-slop gate, no PR template, no mandated disclosure** — AI tooling was
  openly in the workflow, an automated reviewer reviewed every pull request, and an agent-titled
  PR merged. So: *keep the discipline, drop the paranoia.*
- One **unwritten** bar surfaced exactly once: a pull request superseded over unsigned commits,
  with no policy anywhere in writing. This is why "check for an unwritten bar" is its own step.

**And the outcome of contributing to it, stated because the method is derived from it:** four pull
requests, **0 merged, 1 open, 3 self-closed**. Two of the four were decidably wrong before they
were opened — on size, against the +7-line median in the table above, and on venue, being
fork-showcase artifacts opened upstream. The table is what you use to avoid repeating that.

## Archetype B — triage-at-scale

**How it reads out.** A healthy external merge share; issues carry `good-first-issue` /
`help-wanted` labels and an assignment convention; a PR template exists and is enforced; CI is the
visible gate; the median merged pull request is meaningfully larger than archetype A's handful of
lines.

**What flips:**

- **Socializing becomes noise.** The labeled process *is* the socialization. Claim the issue the
  way the repo says to, then build. A "would you accept a PR for this?" comment on an unassigned
  `good-first-issue` spends triage attention to buy permission you already had.
- **Silence means nothing.** It is the default state of a busy queue, not a verdict. The pull
  request is the conversation; open it and let it speak.
- **Red CI is invisible.** Nobody triages a failing build. Green CI plus a filled-in template is
  the entire price of admission to being read at all.
- **Duplication risk moves from "in-house work" to "another contributor."** Sweep open pull
  requests by keyword before you build, and re-sweep before you push — on a busy repository
  someone can beat you to it inside a day.
- **The fatal move is ignoring the template**, not shipping a feature. A feature that follows the
  process is ordinary here.

## Archetype C — governed

**How it reads out.** A CLA or DCO bot appears on every pull request and blocks merge;
`CONTRIBUTING` names an RFC / design-proposal process with its own repository or directory; there
may be an explicit policy on AI-assisted contribution, in either direction.

**What flips:**

- **The gate precedes everything.** Sign the CLA or configure DCO sign-off (the `-s` commit flag)
  *before* your first push. An unsigned pull request isn't reviewed, it is queued behind a bot.
- **Design changes are not pull requests.** A design change submitted as a PR is the fatal move —
  it will be closed with a pointer to the RFC process regardless of quality. Bug fixes and docs
  still go straight to a pull request.
- **An unapproved RFC is a no, not a maybe.** Unlike a quiet issue thread, silence on an RFC is a
  real block. Don't build against an unapproved proposal.
- **Disclosure policy is followed literally.** If a wording is mandated, use that wording; don't
  paraphrase it into something friendlier or pad it with detail. If AI-assisted contribution is
  banned, the honest move is not to contribute code there — don't route around it.
- **DCO is not GPG.** Sign-off (`-s`, a trailer asserting provenance) and signing (`-S`, a
  cryptographic signature) are different requirements; some repositories want both. Check which.
- **Additive review is often the most welcome thing an outsider can do**, because the process gates
  code far more than it gates helpful commentary.

## Quick-reference: what flips per archetype

| Decision | A · Internal-core | B · Triage-at-scale | C · Governed |
|---|---|---|---|
| Socialize before building? | Yes — load-bearing | No — claim and build | Only for design (via RFC) |
| Silence means | feature: not blessed · small: proceed | nothing; it's the default | on an RFC: a block |
| Diff size ceiling | the repo's median merge — tiny | template-conformant is what matters | process conformance > size |
| First automated gate | automated reviewer on every PR | CI + lint | CLA/DCO bot |
| Signing | often an unwritten GPG bar | usually none required | DCO `-s`, enforced |
| Fatal move | a cold feature PR | ignoring the template / red CI | a design change as a PR |
| Additive review | thin — few external PRs | abundant | often the most welcome move |
