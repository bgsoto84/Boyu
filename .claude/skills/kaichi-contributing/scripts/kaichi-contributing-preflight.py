#!/usr/bin/env python3
"""Check a draft against the encoded rules before a person sends it upstream.

Driven by the kaichi-contributing skill; not a general-purpose entry point.

The rules are the mistakes real engagements were lost to -- claims a maintainer
can falsify in one search, counts nobody re-derived, assertions that were never
executed, and prose that narrates our own process instead of their code. A
clean run is NECESSARY, not SUFFICIENT: this knows only what is encoded in it.

This check is ADVISORY and SKIPPABLE. Nothing makes anyone run it, nothing
refuses anything, and no design short of a gate would change that -- a person
can type a comment into the web UI that never met these rules. What a passing
check does buy is that the artifact handed off is provably the artifact that
was checked: the pass freezes an immutable copy under ``outbox/`` and records
its digest, so an edit to the mutable draft afterwards cannot masquerade as
checked work. Post the outbox copy, not the draft.

Reads:  the ``origin`` and ``upstream`` git remotes, the draft file named on
        the command line, ``.kaichi/contrib/<target>/baseline.json`` when the
        target has been measured, and the forge (through ``gh``) only when the
        draft cites an issue or pull request by number.
Writes: ``.kaichi/contrib/<target>/checks/<id>.json`` -- the check record, and
        on a pass ``.kaichi/contrib/<target>/outbox/<id>.md`` (plus
        ``<id>.title.txt`` when the artifact carries a title).

Usage:
    python3 kaichi-contributing-preflight.py --draft NOTE.md --kind comment
    python3 kaichi-contributing-preflight.py --draft BODY.md --kind pr_body
    python3 kaichi-contributing-preflight.py --draft BODY.md --kind issue_body \\
        --title "Crash when the reducer sees an empty parent set"
    python3 kaichi-contributing-preflight.py --draft NOTE.md --kind comment \\
        --side fork --json

Exit 0 = passed (record written, artifact emitted, both paths printed).
Exit 1 = refused (record written, every broken rule named, NO artifact).
Exit 2 = could not run (no remotes, unreadable draft, no gh) -- never a pass.

Deployed by kaichi and regenerated on update, so a local edit here is lost on
the next update -- change the copy in the kaichi source tree instead.
"""

from __future__ import annotations

import argparse
import hashlib
import json
import os
import re
import sys
from collections.abc import Callable, Mapping, Sequence
from dataclasses import dataclass, field
from pathlib import Path
from typing import Any

sys.path.insert(0, str(Path(__file__).resolve().parent))

from _kaichi_contributing_common import (  # noqa: E402
    EXIT_ANSWER_IS_NO,
    EXIT_CANNOT_RUN,
    EXIT_OK,
    contrib_dir,
    die,
    gh_json,
    github_full_name,
    github_owner,
    iso_utc,
    now_utc,
    remote_url,
    repo_root,
    require_gh,
    target_slug_from_full_name,
    workspace_root,
)

# --------------------------------------------------------------------------
# The two axes
# --------------------------------------------------------------------------

KIND_COMMENT = "comment"
KIND_ISSUE_BODY = "issue_body"
KIND_PR_BODY = "pr_body"
KINDS: tuple[str, ...] = (KIND_COMMENT, KIND_ISSUE_BODY, KIND_PR_BODY)

SIDE_FORK = "fork"
SIDE_UPSTREAM = "upstream"
SIDES: tuple[str, ...] = (SIDE_FORK, SIDE_UPSTREAM)

BOTH_SIDES: tuple[str, ...] = (SIDE_FORK, SIDE_UPSTREAM)
UPSTREAM_ONLY: tuple[str, ...] = (SIDE_UPSTREAM,)
COMMENT_ONLY: tuple[str, ...] = (KIND_COMMENT,)

#: Every text field that will be published, in the order it is published.
#: Checking only the body would leave the most visible line of an issue -- its
#: title -- unchecked, and would break the promise that what is sent is what was
#: digested.
ARTIFACT_FIELDS: dict[str, tuple[str, ...]] = {
    KIND_COMMENT: ("body",),
    KIND_PR_BODY: ("body",),
    KIND_ISSUE_BODY: ("title", "body"),
}

# --------------------------------------------------------------------------
# Regex helpers
# --------------------------------------------------------------------------

# The rules were written as line-oriented greps, so ``^`` and ``$`` mean line
# start and line end here too, and ``.`` never crosses a line. Both are
# deliberate: a rule that silently began matching across a newline would fire on
# sentences nobody wrote.
_DEFAULT_FLAGS = re.IGNORECASE | re.MULTILINE
_COMPILED: dict[tuple[str, int], re.Pattern[str]] = {}


