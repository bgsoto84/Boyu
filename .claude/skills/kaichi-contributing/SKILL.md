---
name: kaichi-contributing
description: >
  Working a GitHub repository from a run: issues, comments, pull requests, forks and remotes.
  Load it before any forge write and before setting a clone up. On a repository you own it
  carries the conduct: filing an ask a person must act on, keeping that ask true and closing
  it, commenting, tagging, and merging your own pull request. On an upstream you do NOT own
  it carries the contribution method as well: the fork boundary, reading the room, and what
  may leave the fork. Keywords: github, gh, forge, `.kaichi/forge.yaml`, origin, upstream,
  remote, fork, clone setup, issue, [unblock], blocked on a human, ask a person, comment,
  tag someone, close the issue, pull request, PR, merge my own PR, contribute upstream,
  maintainer, "should we take this one?", "did a maintainer reply?". It owns the METHOD;
  every number about a particular upstream is measured into per-target state it reads.
license: Apache-2.0
---

# Contributing — local to fork to upstream

## Which half applies?

*On a repository you own*, below, applies wherever kaichi runs: the ask, the comment, the issue
you keep true, the pull request you merge yourself.

Everything after it is the contribution method, and it is for a repository **you do not own**.
Two things must both be true before any of that applies:

1. This clone has an `upstream` remote that resolves to a **different** project from `origin`.
2. The artifact you are about to produce is destined for that upstream — the `--side upstream`
   case below.

If either is false — the change is going to your own project, or to your own fork, or anywhere
you can merge it yourself — the pull request is `kaichi-pr`'s job, and nothing in this file
improves that job. *On a repository you own* below is the part that still applies: how an ask,
an issue and a comment are kept on any forge, which is most of what a run does.

What ends at the ownership line is the negotiation: reading the room, waiting for a maintainer's
signal, deciding what may leave the fork. `.kaichi/forge.yaml` does not end there either. It
reads as contribution machinery, and it is also what a repository you own resolves its own forge
writes against: without one, or with one still carrying the packaged example's own placeholder
repo slugs, every remote resolves upstream, which is the fail-closed answer, so the escalation
channel a halted card depends on refuses silently. Write one wherever kaichi runs, not only where
you contribute, and check that it names your own repos rather than the example's. Saying on an issue that you are starting work on it does
not — an issue in a repository you own still gets that note before the work begins, written by the
station that starts the work rather than by this skill.

There is no refusal wired into any tool here. This precondition is the containment, and it is
yours to honour.

## On a repository you own

Most forge writes a run makes are on its own repository: an issue that asks a person for
something, a comment, a pull request it opens and merges itself. Nothing in the negotiation above
applies there — there is no maintainer to read, and no fork boundary to respect. What still
applies is that a person reads these, usually once, usually in a hurry.

**An ask is a record, not a thread.** Whatever you publish — the act you need, the reason a card
is blocked, the evidence under it — is read from the top. When one of those facts turns out
wrong, correct it where it is written, through whatever wrote it: on an issue that is
`mcp__kaichi__edit_issue`, which rewrites the fields you pass and leaves every field you omit as
it stands. A comment is for the case where the wrong version may already have been acted on —
`mcp__kaichi__comment_on_issue` — saying what changed and naming whoever engaged with it. A
correction appended beneath an unchanged claim leaves both standing, and the wrong one is the one
a reader meets first.

**Write it for the person who has to act, or answer.** Open with what does not work, or the
question that needs a reader's answer, in the words the product uses — the page, the upload, the
email that never arrives — and what it costs while it waits, which may be nothing. Then the act,
or that none is needed, then how they will know it worked. Cards, nodes, sprints, commits, test
runs and quoted source material are the machinery that got you here; they can support a line,
never open one, and a reader who has to decode them first will stop reading before the act. An
identifier that resolves to nothing is not a reference: link it, as `bucket-infra-provisioning
(card 0mfpt5)` linking to the card, or leave it out and say the thing in words.

