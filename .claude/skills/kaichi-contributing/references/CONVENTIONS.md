# Conventions — fork topology, branches, and the two-diff model

## Contents

- Why a fork
- Remotes and branches
- Develop as a monolith, ship as sliced diffs
- The showcase (optional)
- The one sharp edge
- Per-repo overrides

---

## Why a fork

You have read access to the upstream, not write. Contributions therefore go through a fork. The
kaichi board is meant to live in git, so the board and scaffold are committed and pushed to **your
fork**, never to the upstream.

Run the fork-setup script once per clone:

```bash
python3 .claude/skills/kaichi-contributing/scripts/kaichi-contributing-fork-setup.py
```

It establishes and verifies the one guarantee that does not travel through git: the `upstream`
remote with its **push URL disabled**, so a stray push to `upstream` can never reach a repository
you do not own. It is idempotent and safe to re-run.

## Remotes and branches

```
upstream = <the repo you don't own>   (read-only source of truth)
origin   = <your fork>                (full write)

main                -> tracks upstream/main; a clean mirror. NEVER commit here directly.
workspace           -> board + scaffold home base.
sprint/<TAG>        -> integrated working branch (the "monolith"): board + planning docs + code,
                       co-evolving in lockstep with kaichi.
sprint-record/<TAG> -> the "with-kaichi" process diff. A pull request on the fork only — never
                       upstream.
contrib/<slug>      -> the clean contribution diff: code only, cut from upstream/main. This is the
                       upstream-ready pull request.
```

## Develop as a monolith, ship as sliced diffs

Work in lockstep with kaichi on the fork, then slice clean pull requests out for upstream.

1. **Develop the monolith on `sprint/<TAG>`.** Roadmap nodes, PRDs, ADRs, design docs, the board,
   and the code all co-evolve on one integrated branch. Read-only upstream access means the whole
   product lifecycle has to live *somewhere* versioned — the fork is that home. ("Monolith" means
   an integrated working branch, **not** a monolithic architecture.)

2. **Decompose from the monolith.** A kaichi sprint naturally produces a diff many times larger
   than a typical repository will accept. Don't fight the process — accept the monolith, then
   parcel it into diffs that map one-to-one with what the upstream expects.

3. **Slice two diffs**, both as pull requests on the fork:
   - **Contribution diff (clean)** — branch `contrib/<slug>` cut from `upstream/main`: **code
     only**. No board files, no `.claude/` files, no planning docs. This *is* the upstream-ready
     pull request.
   - **Process diff (full)** — branch `sprint-record/<TAG>`: the whole lifecycle. It shows *how*
     the change was reasoned and de-risked. **Stays on the fork.**

**Doc boundary (default):** planning docs ride only in the process diff. If a maintainer asks for
an ADR or PRD upstream, add *that specific doc* to the clean pull request — otherwise the
contribution diff stays code-only.

```bash
REPO="$(dirname "$(git rev-parse --path-format=absolute --git-common-dir)")"
git -C "$REPO" fetch upstream
git -C "$REPO" checkout -b contrib/my-thing upstream/main
git -C "$REPO" checkout sprint/<TAG> -- <code paths>   # or cherry-pick the code commits
git -C "$REPO" commit
git -C "$REPO" push -u origin contrib/my-thing
```

Every write carries an explicit `-C`, resolved from wherever the shell happens to be. In a kaichi
workspace an unpinned write-class git command is refused outright, so an unpinned example here
would be a step you could not take.

That much is local work on your own fork, and an agent can do all of it *in this form*. Raising
the pull request against the upstream is not:

> **PERSON** — you raise the upstream pull request yourself, from your own shell, once you have
> decided it is ready and its body has passed the check in `SKILL.md`. Send the frozen outbox file,
> never the draft.
>
> ```bash
> gh pr create --repo <upstream> --base main --head <you>:contrib/my-thing \
>   --body-file .kaichi/contrib/<target>/outbox/<id>.md
> ```

**Stay current with upstream:**

```bash
REPO="$(dirname "$(git rev-parse --path-format=absolute --git-common-dir)")"
git -C "$REPO" checkout main
git -C "$REPO" pull upstream main
git -C "$REPO" push origin main
```

## The showcase (optional)

If you want a maintainer-facing narrative, rehearse it on **your own fork** first — structurally
identical to the eventual upstream play, so it de-risks the real thing.

- **A discussion thread** = the narrative. One thread; an opening post, then one reply per sprint
  telling the story. The opening post is **hand-written or human-approved** — it is the main guard
  against overzealousness.
- **Issues** = the technical record, one per **sprint**. Open before dispatch (design doc + cards
  you are about to build), close after with the result.
- **Pull requests** = the two diffs above. Label every linked diff "upstream-ready" or "fork-only
  showcase."

Write a showcase post as a **reporter sharing what was built and why** — measured, specific, no
hype and no harness navel-gazing. The audience is the maintaining engineering team. Center the
**architecture**, not a changelog: what was built, the decisions, and how they came out in the
implementation. If the work found and fixed a latent bug in *their existing* code, that is the
credibility centrepiece — say so plainly. Avoid feature-dump bullet lists and "look how autonomous
we are" framing; the engineering is the showcase.

**Fork posts are pre-authorized; upstream posts are not.** Nothing goes to the upstream until you
explicitly decide it is ready — and a person sends it.

## The one sharp edge

`contrib/*` branches are cut from `upstream/main`, so the board and `.claude/` are **not** in the
working tree there — that is exactly what keeps them out of the pull request diff. It also means
**the skills stop loading** on those branches: the skill list shows nothing and the `kaichi-*`
skills become un-invokable. The fix restores code and tooling in one tree:

```bash
REPO="$(dirname "$(git rev-parse --path-format=absolute --git-common-dir)")"
git -C "$REPO" checkout sprint/<TAG>       # or your workspace branch
```

**Build the `contrib/*` branch, then switch straight back to a board branch — never leave a
session parked on `contrib/*`.**

Discipline that makes this painless: **never mix board changes and code changes in the same
commit.** Keep them in separate commits so the code delta extracts cleanly.

## Per-repo overrides

A repository adopting this skill may keep its own conventions section (in its instruction file or
a project doc). Where it disagrees with this file on a **convention**, that project doc wins. Where
it disagrees with `SKILL.md` on **how to judge or write an upstream action**, `SKILL.md` wins.