def _rx(pattern: str, flags: int = _DEFAULT_FLAGS) -> re.Pattern[str]:
    key = (pattern, flags)
    compiled = _COMPILED.get(key)
    if compiled is None:
        compiled = re.compile(pattern, flags)
        _COMPILED[key] = compiled
    return compiled


def _lines_matching(pattern: str, text: str) -> str:
    """The lines of ``text`` that ``pattern`` matches, joined back together."""
    rx = _rx(pattern)
    return "\n".join(line for line in text.splitlines() if rx.search(line))


# --------------------------------------------------------------------------
# The draft under check
# --------------------------------------------------------------------------


@dataclass(frozen=True)
class Draft:
    """The artifact being checked, as fields and as one block of text."""

    fields: tuple[tuple[str, bytes], ...]
    """``(name, bytes)`` in publication order. The digest is taken over this."""

    text: str
    """Every field joined with a newline, with trailing newlines removed.

    Trailing newlines are dropped because they are invisible to a reader and
    would otherwise decide the length rule: five stray blank lines must not be
    what pushes a comment over the ceiling.
    """

    measured_bytes: int
    """UTF-8 byte length of ``text``.

    **Bytes, chosen deliberately, and never a locale's idea of a character.**
    The shell this corpus came from measured with a parameter expansion whose
    unit is whatever the ambient locale says, so 1500 two-byte characters
    measured 3000 in one environment and 1500 in another -- straddling the
    ceiling, so the same draft was refused or passed depending on the machine.
    Byte length is fixed here in code, consults nothing outside this process,
    and matches the reading the recorded baseline was taken under.
    """


def load_draft(path: Path, kind: str, title: str | None) -> Draft:
    try:
        raw = path.read_bytes()
    except OSError as exc:
        die(
            f"cannot read the draft at {path}: {exc}",
            "Name a file that exists -- a check that cannot read the draft is not a pass.",
        )

    values: list[tuple[str, bytes]] = []
    for name in ARTIFACT_FIELDS[kind]:
        if name == "body":
            values.append((name, raw))
        elif name == "title":
            values.append((name, (title or "").encode("utf-8", errors="surrogateescape")))
    joined = "\n".join(v.decode("utf-8", errors="surrogateescape") for _, v in values)
    text = joined.rstrip("\n")
    return Draft(
        fields=tuple(values),
        text=text,
        measured_bytes=len(text.encode("utf-8", errors="surrogateescape")),
    )


def artifact_digest(draft: Draft) -> str:
    """A digest over the ordered ``(field, text)`` sequence.

    Each field contributes its name, its byte length and its bytes, so two
    different splits of the same total text cannot collide.
    """
    hasher = hashlib.sha256()
    for name, value in draft.fields:
        hasher.update(name.encode("utf-8"))
        hasher.update(b"\0")
        hasher.update(str(len(value)).encode("ascii"))
        hasher.update(b"\0")
        hasher.update(value)
    return "sha256:" + hasher.hexdigest()


# --------------------------------------------------------------------------
# The baseline the disclosure rule reads
# --------------------------------------------------------------------------


@dataclass(frozen=True)
class Baseline:
    """What the measurement said about this upstream, or that there is none."""

    present: bool
    classification: str = "unmeasured"
    measured_at: str = ""
    ai_policy: bool = False

    @property
    def unmeasured(self) -> bool:
        return not self.present or self.classification == "unmeasured"

    @property
    def requires_disclosure(self) -> bool:
        """Whether an absent disclosure is a problem for this upstream.

        Required unless a real measurement says the upstream documents no
        AI-contribution policy. An absent or unmeasured baseline TIGHTENS this
        rather than relaxing it: "we never looked" is not evidence of "there is
        no policy", and reading it that way hands the permissive answer to
        every adopter who has not measured yet -- which is all of them on day
        one, exactly when the mistake is least recoverable.

        Known gap, stated rather than implied: the measurement records this
        field as a plain yes/no, so a governance read that the forge refused to
        answer is written down as "no policy" and relaxes this rule until
        someone measures again. Distinguishing "we read the guide and it says
        nothing" from "we could not read the guide" needs the measurement to
        carry that difference, which it does not yet. Re-measure before
        trusting a `false` here.
        """
        if not self.present or self.classification == "unmeasured":
            return True
        return self.ai_policy

    def as_record(self) -> dict[str, Any]:
        return {
            "present": self.present,
            "classification": self.classification,
            "measured_at": self.measured_at,
            "unmeasured": self.unmeasured,
            "ai_policy": self.ai_policy,
        }


