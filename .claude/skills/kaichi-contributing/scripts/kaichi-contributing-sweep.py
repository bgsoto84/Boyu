#!/usr/bin/env python3
"""Sweep every upstream thread you have touched for activity you have not seen.

Driven by the kaichi-contributing skill; not a general-purpose entry point.

The thread list is DERIVED from the forge, never hand-maintained -- a manifest
you had to remember to update would go stale silently, and the sweep would then
report "nothing new" while skipping a thread. The forge already knows every
issue and pull request you authored or commented on; that IS the manifest.

Reads:  the ``origin`` and ``upstream`` git remotes, the maintainer roster at
        ``.kaichi/contrib/<target>/MAINTAINERS.txt`` (or the ``MAINTAINERS``
        environment variable), and the forge, through ``gh``.
Writes: ``.kaichi/contrib/<target>/WATCH.state`` -- the last-swept mark, and
        the only state this script owns. It stays ignored by git: a sweep is a
        read, and a tracked mark would dirty the tree on every run.

This is ADVISORY. It gates nothing, and nothing may be built to trust it.

Usage:
    python3 kaichi-contributing-sweep.py              activity since the last run
    python3 kaichi-contributing-sweep.py --since 24h  a window; does not move the mark
    python3 kaichi-contributing-sweep.py --all        every touched thread, ignoring time

Deployed by kaichi and regenerated on update, so a local edit here is lost on
the next update -- change the copy in the kaichi source tree instead.
"""

from __future__ import annotations

import argparse
import os
import sys
from pathlib import Path
from typing import Any

sys.path.insert(0, str(Path(__file__).resolve().parent))

from _kaichi_contributing_common import (  # noqa: E402
    EPOCH_ISO,
    EXIT_OK,
    contrib_dir,
    die,
    gh_api_pages,
    gh_json,
    github_full_name,
    github_owner,
    iso_utc,
    now_utc,
    one_line,
    parse_window,
    read_maintainers,
    remote_url,
    repo_root,
    require_gh,
    target_slug_from_full_name,
    unique_ints,
    workspace_root,
)

RULE = "=" * 62
THIN = "-" * 62


def parse_args(argv: list[str] | None = None) -> argparse.Namespace:
    parser = argparse.ArgumentParser(
        prog="kaichi-contributing-sweep.py",
        description="Report activity on the upstream threads you have touched.",
    )
    group = parser.add_mutually_exclusive_group()
    group.add_argument(
        "--all",
        action="store_true",
        help="list every touched thread and its state, ignoring timestamps",
    )
    group.add_argument(
        "--since",
        metavar="WINDOW",
        help="report a fixed window (24h, 7d, 30m, 2w) without moving the mark",
    )
    return parser.parse_args(argv)


def derive_threads(upstream: str, me: str) -> list[int]:
    """Every issue and pull request ``me`` authored or commented on upstream.

    Both the issue and the pull-request searches are required: the forge's
    issue search does not return pull requests, so a single query would silently
    skip every PR -- including your own.
    """
    numbers: list[Any] = []
    for kind in ("issues", "prs"):
        for role in ("author", "commenter"):
            found = gh_json(
                [
                    "search",
                    kind,
                    "--repo",
                    upstream,
                    f"--{role}",
                    me,
                    "--limit",
                    "100",
                    "--json",
                    "number",
                ]
            )
            if isinstance(found, list):
                numbers.extend(row.get("number") for row in found if isinstance(row, dict))
    return unique_ints(numbers)


def new_comments(upstream: str, number: int, since: str, me: str) -> list[tuple[str, str, str]]:
    rows = gh_api_pages(f"repos/{upstream}/issues/{number}/comments?since={since}")
    out = []
    for row in rows:
        if not isinstance(row, dict):
            continue
        who = (row.get("user") or {}).get("login", "")
        if not who or who == me:
            continue
        out.append((who, row.get("created_at", ""), one_line(row.get("body"))))
    return out


def new_reviews(upstream: str, number: int, since: str, me: str) -> list[tuple[str, str, str]]:
    rows = gh_api_pages(f"repos/{upstream}/pulls/{number}/reviews")
    out = []
    for row in rows:
        if not isinstance(row, dict):
            continue
        who = (row.get("user") or {}).get("login", "")
        submitted = row.get("submitted_at") or ""
        if not who or who == me or submitted <= since:
            continue
        out.append((who, row.get("state", ""), one_line(row.get("body"))))
    return out