**One ask, one issue, kept current.** Before opening an ask, look for the one you may already
have opened for that card. `mcp__kaichi__find_issues` matches on the label and on no other
content — not the title, not the body, not who wrote it — so the label you put on an ask when you
open it is the handle you will be looking for it by, and an unlabelled ask is one you cannot look
for. It also reads by `state`, open unless you say otherwise, so an ask that was already closed
comes back only when you ask for the closed ones. Open it with `mcp__kaichi__create_issue`,
carrying that label, and read an empty search result as *not in the index*, which is not the same
as *not there*. When the act changes, amend the issue rather than opening a second:
`mcp__kaichi__edit_issue`. When it is cleared, close it saying what cleared it —
two calls, `mcp__kaichi__comment_on_issue` and then `mcp__kaichi__close_issue`, because the close
carries no message of its own. Should it turn out not to have been cleared, it is still the same
ask: `mcp__kaichi__reopen_issue` puts it back rather than standing a second one beside it. Each of
these names the repository it acts on. An ask nobody can find, and an ask nobody closed, cost the
same thing: the next reader cannot tell what is still wanted.

**A refused write answers in kaichi's words, not yours.** Every one of those calls that writes —
opening, amending, commenting, closing, reopening — returns an `outcome`, and on `denied` the
`withheld` beside it carries the cause, the repository it was about, and at most one piece of
advice — `remedy or next_step`. Report those as they came, and where kaichi computed no advice,
offer none: a remedy you supplied yourself sends a person at an
act that may not be the one that clears it.

**A write lands only where someone declared it.** `.kaichi/forge.yaml` names the repositories this
clone may write to without asking. A write to any other is refused before it is attempted, and the
refusal is a verdict rather than a failure — the forge was never reached, so retrying, changing the
wording, or reaching for a different tool changes nothing. What clears it is a person declaring that
repository, which is theirs to do and not yours. Meeting the refusal, say which repository was
refused and that declaring it is the remedy; a declaration added while a run is in flight does not
take effect until kaichi is restarted, so a repository you have just declared can still refuse you.

**Ask for what only a person can do, and nothing else.** The act belongs in the issue in the form
a person can perform — the command, or the steps, and what it changes. A judgement another agent
or your operator could make is not a person's act, and routing it to one stops the run for a
decision that was never theirs.

**A rule that blocks you is raised, never quietly obeyed and never quietly reversed.** Where a
standing instruction, a scope boundary or a written decision stops work the run was sent to do,
neither of the silent paths is available: waiting on it indefinitely ends the run for a decision
nobody was asked to make, and setting it aside because the reasoning looks stale substitutes your
judgement for the author's on their own repository. Open an issue — `mcp__kaichi__create_issue` —
that says what you were doing, which instruction stopped you, what you read that makes you doubt
it still holds, and the two answers that would unblock you — permission to proceed, or a narrower
scope. Say what you read, not what you concluded from it: a branch's last commit date is a fact,
and *"this was abandoned"* is a verdict the author gets to make. Then carry on with whatever the
instruction does not reach, which is usually most of it.

**Merging your own pull request is ordinary.** Where the repository's own rules say a machine may
merge, merge, and let the required checks be the gate. Read those rules before deciding that a
merge needs a person: inventing a gate the repository does not have stalls finished work as surely
as a real one, and it is harder to notice, because it looks like caution.

## What the record actually shows

This method is **failure-derived**. It encodes what went wrong on a real campaign against a real
upstream, not a proven path to a merge. The record it comes from:

| Pull request | Size | Outcome |
| :--- | :--- | :--- |
| a fix | +158 / -6 | self-closed after 3 hours |
| a showcase | +13,840 lines, 59 files | opened **upstream**, closed 47 minutes later |
| a fix | +237 / -20 | **open**, a core maintainer engaged |
| a showcase | +7,710 lines, 10 files | opened **upstream**, withdrawn after 6 weeks |