def read_baseline(state: Path) -> Baseline:
    path = state / "baseline.json"
    if not path.is_file():
        return Baseline(present=False)
    try:
        data = json.loads(path.read_text(encoding="utf-8"))
    except (OSError, json.JSONDecodeError):
        # Unreadable is not "no policy". It is one more way of not knowing, and
        # it takes the conservative branch with the rest of them.
        return Baseline(present=False)
    if not isinstance(data, dict):
        return Baseline(present=False)
    governance = data.get("governance")
    ai_policy = bool(governance.get("ai_policy")) if isinstance(governance, dict) else False
    return Baseline(
        present=True,
        classification=str(data.get("classification", "unmeasured")),
        measured_at=str(data.get("measured_at", "")),
        ai_policy=ai_policy,
    )


# --------------------------------------------------------------------------
# Cited state
# --------------------------------------------------------------------------


@dataclass
class CitationReader:
    """Resolves ``#n`` against the forge, under a stated read budget.

    The budget is the one place this check does unbounded external work, so it
    is capped rather than left to the draft. Hitting the cap is neither a
    refusal nor a clean bill: a refusal would punish a well-cited draft, and
    silence would report "clean" over citations nobody looked at. The
    unresolved numbers are listed in full in the record instead.
    """

    target: str
    budget: int
    resolved: dict[int, str] = field(default_factory=dict)
    unresolved: list[int] = field(default_factory=list)
    budget_exhausted: bool = False

    def resolve(self, refs: Sequence[int]) -> None:
        for index, ref in enumerate(refs):
            if index >= self.budget:
                self.budget_exhausted = True
                self.unresolved.extend(refs[index:])
                return
            state = self._read(ref)
            if state is None:
                self.unresolved.append(ref)
            else:
                self.resolved[ref] = state

    def _read(self, ref: int) -> str | None:
        pull = gh_json(["api", f"repos/{self.target}/pulls/{ref}"])
        if isinstance(pull, dict) and pull.get("state"):
            if pull.get("merged_at"):
                return "MERGED"
            return str(pull["state"]).upper()
        issue = gh_json(["api", f"repos/{self.target}/issues/{ref}"])
        if isinstance(issue, dict) and issue.get("state"):
            return str(issue["state"]).upper()
        return None


# --------------------------------------------------------------------------
# The corpus
# --------------------------------------------------------------------------


@dataclass(frozen=True)
class CheckContext:
    draft: Draft
    harness: str
    baseline: Baseline
    citations: CitationReader


Firing = dict[str, Any]
Predicate = Callable[[CheckContext, Mapping[str, Any]], list[Firing]]


@dataclass(frozen=True)
class Rule:
    """One encoded mistake.

    ``params`` holds every constant the predicate reads -- thresholds and
    patterns alike -- so that the corpus version below can be derived from the
    declared rules rather than from the source text of the file. A threshold
    changed in ``params`` is therefore self-marking in every record the corpus
    produced.
    """

    id: str
    message: str
    kinds: tuple[str, ...]
    sides: tuple[str, ...]
    params: dict[str, Any]
    predicate: Predicate

    def applies(self, kind: str, side: str) -> bool:
        return kind in self.kinds and side in self.sides


def _prior_prs_claim(ctx: CheckContext, p: Mapping[str, Any]) -> list[Firing]:
    return [{}] if _rx(str(p["pattern"])).search(ctx.draft.text) else []


def _disclosure_absolute(ctx: CheckContext, p: Mapping[str, Any]) -> list[Firing]:
    disclosure = _lines_matching(str(p["disclosure_pattern"]), ctx.draft.text)
    if not disclosure:
        return []
    return [{}] if _rx(str(p["absolute_pattern"])).search(disclosure) else []


def _disclosure_required(ctx: CheckContext, p: Mapping[str, Any]) -> list[Firing]:
    """Fires on two different facts, so it says which one it fired on.

    The firing condition is ``requires_disclosure`` and is not this function's
    to widen or narrow. What is this function's job is that the rule can fire
    because the upstream was measured and documents a policy, OR because nothing
    was measured at all -- and a single sentence cannot be true of both. The
    branch picks the wording; it never picks the verdict.

    Both sentences are declared in ``params`` rather than written here, because
    the corpus version is derived from declared rule data: wording that lived in
    this function would change what a refusal says without changing the version
    stamped on the record that carries it.
    """
    if not ctx.baseline.requires_disclosure:
        return []
    disclosure = _lines_matching(str(p["disclosure_pattern"]), ctx.draft.text)
    if disclosure:
        return []
    prefix = "unmeasured" if ctx.baseline.unmeasured else "measured"
    return [{"basis": str(p[f"{prefix}_basis"]), "remedy": str(p[f"{prefix}_remedy"])}]


