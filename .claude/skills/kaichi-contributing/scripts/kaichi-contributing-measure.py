#!/usr/bin/env python3
"""Measure what an upstream repository actually accepts, before you build for it.

Driven by the kaichi-contributing skill; not a general-purpose entry point.

The method is universal; every fact about a particular upstream is measured
here rather than written into the method's prose. That is what lets the method
land on a repository it has never seen: point it at a fork, it measures, and
the method has real data to calibrate against instead of somebody's anecdote.

``baseline.json`` is the ONLY place these numbers live. ``UPSTREAM.md`` and
``MAINTAINERS.txt`` are derived projections of it, rewritten on every run, so
they can never drift from the measurement -- do not hand-edit either; re-run
instead.

The classification has four states, not three. ``unmeasured`` is one of them
and is a first-class answer: a repository whose pull-request record could not
be read, or which has never merged anything, cannot be told apart from a quiet
one, and calling that "a working external pipeline" is the most permissive
reading available. It is reported as unmeasured, in the baseline and in both
projections, while the posture it implies is the conservative one.

Reads:  the ``origin`` and ``upstream`` git remotes, and the forge through
        ``gh`` -- the pull-request record, the contributing guide, the label
        set and the repository's manifests.
Writes: ``.kaichi/contrib/<target>/baseline.json`` (the measurement),
        ``UPSTREAM.md`` and ``MAINTAINERS.txt`` (derived projections), and
        ``LEDGER.md`` on first run only.

Usage:
    python3 kaichi-contributing-measure.py            measure and write
    python3 kaichi-contributing-measure.py --print    print the projection only

Exit 0 = it ran. 2 = it could not run (no remote, no gh, no forge answer).
Re-run when the baseline is older than about three months.

Deployed by kaichi and regenerated on update, so a local edit here is lost on
the next update -- change the copy in the kaichi source tree instead.
"""

from __future__ import annotations

import argparse
import base64
import binascii
import json
import re
import sys
from collections.abc import Iterable, Sequence
from dataclasses import dataclass, field
from pathlib import Path
from typing import Any

sys.path.insert(0, str(Path(__file__).resolve().parent))

from _kaichi_contributing_common import (  # noqa: E402
    EXIT_OK,
    contrib_dir,
    die,
    gh_json,
    github_full_name,
    github_owner,
    now_utc,
    remote_url,
    repo_root,
    require_gh,
    target_slug_from_full_name,
    workspace_root,
)

BASELINE_SCHEMA = 1
PR_LIMIT = 1000

CLASS_INTERNAL = "A"
CLASS_TRIAGE = "B"
CLASS_GOVERNED = "C"
CLASS_UNMEASURED = "unmeasured"

#: What each classification implies for how you behave. ``unmeasured`` derives
#: the conservative posture while staying visibly marked as unmeasured, so a
#: reader can always tell "we measured internal-core" from "we could not tell".
POSTURE_OF: dict[str, str] = {
    CLASS_INTERNAL: CLASS_INTERNAL,
    CLASS_TRIAGE: CLASS_TRIAGE,
    CLASS_GOVERNED: CLASS_GOVERNED,
    CLASS_UNMEASURED: CLASS_INTERNAL,
}

CLASS_LABEL: dict[str, str] = {
    CLASS_INTERNAL: "A - Internal-core",
    CLASS_TRIAGE: "B - Triage-at-scale",
    CLASS_GOVERNED: "C - Governed",
    CLASS_UNMEASURED: "unmeasured",
}

#: Below this share of merges coming from outside the core, a repository is
#: behaving as internal-core whatever its documentation says.
EXTERNAL_SHARE_INTERNAL_CORE = 5.0

BOT_LOGIN = re.compile(
    r"^app/|\[bot\]$|^(dependabot|renovate|github-actions|coderabbitai)$", re.IGNORECASE
)

CONTRIBUTING_CANDIDATES = (
    "CONTRIBUTING.md",
    ".github/CONTRIBUTING.md",
    "docs/CONTRIBUTING.md",
    "CONTRIBUTING",
)