**0 merged, 1 open, 3 self-closed.** The median external merge on that repository was **+7 lines
across 3 files** — a number derivable from the repository's own record *before* any of the four
was opened. Two of the four were decidably wrong before they were written: on **size**, against
that median, and on **venue**, being fork-showcase artifacts opened upstream against this
method's own rule that the fork carries the story and the upstream diff carries only the code.

Read that as weak evidence that following these rules earns a merge, and strong evidence that
*writing rules down does not make them followed*. The rules below arrive with their cost stated.

## Set the clone up once

**Do this before your first outward action on a new clone.** It establishes the one guarantee
that does not travel through git: an `upstream` remote whose **push URL is disabled**, so a stray
push to `upstream` can never reach a project you do not own.

```bash
python3 .claude/skills/kaichi-contributing/scripts/kaichi-contributing-fork-setup.py
```

Then confirm the machine can actually run the method — the five scripts present and loadable,
`gh` installed and authenticated, the topology resolving, the state directory in place:

```bash
python3 .claude/skills/kaichi-contributing/scripts/kaichi-contributing-selftest.py
```

> **Where these scripts live.** They ship beside this file, in this skill's own `scripts/`
> directory. Every command in this file spells out the Claude Code location,
> `.claude/skills/kaichi-contributing/scripts/`; if your harness deploys skills somewhere else,
> substitute that directory. `gh` is the single external dependency — every script preflights it
> and stops with an actionable message when it is missing or unauthenticated, rather than
> reporting an empty forge read as a clean result.

> **The interpreter these commands name.** Every command in this file starts with `python3` —
> the spelling each script's own first line declares, and the one present on the Linux
> distributions this ships for, several of which carry no `python` binary at all. If `python3`
> is not on your `PATH`, substitute the spelling your machine does have rather than guessing:
> on Windows that is the launcher, `py -3 <script>`. A bare `python` is the one spelling to
> avoid — where it exists at all, it may be a different interpreter than the scripts expect.

## Read this first

This skill carries **no facts about any particular upstream**. Everything repo-specific is
*measured*, then read back from per-target state:

```bash
python3 .claude/skills/kaichi-contributing/scripts/kaichi-contributing-measure.py
```

Everything it writes lands under `.kaichi/contrib/<target>/`, one directory per upstream:

| Path | What it is |
| :--- | :--- |
| `baseline.json` | The measurement. The **only** place the numbers live. Tracked in git — a teammate on a fresh clone must not have to re-measure. |
| `UPSTREAM.md` | A human-readable projection of `baseline.json`, rewritten on every run. Not tracked. Never hand-edit it; re-measure instead. |
| `MAINTAINERS.txt` | The maintainer roster, likewise projected and not tracked. |
| `LEDGER.md` | The standing record of what has actually happened between you and this repository. Tracked, and written once — a populated ledger is never overwritten. |
| `tmp/<name>.md` | Scratch space for a draft you are still editing. Not tracked, and covered by the `.kaichi/.gitignore` kaichi owns — an unsent artifact aimed at someone else's repository must not be committable by accident. |
| `checks/<id>.json` | One record per draft check. Tracked: the reconciliation below is worthless if these are local-only. |
| `outbox/<id>.md` | The frozen copy of a draft that passed its check. Not tracked — the record already carries its digest. |
| `outbox/<id>.title.txt` | The frozen title, for an artifact that carries one. Not tracked. This is the title that was checked, so it is the title to send. |
| `WATCH.state` | The sweep mark. Not tracked; a sweep is a read, and a tracked mark would dirty the tree on every run. |

Read `UPSTREAM.md` before engaging; re-measure when the baseline is older than about three
months. Read `LEDGER.md` **first**, update it **last**. Branch topology and the fork/showcase
conventions are in [`references/CONVENTIONS.md`](references/CONVENTIONS.md).