def _assertion_not_execution(ctx: CheckContext, p: Mapping[str, Any]) -> list[Firing]:
    return [{}] if _rx(str(p["pattern"])).search(ctx.draft.text) else []


def _approximate_counts(ctx: CheckContext, p: Mapping[str, Any]) -> list[Firing]:
    # Counted with finditer rather than findall: the pattern carries a group, and
    # findall would hand back the group's text instead of the matches, which is
    # the wrong thing to count and quietly so.
    found = sum(1 for _ in _rx(str(p["pattern"])).finditer(ctx.draft.text))
    return [{"n": found}] if found else []


def _comment_length(ctx: CheckContext, p: Mapping[str, Any]) -> list[Firing]:
    length = ctx.draft.measured_bytes
    return [{"length": length}] if length > int(p["max_bytes"]) else []


def _bold_count(ctx: CheckContext, p: Mapping[str, Any]) -> list[Firing]:
    bolds = len(_rx(str(p["pattern"])).findall(ctx.draft.text)) // 2
    return [{"bold": bolds}] if bolds > int(p["max_bolds"]) else []


def _headings_in_comment(ctx: CheckContext, p: Mapping[str, Any]) -> list[Firing]:
    fence = _rx(str(p["fence_pattern"]))
    heading = _rx(str(p["heading_pattern"]))
    inside_fence = False
    for line in ctx.draft.text.splitlines():
        if fence.search(line):
            inside_fence = not inside_fence
            continue
        if inside_fence:
            continue
        if heading.search(line):
            return [{}]
    return []


def _harness_narration(ctx: CheckContext, p: Mapping[str, Any]) -> list[Firing]:
    pattern = str(p["pattern"]).format(harness=ctx.harness)
    return [{}] if _rx(pattern).search(ctx.draft.text) else []


def _own_decision_noise(ctx: CheckContext, p: Mapping[str, Any]) -> list[Firing]:
    return [{}] if _rx(str(p["pattern"])).search(ctx.draft.text) else []


def _cited_state(ctx: CheckContext, p: Mapping[str, Any]) -> list[Firing]:
    """Whether the draft's claim about a cited number matches what it is now.

    Two things about the claim pattern are deliberate and easy to get wrong.

    It is compiled like every other rule here, so the spellings are declared
    once and matched case-insensitively. Hand-spelling the cases instead
    (``merged|MERGED``) reads like thoroughness and is a hole: it silently
    misses the sentence-initial ``Merged`` that ordinary prose is full of, and
    a miss here is a clean pass over a stale claim -- the exact silence this
    check exists to remove.

    The window counts characters and a newline is one of them, which is the one
    place this rule steps outside the line-oriented reading the rest of the
    corpus uses. It asks whether a claim sits near a citation, and a markdown
    draft wraps wherever the author's editor wrapped it; a window that stopped
    at the line end would miss the same claim purely for where the break fell.
    The cost is that a claim about something else, within the window and across
    a break, can be read as a claim about this citation -- a refusal the author
    can see, name and correct, which is the direction this check errs in.
    """
    refs = sorted({int(m) for m in _rx(str(p["citation_pattern"])).findall(ctx.draft.text)})
    if not refs:
        return []
    ctx.citations.resolve(refs)
    window = int(p["claim_window"])
    firings: list[Firing] = []
    for ref, real in sorted(ctx.citations.resolved.items()):
        said = ""
        # Read in this order on purpose: a sentence carrying more than one state
        # word is claiming the last one it says, which is how the source read it
        # and how a person reads it.
        for claim, words in (
            ("MERGED", str(p["merged_words"])),
            ("OPEN", str(p["open_words"])),
            ("CLOSED", str(p["closed_words"])),
        ):
            # The boundary after the number is a lookahead, not a consumed
            # character, so ``#12`` is still not found inside ``#123`` and a
            # citation that ends the draft still has a boundary to satisfy.
            pattern = rf"#{ref}(?![0-9])[\s\S]{{0,{window}}}({words})"
            if _rx(pattern).search(ctx.draft.text):
                said = claim
        if said and said != real:
            firings.append({"ref": ref, "said": said, "real": real})
    return firings