def main(argv: list[str] | None = None) -> int:
    args = parse_args(argv)

    root = repo_root()
    upstream = github_full_name(remote_url("upstream", root))
    if not upstream:
        die(
            "no 'upstream' remote -- there is nothing to sweep.",
            "Establish it first: python3 kaichi-contributing-fork-setup.py",
        )
    me = github_owner(remote_url("origin", root))
    if not me:
        die(
            "no 'origin' remote -- cannot tell whose threads to sweep.",
            "Add your fork as 'origin', then re-run.",
        )

    require_gh()

    # Resolved, not created: a window or an --all listing writes nothing, and a
    # read that leaves a directory behind is a side effect nobody asked for.
    # The mark's own write creates it, below.
    state = contrib_dir(target_slug_from_full_name(upstream), workspace_root())
    mark = state / "WATCH.state"

    if args.all:
        mode, since = "all", EPOCH_ISO
    elif args.since:
        try:
            window = parse_window(args.since)
        except ValueError as exc:
            die(str(exc))
        mode, since = "window", iso_utc(now_utc() - window)
    elif mark.is_file() and mark.read_text(encoding="utf-8").strip():
        mode, since = "since-last", mark.read_text(encoding="utf-8").strip()
    else:
        mode, since = "since-last", EPOCH_ISO

    maintainers = set(read_maintainers(state, os.environ.get("MAINTAINERS")))
    # An empty roster used to mean "no flag, no error", so a sweep with a
    # missing roster printed its summary while flagging nothing -- and the
    # whole point of this sweep is not missing a maintainer's word. Scoped to
    # the modes that would have flagged: --all reports no author at all, so
    # warning there is noise about a signal that mode never carries.
    if not maintainers and mode != "all":
        print(
            "WARNING: no maintainer roster found -- NO maintainer flags this run. "
            "Run kaichi-contributing-measure.py to generate one.",
            file=sys.stderr,
        )

    started = iso_utc(now_utc())
    print(f"{RULE}\n  upstream sweep -- {upstream}")
    print("  every thread you have touched" if mode == "all" else f"  activity since {since}")
    print()

    threads = derive_threads(upstream, me)
    if not threads:
        print("  (no threads found -- either you have not engaged upstream yet, or the")
        print("   forge returned nothing for this account.)")
        return EXIT_OK

    needs_reply = 0
    checked = 0
    unreadable: list[int] = []
    for number in threads:
        issue = gh_json(["api", f"repos/{upstream}/issues/{number}"])
        if not isinstance(issue, dict) or not issue.get("state"):
            # Counted and named, never quietly dropped: a thread folded into the
            # denominator without being read turns "0 of 5 have new activity"
            # into a claim about a thread nobody looked at.
            unreadable.append(number)
            continue
        checked += 1
        is_pr = issue.get("pull_request") is not None
        kind = "PR" if is_pr else "issue"
        title = str(issue.get("title", ""))

        if mode == "all":
            print(f"  {kind:<5} #{number:<5} [{issue['state']}] {title[:60]}")
            continue

        comments = new_comments(upstream, number, since, me)
        reviews = new_reviews(upstream, number, since, me) if is_pr else []
        if not comments and not reviews:
            continue

        needs_reply += 1
        print(THIN)
        print(f"  {kind} #{number} [{issue['state']}] -- {title}")
        print(f"  https://github.com/{upstream}/issues/{number}")
        for who, state_name, body in reviews:
            print(f"    * REVIEW by @{who} ({state_name})")
            print(f"      {body}")
        for who, when, body in comments:
            flag = "  [MAINTAINER]" if who in maintainers else ""
            print(f"    -> @{who}{flag}  {when}")
            print(f"      {body}")
        print()

    print(RULE)
    threads_word = "thread" if checked == 1 else "threads"
    if mode == "all":
        print(f"  {checked} {threads_word} touched.")
    else:
        have = "has" if checked == 1 else "have"
        print(f"  {needs_reply} of {checked} {threads_word} {have} new activity.")
    if unreadable:
        print(
            f"  {len(unreadable)} thread(s) could NOT be read and are not in that count: "
            + ", ".join(f"#{n}" for n in unreadable)
        )
    if mode != "all":
        if needs_reply == 0:
            print("  Nothing to answer. Silence here is expected, not a verdict -- read it")
            print("  against the measured baseline before reading anything into it.")
        else:
            print()
            print("  For each: decide reply / record / ignore.")
            print("  Anything where SOMEONE ELSE ACTED because of you -- a citation, your")
            print("  code taken, a close with a reason -- goes in LEDGER.md. Routine")
            print("  chatter does not; that ledger is signals, not a log.")

    # Only a real sweep advances the mark. A window or an --all listing is a
    # question about the past, and moving the mark for one would silently skip
    # everything between the window's start and now on the next run.
    if mode == "since-last":
        mark.parent.mkdir(parents=True, exist_ok=True)
        mark.write_text(started + "\n", encoding="utf-8", newline="\n")

    return EXIT_OK


if __name__ == "__main__":
    raise SystemExit(main())