**Calibrate the posture to what you measured, not to fear.** Keep the discipline — be grounded,
be small, socialize when it is load-bearing, never post unread — but drop the paranoia. The
correct posture is a careful person doing careful work, not a frightened one hunting for the next
disqualifier. If you find yourself building a case that you are doomed, go re-read the baseline
and then go make something small and good.

## Know which repo you're in

Almost every judgment below flips on one question: **what is the actual bottleneck on a change
landing here?** Three archetypes cover nearly everything. The measurement script classifies the
repository; worked examples of all three are in
[`references/CALIBRATION.md`](references/CALIBRATION.md).

| | **A · Internal-core** | **B · Triage-at-scale** | **C · Governed** |
|---|---|---|---|
| Shape | small, young; core team ships the substance | large, busy; labeled issues, PR template, contributor ladder | CLA/DCO, RFC process, explicit contribution policy |
| Tell | external merges are a low single-digit % and almost all docs/one-liners | healthy external merge share; issues carry `good-first-issue`/`help-wanted` | a bot gates merge on a signature; an RFC process exists |
| Bottleneck | **permission** — is this ours to build? | **reviewer attention** — will anyone read it? | **compliance** — did you follow the process? |
| First move | socialize on an issue and wait for a signal | claim the issue through its labeled process, then just build it | satisfy the gate (sign, RFC) *before* writing code |
| Fatal move | a cold feature PR | a PR that ignores the template or lands CI red | a design change submitted as a PR instead of an RFC |

A fourth classification exists and is not a failure to report: **unmeasured**. A repository whose
pull-request record could not be read, or which has never merged anything, cannot be told apart
from a quiet one — so the measurement says so rather than guessing, and you take archetype **A**'s
posture. If the measurement is ambiguous, assume **A**. Its discipline is never wrong anywhere;
the reverse is not true.

## Two destinations, two postures

The fork and the upstream are **not symmetric**, and the whole workflow falls out of that:

- **The fork pipeline is standard and unconditional.** Your fork is your own space. The kaichi
  lifecycle always runs, sized to the work, and its artifacts (board, PRDs, ADRs, designs,
  showcase) always live there — free, invisible to upstream, exactly the traceability you want.
  No judgment required.
- **The upstream move is conditional — and sometimes you don't push at all.** Upstream is someone
  else's house. Every upstream action is a judgment call keyed to the situation: is the issue
  socialized? is a maintainer already doing this in-house? is there a competing PR? is this even
  the right venue?

> **Right-size governs WHAT LEAVES THE FORK, not what you DO.** Deliberate as hard as the problem
> deserves — that is free and lives on the fork. Ship the smallest thing that solves it. Running
> the full harness does not license a bigger upstream diff; it is what makes the diff smaller and
> the PR better-grounded. **The upstream diff stays code-only; the whole kaichi story stays on the
> fork and is never linked to the upstream pull request.**

## The sequence — how a change lands

Order matters as much as the work. Appear as a person thinking out loud and checking in, then
deliver a clean, pre-discussed pull request — never a cold monolith.

**0. Read the room.** Read the whole upstream issue thread and any linked pull requests. Is a
maintainer already doing this in-house? Is there a competing PR? Is this the right repository at
all? Venue and duplication are decided *before your code is read*.

**1. Plan on the fork — sized to the change.** A docs/one-line fix needs almost nothing; a real
change earns a design doc *if weighing alternatives shrinks the diff*. The test: *if the artifact
won't change what you ship, don't write it.* All of it stays on the fork.

**2. Socialize intent — before you build for merge.** A short, human comment: your concrete
understanding of the problem (one specific sentence that proves you get it), your intended
approach in a line, engagement with what is already on the thread, and a request for a sanity
check. It goes through the check in *Draft, check, send* below, like every other outward artifact.