#: The corpus, in the order the findings are reported. Ten rules carried across
#: from the shell script this method grew in -- their messages are reproduced
#: word for word, because the wording is the teaching -- plus the cited-state
#: rule, which the shell only ever ran against an already-open pull request and
#: which belongs on the draft path: a cited state goes stale between drafting
#: and posting, and that is decidable before anyone sees it.
#:
#: One rule carries wording the original did not: ``disclosure-required`` fires
#: on a state the original could not reach, and its inherited sentence was false
#: there. Reproducing wording word for word is right only while the rule fires
#: on the same facts -- when a firing condition widens, the wording is part of
#: that change and not a comment on it.
RULES: tuple[Rule, ...] = (
    Rule(
        id="prior-prs-claim",
        message=(
            "'no existing PRs found' — maintainers search, INCLUDING your own "
            "history. Verify with gh search."
        ),
        kinds=KINDS,
        sides=BOTH_SIDES,
        params={"pattern": r"no (existing|prior) PRs? (were )?found|none found"},
        predicate=_prior_prs_claim,
    ),
    Rule(
        id="disclosure-absolute",
        message="disclosure makes a checkable 'no others' claim — drop it or enumerate.",
        kinds=KINDS,
        sides=BOTH_SIDES,
        params={
            "disclosure_pattern": r"^Disclosure:|Plugins?:|agent-assisted",
            "absolute_pattern": r"no others|only plugin|nothing else",
        },
        predicate=_disclosure_absolute,
    ),
    Rule(
        # Two branches, because this rule fires on two different facts and the
        # sentence that is true of one is false of the other. The first wording
        # was written where a measurement was read before the rule could fire,
        # so it could only ever describe a file that existed; here the rule also
        # fires when nothing was measured, and every adopter is in that state on
        # day one. A refusal that opens by quoting a measurement that never
        # happened is the first thing a new adopter reads -- and it is written
        # into the check record too, so it would be committed to their repo.
        id="disclosure-required",
        message="{basis}, and this draft carries no disclosure — {remedy}.",
        kinds=KINDS,
        sides=UPSTREAM_ONLY,
        params={
            "disclosure_pattern": r"^Disclosure:|Plugins?:|agent-assisted",
            "measured_basis": "UPSTREAM.md says this repo documents an AI-contribution policy",
            "measured_remedy": "read the policy and follow its wording",
            "unmeasured_basis": (
                "this upstream has not been measured, so whether it documents an "
                "AI-contribution policy is unknown"
            ),
            "unmeasured_remedy": (
                "measure the upstream, or disclose by default: never having looked "
                "is not evidence that there is no policy"
            ),
        },
        predicate=_disclosure_required,
    ),
    Rule(
        id="assertion-not-execution",
        message="assertion, not execution. Run it and quote the command + output.",
        kinds=KINDS,
        sides=BOTH_SIDES,
        params={
            "pattern": (
                r"by inspection|this could (cause|lead)|my review agent|"
                r"should (in theory|probably)"
            )
        },
        predicate=_assertion_not_execution,
    ),
    Rule(
        id="approximate-counts",
        message="{n} unverifiable/approximate count(s). Use 'git diff --numstat' — they re-run it.",
        kinds=KINDS,
        sides=BOTH_SIDES,
        params={"pattern": r"~[0-9]+|approximately [0-9]+|roughly [0-9]+|[0-9]+ (added )?words"},
        predicate=_approximate_counts,
    ),
    Rule(
        id="comment-length",
        message=(
            "{length} chars. A comment over ~2000 is showing off — a comment is a "
            "message, not a document."
        ),
        kinds=COMMENT_ONLY,
        sides=UPSTREAM_ONLY,
        params={"max_bytes": 2000},
        predicate=_comment_length,
    ),
    Rule(
        id="bold-count",
        message="{bold} bolds. Plain prose reads as human.",
        kinds=COMMENT_ONLY,
        sides=UPSTREAM_ONLY,
        params={"max_bolds": 4, "pattern": r"\*\*"},
        predicate=_bold_count,
    ),
    Rule(
        id="headings-in-comment",
        message="headings in a comment. It's a message to a person, not a document.",
        kinds=COMMENT_ONLY,
        sides=UPSTREAM_ONLY,
        # Fence-aware, because `# pass 6` in pasted test output is not a heading
        # and a rule that fires on every pasted test run is one you learn to
        # wave through.
        params={"fence_pattern": r"^```", "heading_pattern": r"^#{1,3} "},
        predicate=_headings_in_comment,
    ),
    Rule(
        id="harness-narration",
        message=(
            "narrating OUR process/harness. The maintainer cares about THEIR code. "
            "Keep the harness on the fork."
        ),
        kinds=KINDS,
        sides=UPSTREAM_ONLY,
        params={
            "pattern": (
                r"adversarial review round|review round|our (harness|lifecycle)|"
                r"{harness}|PRD|design doc|sprint card"
            ),
            # Derived from the board directory actually present, never
            # hardcoded: this check once grepped for one harness name, so the
            # day the harness was renamed every draft narrating it passed clean.
            "board_dirs": [".kaichi", ".gitban"],
            "fallback_harness": "kaichi|gitban",
        },
        predicate=_harness_narration,
    ),
    Rule(
        id="own-decision-noise",
        message=(
            "NOISE — you're narrating your own decision. The timeline shows it. "
            "Edit the original instead of stacking a new comment."
        ),
        kinds=COMMENT_ONLY,
        sides=UPSTREAM_ONLY,
        params={"pattern": r"^(closing|reopening|amended|correction to|correcting something)"},
        predicate=_own_decision_noise,
    ),
    Rule(
        id="cited-state",
        message="says #{ref} is {said} — it is {real} (state drifted)",
        kinds=KINDS,
        sides=BOTH_SIDES,
        params={
            "citation_pattern": r"#([0-9]+)",
            "claim_window": 40,
            # Spelled once. The match is case-insensitive like every other rule
            # in this corpus, so listing the cases would only hide a missing one.
            "merged_words": "merged",
            "open_words": "open|draft",
            "closed_words": "closed",
            "budget": 20,
        },
        predicate=_cited_state,
    ),
)