GOVERNANCE_PATTERNS: tuple[tuple[str, str, str], ...] = (
    ("cla", r"contributor license agreement|\bCLA\b", "if yes: sign before your first push"),
    (
        "dco",
        r"developer certificate of origin|\bDCO\b|signed-off-by",
        "if yes: commit with -s, bot-enforced",
    ),
    (
        "rfc",
        r"\bRFC\b|design (proposal|document) process|enhancement proposal",
        "if yes: design changes are NOT pull requests",
    ),
    (
        "ai_policy",
        r"\bAI\b|LLM|generative|copilot|chatgpt|ai-generated|ai-assisted",
        "if yes: read it and follow it literally",
    ),
    (
        "socialize_first",
        r"open an issue|discussion (first|before)|talk through your idea|"
        r"before (you )?(start|submit)",
        "if yes: socializing is load-bearing",
    ),
    ("small_prs", r"small and focused|single purpose|one (change|thing) per", ""),
)

FIRST_ISSUE_LABEL = re.compile(r"good.?first.?issue|help.?wanted", re.IGNORECASE)


# --------------------------------------------------------------------------
# Forge reads
# --------------------------------------------------------------------------


def fetch_pull_requests(target: str) -> list[dict[str, Any]] | None:
    """The pull-request record, in ONE fetch reused for every count.

    One fetch rather than five: separate queries would rate-limit on a large
    repository and could observe five different repository states, so the
    numbers would not describe one moment. ``None`` means the forge did not
    answer -- which is not zero, and must never be counted as zero.
    """
    data = gh_json(
        [
            "pr",
            "list",
            "-R",
            target,
            "--state",
            "all",
            "--limit",
            str(PR_LIMIT),
            "--json",
            "number,author,mergedAt,closedAt,state,additions,deletions,changedFiles,"
            "mergedBy,createdAt",
        ]
    )
    if not isinstance(data, list):
        return None
    return [row for row in data if isinstance(row, dict)]


def fetch_content(target: str, path: str) -> str | None:
    """The decoded text of a repository file, or ``None`` when it is absent.

    Decoded with the standard library. The shell this replaced shelled out to a
    base64 binary whose decode flag differs between platforms, so the probe
    silently produced nothing on half the machines it claimed to support.
    """
    data = gh_json(["api", f"repos/{target}/contents/{path}"])
    if not isinstance(data, dict):
        return None
    encoded = data.get("content")
    if not isinstance(encoded, str):
        return None
    try:
        return base64.b64decode(encoded).decode("utf-8", errors="replace")
    except (binascii.Error, ValueError):
        return None


def probe_exists(target: str, path: str) -> bool:
    data = gh_json(["api", f"repos/{target}/contents/{path}"])
    return isinstance(data, dict) and bool(data.get("name"))


def count_first_issue_labels(target: str) -> int:
    data = gh_json(["api", f"repos/{target}/labels?per_page=100"])
    if not isinstance(data, list):
        return 0
    return sum(
        1
        for row in data
        if isinstance(row, dict) and FIRST_ISSUE_LABEL.search(str(row.get("name", "")))
    )


def list_workflows(target: str) -> list[str]:
    data = gh_json(["api", f"repos/{target}/contents/.github/workflows"])
    if not isinstance(data, list):
        return []
    return [str(row["name"]) for row in data if isinstance(row, dict) and row.get("name")]


# --------------------------------------------------------------------------
# Arithmetic
# --------------------------------------------------------------------------