> **A ·** Load-bearing. Skip it only for a tiny self-evident typo fix. This comment is your alibi
> against the "already being done" closure — the forge timestamps it, and a drive-by cannot
> retrofit it.
> **B ·** Mostly noise. Claim the issue the way the repo says to (`/assign`, a one-word comment)
> and build. A "may I?" essay on an unassigned `good-first-issue` burns triage attention you will
> want later.
> **C ·** Socializing isn't the gate — the process is. A bug fix can go straight to a pull request
> once you have signed; anything that changes design goes to the RFC first, and a PR will not
> substitute for it.

**3. Read the signal.** A thumbs-up / "sounds good" / a redirect means proceed (adjust if
steered). "We're doing this in-house" / "please fork" / "already in #NNN" means **stop and switch
moves** (additive help, a fork, or drop it). Silence is read against the archetype:

> **A ·** Silence on a *low-risk small* change: proceed. Silence on a *feature*: it isn't blessed;
> don't build it for merge.
> **B ·** Silence is the norm and means nothing. Ship the small thing; the PR *is* the
> conversation.
> **C ·** Silence on an RFC is a real block — an unapproved RFC is a no, not a maybe.

**4. Build via the kaichi lifecycle**, then publish the fork showcase per
[`references/CONVENTIONS.md`](references/CONVENTIONS.md). Re-check the room right before you
publish — threads move while you build.

**5. Derive the clean upstream branch** — `contrib/<slug>` cut fresh off `upstream/main`, carrying
only the code files, signed, with no attribution footer:

```bash
REPO="$(dirname "$(git rev-parse --path-format=absolute --git-common-dir)")"
git -C "$REPO" fetch upstream
git -C "$REPO" checkout -b contrib/<slug> upstream/main
git -C "$REPO" checkout <sprint-branch> -- <code files>
git -C "$REPO" commit -S -m "<subject>"          # signing per the note below
git -C "$REPO" diff --stat upstream/main         # read-class; run it and read it
```

Every command here carries an explicit `-C`. That is not decoration: it resolves the repository
root from wherever your shell happens to be, and in a kaichi workspace an unpinned write is
refused outright — an unpinned example would be a step you could not take. The final `diff` is a
read and would not be refused, but it is pinned for a second reason: unpinned, it can report on a
different repository than the one the pinned writes just built, and a verification that reads the
wrong tree is worse than none. Verify the final diff is *exactly* the change and nothing else: no
board files, no `.claude/` files, no planning docs.

> Signing is repo-specific, and the measurement reports which applies:
> **A ·** GPG-signed commits (the `-S` flag) — often an unwritten bar; one repository superseded
> a pull request over unsigned commits with no policy anywhere in writing.
> **B ·** Usually nothing required. Sign anyway; it costs nothing.
> **C ·** DCO sign-off (the `-s` flag), enforced by a bot that blocks merge. Not the same thing
> as GPG signing — some repositories want both.

**6. Prepare the upstream pull request** — ready for review, not a draft (`kaichi-pr` defaults to
draft for internal work; upstream is the exception). Keep the body short, link the related issue,
put the deliberation's *conclusions* in an Alternatives note, and **do NOT link the fork showcase
or any planning doc**. Check the body, then a person sends it (below). A human reads the full diff
before it goes out.

**7. Clear the automated gate, then shepherd.** Whatever reviews first is a real gate, not noise —
getting it green is what a human review inherits.

> **A ·** An automated reviewer may review every pull request within minutes and does find real
> bugs. Fix or reply to each finding; get to approved.
> **B ·** CI and lint are the gate. A red pull request is invisible — nobody triages a failing
> build.
> **C ·** The CLA/DCO bot blocks merge until signed, and no human will look before it is green.

**8. Record it** — append to `LEDGER.md`, citing the check-record id, and mirror the refs into the
roadmap node.

## Draft, check, send

Never compose an outward artifact in the shell command that sends it. Draft it to a file, run the
check, fix what it names, and then **a person sends the frozen artifact the check emitted**.

### The check is advisory and skippable — say it plainly

Nothing enforces this check. Nothing refuses anything. Anyone can type a comment into the forge's
web interface, or pass a body straight from an unchecked draft, and no design short of a hard gate
would change that. **Do not read, write, or repeat any claim that this check cannot be bypassed.**