RULES_BY_ID: dict[str, Rule] = {rule.id: rule for rule in RULES}

#: A claim the repository state can contradict, reported rather than flagged.
#: It sets nothing and refuses nothing -- a ticked review box is a good sign
#: whose only failure mode is that it names a person who did not read the diff,
#: and that is a thing to confirm, not a thing to decide from here.
ATTESTATION_PATTERNS = {
    "claim": r"human (partner )?who reviewed|reviewed the complete diff",
    "box": r"^\s*-\s*\[x\]",
}
ATTESTATION_NOTE = (
    "has a ticked human-review box — CONFIRM the named account exists and the "
    "human actually read the diff"
)


def corpus_fingerprint(rules: Sequence[Rule]) -> str:
    """A version derived from the declared rules, never from this file's text.

    Reading the source would be the obvious way to fingerprint a corpus and is
    the wrong one: under a packaged binary there is no source to read, so the
    version would silently become a constant. Everything that decides a verdict
    -- rule ids, both tiering axes, the message wording and every threshold and
    pattern -- is declared data, so hashing the declaration is both complete and
    available everywhere.
    """
    payload = [
        {
            "id": rule.id,
            "message": rule.message,
            "kinds": list(rule.kinds),
            "sides": list(rule.sides),
            "params": rule.params,
        }
        for rule in rules
    ]
    blob = json.dumps(payload, sort_keys=True, separators=(",", ":"), ensure_ascii=True)
    return "c1-" + hashlib.sha256(blob.encode("utf-8")).hexdigest()[:12]


CORPUS_VERSION = corpus_fingerprint(RULES)


# --------------------------------------------------------------------------
# Running the corpus
# --------------------------------------------------------------------------


def harness_alternation(root: Path, params: Mapping[str, Any]) -> str:
    names = [str(name).lstrip(".") for name in params["board_dirs"] if (root / str(name)).is_dir()]
    return "|".join(names) if names else str(params["fallback_harness"])


@dataclass
class Evaluation:
    rules: list[dict[str, Any]] = field(default_factory=list)
    messages: list[str] = field(default_factory=list)
    advisories: list[str] = field(default_factory=list)

    @property
    def broken(self) -> list[dict[str, Any]]:
        return [row for row in self.rules if row["verdict"] == "fail"]


def evaluate(ctx: CheckContext, kind: str, side: str) -> Evaluation:
    result = Evaluation()

    claim = _rx(ATTESTATION_PATTERNS["claim"]).search(ctx.draft.text)
    box = _rx(ATTESTATION_PATTERNS["box"], re.MULTILINE).search(ctx.draft.text)
    if claim and box:
        result.advisories.append(ATTESTATION_NOTE)

    for rule in RULES:
        if not rule.applies(kind, side):
            continue
        firings = rule.predicate(ctx, rule.params)
        details = [rule.message.format(**values) for values in firings]
        result.rules.append(
            {
                "id": rule.id,
                "verdict": "fail" if details else "pass",
                "details": details,
            }
        )
        result.messages.extend(details)
    return result


# --------------------------------------------------------------------------
# The record, the artifact, and the bound on both
# --------------------------------------------------------------------------

#: Records accumulate per draft attempt, not per engagement, so a chatty
#: drafting loop writes many. The bound is stated here and is never widened to
#: fit the output: a target that needs more than this is telling you something
#: about the drafting loop, not about the cap.
RECORD_RETENTION = 50


def record_id(moment: str, digest: str) -> str:
    stamp = moment.replace("-", "").replace(":", "")
    return f"{stamp}-{digest.split(':')[-1][:8]}"