def median(values: Sequence[int]) -> int:
    """The upper-middle element of the sorted values, or 0 when there are none.

    The upper-middle element rather than the mean of the middle two, kept from
    the measurement this replaced so a baseline taken now is comparable with one
    taken before.
    """
    if not values:
        return 0
    ordered = sorted(values)
    return ordered[len(ordered) // 2]


def _login(row: dict[str, Any]) -> str:
    author = row.get("author")
    if isinstance(author, dict):
        return str(author.get("login", ""))
    return ""


def is_bot(row: dict[str, Any]) -> bool:
    author = row.get("author")
    if isinstance(author, dict) and author.get("is_bot"):
        return True
    return bool(BOT_LOGIN.search(_login(row)))


def core_team(rows: Iterable[dict[str, Any]]) -> list[str]:
    """Anyone who has merged a pull request.

    Merge rights are the only membership signal visible without organisation
    access, and they are the one that decides whether your work lands.
    """
    logins: set[str] = set()
    for row in rows:
        merged_by = row.get("mergedBy")
        if isinstance(merged_by, dict) and merged_by.get("login"):
            logins.add(str(merged_by["login"]))
    return sorted(logins)


def external_merges(rows: Iterable[dict[str, Any]], core: Sequence[str]) -> list[dict[str, Any]]:
    """Merged pull requests from outside the core team, excluding bots.

    Bot detection leads with the forge's own flag rather than with login
    patterns: a bot author is reported as ``app/<name>``, which matches neither
    the ``[bot]`` suffix nor a bare login, and trusting the patterns alone once
    counted dozens of dependency-bump merges as external contributions -- which
    inflated the external share several times over and misclassified the
    repository.
    """
    core_set = set(core)
    out = []
    for row in rows:
        if not row.get("mergedAt") or is_bot(row) or _login(row) in core_set:
            continue
        out.append(row)
    return out


# --------------------------------------------------------------------------
# The measurement
# --------------------------------------------------------------------------


@dataclass
class Measurement:
    target: str
    fork_owner: str
    measured_at: str
    corpus_read: bool
    counts: dict[str, Any] = field(default_factory=dict)
    governance: dict[str, Any] = field(default_factory=dict)
    ci: dict[str, Any] = field(default_factory=dict)
    core: list[str] = field(default_factory=list)
    classification: str = CLASS_UNMEASURED
    why: str = ""

    @property
    def unmeasured(self) -> bool:
        return self.classification == CLASS_UNMEASURED

    @property
    def posture(self) -> str:
        return POSTURE_OF[self.classification]

    def as_baseline(self) -> dict[str, Any]:
        return {
            "schema": BASELINE_SCHEMA,
            "target": self.target,
            "measured_at": self.measured_at,
            "fork_owner": self.fork_owner,
            "classification": self.classification,
            "posture": self.posture,
            "unmeasured": self.unmeasured,
            "why": self.why,
            "pr_corpus": {"read": self.corpus_read, "limit": PR_LIMIT},
            "counts": self.counts,
            "governance": self.governance,
            "ci": self.ci,
            "core_team": self.core,
        }


def classify(
    corpus_read: bool, merged: int, external_pct: float | None, governance: dict[str, Any]
) -> tuple[str, str]:
    """Four states, ordered by what blocks soonest.

    Governance is read first because a signature or proposal gate blocks before
    any contribution rate matters, and it is measured from documents rather than
    inferred from counts -- so it is still a real finding on a repository whose
    pull-request record could not be read.

    The two remaining unknowns -- a record the forge would not hand over, and a
    repository that has never merged anything -- both resolve to ``unmeasured``.
    They used to resolve to the most permissive archetype, which meant the two
    most conservative situations produced the most confident advice.
    """
    contributing = governance.get("contributing_file") or "the contributing guide"
    if governance.get("cla") or governance.get("dco") or governance.get("rfc"):
        return CLASS_GOVERNED, f"a signature or proposal gate is documented in {contributing}"
    if not corpus_read:
        return (
            CLASS_UNMEASURED,
            "the pull-request record could not be read, so the external-contribution "
            "share is unknown",
        )
    if merged == 0:
        return (
            CLASS_UNMEASURED,
            "this repository has merged nothing, so there is no external-contribution "
            "share to measure",
        )
    if external_pct is not None and external_pct < EXTERNAL_SHARE_INTERNAL_CORE:
        return CLASS_INTERNAL, f"external merges are {external_pct}% of all merges"
    return CLASS_TRIAGE, f"external contribution is a working pipeline ({external_pct}% of merges)"


def measure(target: str, fork_owner: str) -> Measurement:
    today = now_utc().strftime("%Y-%m-%d")
    rows = fetch_pull_requests(target)
    corpus_read = rows is not None
    rows = rows or []

    merged_rows = [r for r in rows if r.get("mergedAt")]
    closed_rows = [r for r in rows if r.get("state") == "CLOSED" and not r.get("mergedAt")]
    open_rows = [r for r in rows if r.get("state") == "OPEN"]
    core = core_team(rows)
    external = external_merges(rows, core)

    merged = len(merged_rows)
    # No denominator, no percentage -- and no "n/a" standing in for one either.
    # A printed "n/a%" reads as a measurement in the sentence around it.
    external_pct = round(100.0 * len(external) / merged, 1) if merged else None

    counts = {
        "merged": merged,
        "closed_unmerged": len(closed_rows),
        "open": len(open_rows),
        "external_merged": len(external),
        "external_merged_pct": external_pct,
        "external_merge_median_additions": median([int(r.get("additions") or 0) for r in external]),
        "external_merge_median_files": median([int(r.get("changedFiles") or 0) for r in external]),
        "closed_unmerged_median_additions": median(
            [int(r.get("additions") or 0) for r in closed_rows]
        ),
        "sampled": len(rows),
    }

    contributing_file = ""
    for candidate in CONTRIBUTING_CANDIDATES:
        if probe_exists(target, candidate):
            contributing_file = candidate
            break
    contributing_text = fetch_content(target, contributing_file) if contributing_file else ""

    governance: dict[str, Any] = {"contributing_file": contributing_file}
    for name, pattern, _consequence in GOVERNANCE_PATTERNS:
        governance[name] = bool(
            contributing_text and re.search(pattern, contributing_text, re.IGNORECASE)
        )
    governance["pr_template"] = probe_exists(target, ".github/pull_request_template.md")
    governance["first_issue_labels"] = count_first_issue_labels(target)

    classification, why = classify(corpus_read, merged, external_pct, governance)

    return Measurement(
        target=target,
        fork_owner=fork_owner,
        measured_at=today,
        corpus_read=corpus_read,
        counts=counts,
        governance=governance,
        ci=detect_ci(target),
        core=core,
        classification=classification,
        why=why,
    )


# --------------------------------------------------------------------------
# Reproducing their CI
# --------------------------------------------------------------------------

SCRIPT_NAMES = re.compile(r"^(test|typecheck|lint.*|format|spell-?check|check|build)$")
MAKE_TARGET = re.compile(r"^(test|lint|check|fmt|format|build)[a-z-]*:", re.MULTILINE)


def detect_ci(target: str) -> dict[str, Any]:
    """The commands a contributor is expected to have run, read from the repo.

    Probing only one ecosystem's manifest would hand every other adopter an
    empty section and no hint, so each is probed in turn and the workflow files
    are the last resort -- naming where to look beats reporting nothing found.
    """
    package = fetch_content(target, "package.json")
    if package:
        commands = _node_commands(package)
        if commands:
            return {"ecosystem": "node", "commands": commands}

    if fetch_content(target, "pyproject.toml"):
        return {
            "ecosystem": "python",
            "commands": ["pytest", "ruff check .", "mypy .", "(verify against their CI workflow)"],
        }
    if fetch_content(target, "go.mod"):
        return {"ecosystem": "go", "commands": ["go test ./...", "go vet ./...", "gofmt -l ."]}
    if fetch_content(target, "Cargo.toml"):
        return {
            "ecosystem": "rust",
            "commands": ["cargo test", "cargo clippy -- -D warnings", "cargo fmt --check"],
        }
    makefile = fetch_content(target, "Makefile")
    if makefile:
        targets = [m.group(1) for m in MAKE_TARGET.finditer(makefile)]
        if targets:
            return {"ecosystem": "make", "commands": [f"make {t}" for t in targets]}

    workflows = list_workflows(target)
    if workflows:
        return {"ecosystem": "unknown", "commands": [f".github/workflows/{w}" for w in workflows]}
    return {
        "ecosystem": "unknown",
        "commands": ["(no manifest or workflow found -- ask on the issue thread)"],
    }


def _node_commands(package_json: str) -> list[str]:
    try:
        data = json.loads(package_json)
    except json.JSONDecodeError:
        return []
    if not isinstance(data, dict):
        return []
    runner = str(data.get("packageManager", "")).split("@")[0] or "npm"
    if runner == "npm":
        runner = "npm run"
    scripts = data.get("scripts")
    if not isinstance(scripts, dict):
        return []
    return [f"{runner} {name}" for name in sorted(scripts) if SCRIPT_NAMES.match(str(name))]


# --------------------------------------------------------------------------
# Projections
# --------------------------------------------------------------------------


def _yes_no(value: object) -> str:
    return "yes" if value else "no"


def render_upstream_md(m: Measurement) -> str:
    counts = m.counts
    pct = counts.get("external_merged_pct")
    share = f"**{counts['external_merged']} ({pct}%)**" if pct is not None else "**not measured**"
    # Only a measured share can be a small one. Printing "small N" beside "not
    # measured" reads as a caveat on a number, which is the one thing that cell
    # is there to say does not exist.
    small_n = (
        "small N -- a floor, not a rate"
        if pct is not None and counts["external_merged"] < 20
        else ""
    )

    lines = [
        f"# Upstream baseline -- {m.target}",
        "",
        "**Generated from `baseline.json`. Do not hand-edit; re-run the measurement instead.**",
        f"Measured: {m.measured_at} - fork: {m.fork_owner} - "
        "re-measure when older than about three months.",
        "",
        "> `baseline.json` is the only place these numbers live. This file is a projection of",
        "> it, rewritten on every run, so the two can never drift.",
        "",
        f"## Classification: **{CLASS_LABEL[m.classification]}**",
        "",
        f"Because {m.why}.",
    ]
    if m.unmeasured:
        lines += [
            "",
            "**UNMEASURED.** This is not a reading of the repository -- it is the absence of",
            f"one. Behave as archetype {CLASS_LABEL[m.posture]} until a real measurement says",
            "otherwise, and treat any advice derived from this file as provisional.",
        ]
    lines += [
        "",
        "## Measured",
        "",
        "| | | |",
        "|---|---:|---|",
        f"| Merged, all time | {counts['merged']} | |",
        f"| Closed **unmerged** | {counts['closed_unmerged']} | |",
        f"| Open | {counts['open']} | |",
        f"| Merges from **external** (non-core, non-bot) authors | {share} | {small_n} |",
        f"| Median **external merge** size | "
        f"**+{counts['external_merge_median_additions']} lines, "
        f'{counts["external_merge_median_files"]} files** | this is what "small" means here |',
        f"| Median **closed-unmerged** size | "
        f"**+{counts['closed_unmerged_median_additions']} lines** | where rejection concentrates |",
        "",
        "## Governance (probed from the repo)",
        "",
        "| Probe | Result | Consequence |",
        "|---|---|---|",
        f"| CONTRIBUTING | {m.governance.get('contributing_file') or 'none found'} | |",
    ]
    labels = {
        "cla": "CLA required",
        "dco": "DCO / sign-off",
        "rfc": "RFC / design-proposal process",
        "ai_policy": "AI-contribution policy mentioned",
        "socialize_first": "Asks you to socialize first",
        "small_prs": "Asks for small, focused PRs",
    }
    for name, _pattern, consequence in GOVERNANCE_PATTERNS:
        lines.append(f"| {labels[name]} | {_yes_no(m.governance.get(name))} | {consequence} |")
    lines += [
        f"| PR template | {_yes_no(m.governance.get('pr_template'))} | "
        "if yes: filling it in is the price of being read |",
        f"| good-first-issue / help-wanted labels | {m.governance.get('first_issue_labels', 0)} | "
        "a triage pipeline that expects outsiders |",
        "",
        f"## Reproduce their CI (ecosystem: {m.ci.get('ecosystem', 'unknown')})",
        "",
        "```",
        *[f"  {command}" for command in m.ci.get("commands", [])],
        "```",
        "",
        "Run these and paste the real output -- never a summary. Ecosystem-inferred commands",
        "are a starting point; the repository's own CI workflow is the authority.",
        "",
        "## Core team (merge rights, by who merged)",
        "",
    ]
    lines += [f"- {login}" for login in m.core] or ["- (none seen in the sampled record)"]
    lines += [
        "",
        "## Still to check by hand -- no query can see these",
        "",
        "- Is a maintainer already building this in-house? Only the issue thread hints.",
        "- Why were recent external pull requests *really* closed? Read the operative",
        "  sentence on a few.",
        "- Is there an unwritten bar -- signing, commit shape, test placement -- that",
        "  surfaced once as a comment on a superseded pull request?",
        "",
    ]
    return "\n".join(lines)


def render_maintainers_txt(m: Measurement) -> str:
    lines = [
        f"# Core team of {m.target} by merge rights, measured {m.measured_at}.",
        "# Generated from baseline.json -- do not hand-edit.",
    ]
    if m.unmeasured:
        lines.append(
            "# NOTE: the measurement is UNMEASURED -- this roster may be incomplete or empty."
        )
    lines += m.core
    return "\n".join(lines) + "\n"


LEDGER_TEMPLATE = """# Credibility ledger -- {target}

**Read before engaging upstream. Update after every upstream interaction.**

The bet: *small, grounded, issue-blessed work compounds standing with a maintaining team,
until a maintainer opens our pull request expecting it to be worth their time.* That is
falsifiable. This is where it gets checked.

**It is an index, not an archive.** The forge holds the source of truth; this points at it.
Keep rows short and link out. Refresh the thread list with the sweep script.

**One exception to "keep it short":** when we are rejected or criticized, **quote the
operative sentence** in the maintainer's own words. We soften bad news about ourselves
without noticing -- "they had scope concerns" and the actual sentence are not the same
event after a paraphrase.

> This file is STATE, not guidance. It records what happened and where we stand. The
> measured numbers live in `baseline.json`; the method lives in the skill. Do not put
> instructions here.

---

## Scoreboard

| Signal | Count |
|---|---:|
| Pull requests merged (ours) | 0 |
| Pull requests open (ours) | 0 |
| Pull requests self-closed (ours) | 0 |
| Core-maintainer responses to us | 0 |
| Our work taken into someone else's pull request | 0 |
| Pull requests closed/rejected *by upstream* | 0 |

## Positive

| Date | What | Where |
|---|---|---|
| - | *(nothing yet)* | |

## Negative / lessons

| Date | What | Where | Cost / status |
|---|---|---|---|
| - | *(nothing yet)* | | |

### Standing risks

| Risk | Severity |
|---|---|
| *(fill from the baseline's classification)* | |

## In flight

| Pull request / thread | Base | What | Status |
|---|---|---|---|
| - | | | |

---

## What belongs here

A row only when **someone else did something because of what we did** -- a maintainer
response, a citation, our code taken, a close with a reason -- or when **we did something
we should not repeat**.

**Never log volume.** Pull requests opened, docs written, lines changed: inputs, not
signals. A ledger full of them is a mood board.
"""

LEDGER_PLACEHOLDER = "<upstream>"


def seed_ledger(state: Path, target: str) -> str:
    """Name the upstream in the ledger, and say plainly what happened either way.

    The measurement this replaced rewrote a placeholder only if it was still
    there and printed its success banner unconditionally, so a ledger that was
    never named looked named. Every branch below returns a sentence describing
    what it actually did.
    """
    ledger = state / "LEDGER.md"
    if not ledger.is_file():
        ledger.write_text(LEDGER_TEMPLATE.format(target=target), encoding="utf-8", newline="\n")
        return f"wrote LEDGER.md, naming {target}"
    text = ledger.read_text(encoding="utf-8")
    if LEDGER_PLACEHOLDER in text:
        ledger.write_text(text.replace(LEDGER_PLACEHOLDER, target), encoding="utf-8", newline="\n")
        return f"named the upstream in the existing LEDGER.md: {target}"
    return (
        "LEDGER.md already exists and carries no placeholder -- left it exactly as it "
        "was, and it may name a different upstream"
    )


# --------------------------------------------------------------------------
# Command line
# --------------------------------------------------------------------------


def parse_args(argv: list[str] | None = None) -> argparse.Namespace:
    parser = argparse.ArgumentParser(
        prog="kaichi-contributing-measure.py",
        description="Measure what an upstream repository actually accepts.",
    )
    parser.add_argument(
        "--print",
        action="store_true",
        dest="print_only",
        help="print the human projection to stdout and write nothing at all",
    )
    parser.add_argument("--target", metavar="OWNER/REPO", help="override the upstream remote")
    return parser.parse_args(argv)


def main(argv: list[str] | None = None) -> int:
    args = parse_args(argv)

    root = repo_root()
    target = args.target or github_full_name(remote_url("upstream", root))
    if not target:
        die(
            "no 'upstream' remote -- there is nothing to measure.",
            "Establish it first: python3 kaichi-contributing-fork-setup.py",
            "Or name it explicitly: --target OWNER/REPO",
        )
    fork_owner = github_owner(remote_url("origin", root)) or "unknown"

    require_gh()

    print(f"  . measuring {target} (this takes a minute)", file=sys.stderr)
    measurement = measure(target, fork_owner)

    if args.print_only:
        sys.stdout.write(render_upstream_md(measurement))
        return EXIT_OK

    state = contrib_dir(target_slug_from_full_name(target), workspace_root(), create=True)
    (state / "baseline.json").write_text(
        json.dumps(measurement.as_baseline(), indent=2, ensure_ascii=False) + "\n",
        encoding="utf-8",
        newline="\n",
    )
    (state / "UPSTREAM.md").write_text(
        render_upstream_md(measurement), encoding="utf-8", newline="\n"
    )
    (state / "MAINTAINERS.txt").write_text(
        render_maintainers_txt(measurement), encoding="utf-8", newline="\n"
    )
    ledger_note = seed_ledger(state, target)

    print(
        f"  wrote baseline.json, UPSTREAM.md and MAINTAINERS.txt under {state}",
        file=sys.stderr,
    )
    print(f"  {ledger_note}", file=sys.stderr)
    print(f"  classification: {CLASS_LABEL[measurement.classification]}", file=sys.stderr)
    if measurement.unmeasured:
        print(
            "  UNMEASURED -- no external-contribution share was measured. Both projections "
            f"say so, and the posture to behave by is {CLASS_LABEL[measurement.posture]}.",
            file=sys.stderr,
        )
    return EXIT_OK


if __name__ == "__main__":
    raise SystemExit(main(sys.argv[1:]))