What a passing check *does* buy is narrower and real: the artifact you send is **provably the
artifact that was checked**. A pass freezes an immutable copy under `outbox/` and records its
digest, so an edit to the still-mutable draft afterwards cannot masquerade as checked work. That
is why the instruction is always *send the outbox copy, never the draft*.

The forcing function is **after the fact**: every outward artifact you log in `LEDGER.md` carries
the id of a check record, so a ledger row without one is a visible, countable defect. Countable
after the fact is exactly what *advisory* means here.

Check records are kept **50 per target**, oldest pruned on write, and a run that prunes says how
many it dropped rather than doing it quietly — records accumulate per draft *attempt*, and a chatty
drafting loop writes many. A refusal is never pruned ahead of a pass: refusals are the evidence
worth keeping. A ledger row whose record has been pruned is *present-then-pruned*, not missing.

The check knows only the mistakes encoded in it — eleven rules covering claims about prior pull
requests, disclosure wording, assertions nobody executed, counts that will not match the diff,
comment length, bold saturation, headings in a comment, harness narration, self-narrating noise,
and cited issues or pull requests whose state has drifted since you wrote about them. **A clean
run is necessary, not sufficient.**

### Who does what

**The agent drafts and checks. A person sends.** Every step below labelled **PERSON** is performed
by a human at their own shell — not by an agent, and not by asking for an exception.

This is deliberate, not an obstacle. An agent session in a kaichi workspace has a guard that
rejects the `gh issue` write verbs outright; a person running the same command in their own shell
is not subject to it. **Never instruct a command that will be refused, and never instruct,
request, or work around a hook bypass.** Hand the person the frozen artifact and the exact
command, and stop there.

**The guard is narrower than the rule, and you should know where it stops.** It covers the issue
write verbs and nothing else — the pull-request comment and review verbs (`pr comment`,
`pr review --body`) are *not* blocked, so for those two an agent session is perfectly able to post
upstream, unchecked, and nothing will stop it.
For those classes the human-send rule rests on this page alone. Read that as a reason to be
careful, never as permission: the correct response to the narrower guard is to hold the same line
by hand, not to route the class that is blocked through the class that is not.

### The three classes

Replace `<target>` with the per-target state directory — the one the measurement created, where
`UPSTREAM.md` and `LEDGER.md` already live — and `<id>` with the record id the check reports. You
need `<target>` before you draft and `<id>` only after the check has passed.

| Outward artifact | The flow |
| :--- | :--- |
| **Comment** on an upstream issue or pull request | draft to `.kaichi/contrib/<target>/tmp/comment.md`, then `--kind comment --side upstream`, fix until it passes, then **PERSON** sends it |
| **Issue** body (title checked too) | draft to `.kaichi/contrib/<target>/tmp/issue.md`, then `--kind issue_body --title "<the title>"`, fix until it passes, then **PERSON** files it |
| **Pull-request** body | draft to `.kaichi/contrib/<target>/tmp/pr-body.md`, then `--kind pr_body`, fix until it passes, then **PERSON** creates it |

Draft into the target's own scratch directory, then run the check:

```bash
CHECK=.claude/skills/kaichi-contributing/scripts/kaichi-contributing-preflight.py
DRAFTS=.kaichi/contrib/<target>/tmp
mkdir -p "$DRAFTS"
python3 "$CHECK" --draft "$DRAFTS/comment.md" --kind comment    --side upstream
python3 "$CHECK" --draft "$DRAFTS/issue.md"   --kind issue_body --side upstream --title "<the title>"
python3 "$CHECK" --draft "$DRAFTS/pr-body.md" --kind pr_body    --side upstream
```