def _prune_rank(path: Path) -> tuple[int, str]:
    """Sort key for pruning: least evidence first, oldest first within a class.

    A refusal is never pruned ahead of a pass. Refusals are the evidence that
    says whether this check is catching anything real, and dropping them first
    would leave a target's history looking cleaner the more often it failed.
    """
    try:
        data = json.loads(path.read_text(encoding="utf-8"))
        outcome = str(data.get("outcome", "")) if isinstance(data, dict) else ""
    except (OSError, json.JSONDecodeError):
        return (0, path.name)
    return (2 if outcome == "refused" else 1, path.name)


def prune_records(checks: Path, keep: Path, retention: int = RECORD_RETENTION) -> list[str]:
    """Drop the least-valuable records beyond ``retention``. Returns the names.

    ``keep`` is the record just written, which is never a candidate: deleting
    the record whose path this run is about to print would be a worse answer
    than any retention policy.
    """
    existing = sorted(p for p in checks.glob("*.json") if p != keep)
    surplus = len(existing) + 1 - retention
    if surplus <= 0:
        return []
    ordered = sorted(existing, key=_prune_rank)
    dropped: list[str] = []
    for path in ordered[:surplus]:
        try:
            path.unlink()
        except OSError:  # pragma: no cover - a record we cannot delete stays
            continue
        dropped.append(path.name)
    return sorted(dropped)


def write_record(state: Path, record: dict[str, Any]) -> tuple[Path, list[str]]:
    checks = state / "checks"
    checks.mkdir(parents=True, exist_ok=True)
    path = checks / f"{record['id']}.json"
    path.write_text(
        json.dumps(record, indent=2, ensure_ascii=False) + "\n",
        encoding="utf-8",
        newline="\n",
    )
    return path, prune_records(checks, keep=path)


def write_artifact(state: Path, record_name: str, draft: Draft) -> list[tuple[Path, str]]:
    """Freeze the checked artifact. The body is copied byte for byte.

    Returned paths are paired with their location relative to the state
    directory, which is what the record carries: a record is tracked and read
    from other machines, so an absolute path in it would name a directory the
    reader does not have.
    """
    outbox = state / "outbox"
    outbox.mkdir(parents=True, exist_ok=True)
    written: list[tuple[Path, str]] = []
    for name, value in draft.fields:
        suffix = ".md" if name == "body" else f".{name}.txt"
        relative = f"outbox/{record_name}{suffix}"
        path = state / relative
        path.write_bytes(value)
        written.append((path, relative))
    return written


# --------------------------------------------------------------------------
# Command line
# --------------------------------------------------------------------------


def parse_args(argv: list[str] | None = None) -> argparse.Namespace:
    parser = argparse.ArgumentParser(
        prog="kaichi-contributing-preflight.py",
        description="Check a draft against the encoded rules before a person sends it.",
    )
    parser.add_argument("--draft", required=True, metavar="PATH", help="the artifact to check")
    parser.add_argument("--kind", required=True, choices=list(KINDS))
    parser.add_argument(
        "--side",
        choices=list(SIDES),
        default=SIDE_UPSTREAM,
        help=(
            "which side the artifact is destined for (default: upstream). The "
            "stricter side is the default and must be relaxed on purpose -- "
            "deriving it from the remote topology would be a guess, and a guess "
            "in the permissive direction is the failure this check exists to remove."
        ),
    )
    parser.add_argument(
        "--title",
        help="the issue title; required for --kind issue_body, which checks it too",
    )
    parser.add_argument("--target", metavar="OWNER/REPO", help="override the measured target")
    parser.add_argument(
        "--json",
        action="store_true",
        dest="as_json",
        help="write the check record to stdout; the human-readable report goes to stderr",
    )
    return parser.parse_args(argv)


def _display(path: Path) -> str:
    try:
        return os.path.relpath(path, Path.cwd())
    except ValueError:  # pragma: no cover - different drives on Windows
        return str(path)


def main(argv: list[str] | None = None) -> int:
    args = parse_args(argv)

    if args.kind == KIND_ISSUE_BODY and not (args.title or "").strip():
        die(
            "--kind issue_body needs --title: the title is published too, and it is "
            "the most visible line of the artifact.",
            'Re-run with --title "<the issue title>".',
        )

    root = repo_root()
    upstream_url = remote_url("upstream", root)
    target = args.target or github_full_name(upstream_url)
    if not target:
        die(
            "no 'upstream' remote -- there is no target to check this draft against.",
            "Establish it first: python3 kaichi-contributing-fork-setup.py",
            "Or name it explicitly: --target OWNER/REPO",
        )
    if not github_owner(remote_url("origin", root)):
        die(
            "no 'origin' remote -- cannot tell whose draft this is.",
            "Add your fork as 'origin', then re-run.",
        )

    require_gh()

    draft_path = Path(args.draft)
    draft = load_draft(draft_path, args.kind, args.title)

    state = contrib_dir(target_slug_from_full_name(target), workspace_root())
    baseline = read_baseline(state)

    # Derived before anything is written, so that the first check on a repo
    # cannot change the answer by creating the state directory it writes into.
    harness = harness_alternation(root, RULES_BY_ID["harness-narration"].params)
    citations = CitationReader(
        target=target, budget=int(RULES_BY_ID["cited-state"].params["budget"])
    )
    ctx = CheckContext(draft=draft, harness=harness, baseline=baseline, citations=citations)

    outcome = evaluate(ctx, args.kind, args.side)
    broken = outcome.broken
    digest = artifact_digest(draft)
    checked_at = iso_utc(now_utc())

    identifier = record_id(checked_at, digest)
    # The artifact is frozen BEFORE the record is written, so the record can name
    # it: a record that promised an artifact a later step failed to write would
    # be a claim about a file nobody has.
    artifacts = [] if broken else write_artifact(state, identifier, draft)

    record: dict[str, Any] = {
        "id": identifier,
        "checked_at": checked_at,
        "target": target,
        "kind": args.kind,
        "side": args.side,
        "artifact_digest": digest,
        "artifact_fields": [name for name, _ in draft.fields],
        "artifact_bytes": draft.measured_bytes,
        "corpus_version": CORPUS_VERSION,
        "baseline": baseline.as_record(),
        "rules_evaluated": outcome.rules,
        "advisories": outcome.advisories,
        "citations_resolved": {str(k): v for k, v in sorted(citations.resolved.items())},
        "citations_unresolved": sorted(set(citations.unresolved)),
        "citation_budget_exhausted": citations.budget_exhausted,
        "artifact_paths": [relative for _, relative in artifacts],
        "outcome": "refused" if broken else "pass",
        "broken_count": len(broken),
        "advisory": True,
    }

    record_path, pruned = write_record(state, record)

    report = sys.stderr if args.as_json else sys.stdout
    print("== kaichi-contributing preflight", file=report)
    print(f"   target: {target}   kind: {args.kind}   side: {args.side}", file=report)
    print(f"   draft:  {_display(draft_path)}", file=report)
    measured = (
        f"{baseline.classification} (measured {baseline.measured_at})"
        if baseline.present and not baseline.unmeasured
        else "UNMEASURED -- run kaichi-contributing-measure.py"
    )
    print(f"   corpus: {CORPUS_VERSION}   baseline: {measured}", file=report)
    print(file=report)
    for note in outcome.advisories:
        print(f"  [NOTE] {note}", file=report)
    for message in outcome.messages:
        print(f"  [FAIL] {message}", file=report)
    print(file=report)

    evaluated = len(outcome.rules)
    if broken:
        print(
            f"  REFUSED -- {len(broken)} of {evaluated} rule(s) evaluated are broken. "
            "No artifact was emitted.",
            file=report,
        )
    else:
        print(f"  PASS -- 0 of {evaluated} rule(s) evaluated are broken.", file=report)
        for path, _relative in artifacts:
            print(f"  artifact: {_display(path)}", file=report)
    print(f"  record:   {_display(record_path)}", file=report)

    if citations.budget_exhausted or citations.unresolved:
        print(
            f"  PARTIAL -- {len(set(citations.unresolved))} cited number(s) were not "
            "resolved and were not checked: "
            + ", ".join(f"#{n}" for n in sorted(set(citations.unresolved))),
            file=report,
        )
    if pruned:
        print(
            f"  pruned {len(pruned)} old check record(s) to stay under {RECORD_RETENTION} "
            "per target; refusals are kept ahead of passes.",
            file=report,
        )
    if not broken:
        print(
            "  Post the artifact above, not the draft: the draft stays editable and "
            "the record describes the artifact.",
            file=report,
        )
    print(
        "  This check is ADVISORY and skippable. It knows only the mistakes encoded "
        "in it, and a clean run is necessary, not sufficient.",
        file=report,
    )

    if args.as_json:
        json.dump(record, sys.stdout, indent=2, ensure_ascii=False)
        sys.stdout.write("\n")

    return EXIT_ANSWER_IS_NO if broken else EXIT_OK


if __name__ == "__main__":
    try:
        raise SystemExit(main(sys.argv[1:]))
    except KeyboardInterrupt:  # pragma: no cover - interactive
        raise SystemExit(EXIT_CANNOT_RUN) from None