That location is not cosmetic. `.kaichi/contrib/<target>/tmp/` is covered by the `.kaichi/.gitignore`
kaichi owns and force-syncs, so an unsent draft cannot reach a commit by accident — and an unsent
draft is an artifact addressed to *someone else's* repository, which is the last thing that should
land in yours. A bare `tmp/` at the project root is not somewhere kaichi ignores anything — no rule
kaichi ships covers a root-level `tmp/` — so whether that path is safe is your own repository's
business and not something this skill can promise you.

`--side upstream` is the default and the stricter setting; relax it to `--side fork` only for an
artifact staying on your own fork. Exit `0` is a pass — the record and the frozen artifact are
written and both paths printed. Exit `1` is a refusal — the record is written, every broken rule
is named, and **no artifact is emitted**. Exit `2` means it could not run at all, which is never a
pass.

Then, and only then:

> **PERSON** — run these yourself, in your own shell. Send the outbox file, never the draft.
>
> ```bash
> OUT=.kaichi/contrib/<target>/outbox/<id>.md
> TITLE=.kaichi/contrib/<target>/outbox/<id>.title.txt   # written for an artifact that has one
> gh issue comment <number> --repo <upstream> --body-file "$OUT"       # a comment on an issue
> gh pr comment <number> --repo <upstream> --body-file "$OUT"          # a comment on a PR
> gh issue create --repo <upstream> --title "$(cat "$TITLE")" --body-file "$OUT"
> gh pr create --repo <upstream> --base main --head <you>:contrib/<slug> --body-file "$OUT"
> ```
>
> Read the title back from `$TITLE`; do not retype it. An issue's title is checked, folded into the
> artifact digest and frozen beside the body — the most visible line of the artifact gets the same
> treatment as the rest of it. A hand-typed `--title` discards that file and sends a line nothing
> checked, which quietly makes *send the outbox copy, never the draft* true for the body and false
> for the first thing a maintainer reads.

### Have a second reader verify it — briefed neutrally

For anything with claims in it, hand the draft to an isolated reader before the check's verdict is
your last word. Never prime it to attack ("find the lie", "be hostile") — that manufactures
findings. Ask it to *verify*:

> Verify this draft before it goes to `<upstream>`. The repository is at `<path>`;
> `upstream/main` is fetched. Check each claim by executing it, not by reading it: (1) every count
> matches what `gh pr view <n> --json additions,deletions,changedFiles` reports; (2) every
> quotation greps verbatim in the tree; (3) every cited pull request or issue state is correct
> *right now*; (4) behavioural claims ("this test fails on main") — run them; (5) named people
> have real accounts. Then as a reader: does any sentence serve us rather than the maintainer?
> Would a maintainer recognise this as machine-written? If a claim checks out, say so. A clean
> verdict is a useful result; inventing a finding to look thorough is worse than useless.

**Then re-verify what it reports yourself** before acting on it — especially before changing a
diff on its say-so. Fix, re-run the check, and hand the new frozen artifact over.

## Groundedness — the universal part

- **Run it; quote the command and output.** "Reproduced on `upstream/main` at `<sha>`:
  `<command>` gave `<output>`." Never write a sentence you have not executed. "By inspection" is
  the tell of no contact with reality.
- **Don't duplicate work in flight.** Sweep by the feature's own keywords, not just by issue
  number:
  ```bash
  gh search prs --repo <upstream> --state all "<the thing your change is about>"
  ```
- **Right venue.** Ask "would this help someone on a different project?" before writing a line. A
  third-party-specific or domain-specific change is usually a *"please fork"* (**A**), a
  plugin/extension repository (**B**), or an ecosystem repository outside the core (**C**).
- **Small and boring wins.** A diff far above the repository's median merge is a smell, not a
  virtue.

## Evidence — reproduce their CI, paste the real run

Run the exact commands the measurement recorded from the repository's own contributing doc and CI
config, and paste the real output, not a summary. For a bug fix the strongest evidence is a
**failing test on `main` that your change turns green** — write it first, show it red, show it
green.

## Disclosure — follow the repo, invent nothing

The measurement reports whether a policy exists. Match it exactly:

> **No policy** — a courtesy, not a gate. One honest line ("agent-assisted") or nothing at all.
> **A mandated disclosure** — follow the required wording *literally*; don't paraphrase it into
> something friendlier, and don't pad it.
> **An explicit ban on AI-assisted contribution** — the honest move is not to contribute code
> there. Don't route around it.

In every case: **never** make a checkable absolute ("no other tooling was used"), and **never**
describe the kaichi lifecycle on an upstream thread. The fork carries that story; the upstream
comment carries the intent and the code.

> A measurement that could not read the contributing doc records the AI-policy field as **false** —
> the identical value it records after reading the doc and finding no policy. Nothing on disk tells
> the two apart, so a transient failure quietly relaxes the disclosure rule for that upstream until
> someone re-measures. Treat a "no policy" reading as a claim to check by hand against the
> repository's own contributing doc, never as a measured fact.

## Additive review — a good play, availability varies

Improving *someone else's* pull request — a grounded, specific note they can accept for free — is
the highest-leverage upstream move: it costs the recipient nothing and is hard to dismiss.
Availability tracks the archetype: thin on **A** (few open external PRs to help with), abundant on
**B**, and on **C** often the single most welcome thing an outsider can do. Use it when a real,
checkable improvement exists; don't manufacture one. Every review comment is an outward artifact —
it goes through *Draft, check, send* like the rest.

## "Check for comments" — sweep every thread we've touched

When the user says *"check for comments"*, *"anything new upstream?"*, *"did a maintainer reply?"*,
or at the start of any upstream work:

```bash
SWEEP=.claude/skills/kaichi-contributing/scripts/kaichi-contributing-sweep.py
python3 "$SWEEP"              # activity since the last sweep
python3 "$SWEEP" --since 24h  # a fixed window; does not move the mark
python3 "$SWEEP" --all        # every thread we've touched, and its state
```

It derives the thread list from the forge (never a hand-maintained manifest) and marks a
maintainer's comment `[MAINTAINER]`, using the roster the measurement wrote. It is advisory: it
gates nothing, and nothing may be built to trust it. Then triage: a **maintainer response** is
highest priority — answer it and log it; **someone acted on our review** — log it; a **close with
a reason** — log it with the operative sentence; routine chatter — don't log it.

## The credibility ledger — read it first, update it last

`LEDGER.md` is the scoreboard. Log a row only when **someone else did something because of what we
did**, or when **we did something we shouldn't repeat**. Never log volume — pull requests opened,
docs written, lines changed are inputs, not signals; a ledger full of them is a mood board. When we
are criticized, **quote the operative sentence** in their words: we soften bad news about ourselves
without noticing, and *"they had scope concerns"* is not the same event as what they actually
wrote.

Every row for an outward artifact carries the id of its check record. A row without one is the
countable defect named above — it is the only signal that a check was skipped, so do not leave it
out.

## Never

- **Push to `upstream`** — it is fetch-only, push URL disabled. Keep it that way; the fork-setup
  script verifies it.
- **Instruct or request a hook bypass** so an agent can send something. The send is a person's
  step; an agent that cannot post is the design working, not a problem to route around.
- **Include any board file, `.claude/` file, or planning doc in the upstream pull request** —
  derive the branch clean off `upstream/main`, where they do not exist. Never mix board and code in
  one commit.
- **Link the fork showcase or a planning doc to the upstream pull request** — the fork carries the
  story; the PR carries the code.
- **Narrate the kaichi lifecycle on an upstream thread** — name or link at most; never describe
  what it does.
- **Add a `Co-Authored-By` or "Generated with" footer** to commits or to the pull request.
- **Open an unsolicited feature pull request on an archetype-A repository** — socialize it first.
- **Ship a commit that fails the repository's signing bar**, or a diff you have not personally
  verified with `git diff --stat`.
- **Hand-edit `UPSTREAM.md`, `MAINTAINERS.txt` or a check record** — they are derived; re-measure
  or re-check instead.
