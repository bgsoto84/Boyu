#!/usr/bin/env python3
"""Establish the fetch-only ``upstream`` remote the contributing method assumes.

Driven by the kaichi-contributing skill; not a general-purpose entry point.
Run once per clone. Idempotent and safe to re-run.

What this guarantees is the part that does NOT travel through git: an
``upstream`` remote whose PUSH url is disabled, so a stray ``git push upstream``
can never reach the project you are contributing to. The clean-diff guarantee is
separate and structural -- it comes from cutting every contribution branch fresh
off ``upstream/main`` and moving only code onto it, not from hiding files.

This sits ALONGSIDE kaichi's per-remote isolation, and is not a duplicate of it:
isolation governs what is *pushed* to a remote you already have, this governs
whether an upstream remote *exists to fetch from* at all. It deliberately writes
no isolation config and touches no repository exclude file.

Reads:  the git remotes of the clone you are standing in; the fork's parent from
        the forge, through ``gh``; the ``UPSTREAM_URL`` environment variable.
Writes: the ``upstream`` remote's fetch and push URLs. Nothing else.

Exit 0 = the topology holds. 1 = it ran and the topology is wrong.
2 = it could not run (no repository, no ``gh``, no URL to add).

Deployed by kaichi and regenerated on update, so a local edit here is lost on
the next update -- change the copy in the kaichi source tree instead.
"""

from __future__ import annotations

import os
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))

from _kaichi_contributing_common import (  # noqa: E402
    EXIT_ANSWER_IS_NO,
    EXIT_OK,
    die,
    gh_json,
    remote_url,
    repo_root,
    require_gh,
    run,
)

DISABLED_PUSH = "DISABLED_no_direct_push_to_upstream"


def derive_parent_url() -> str | None:
    """The fork's parent, asked of the forge rather than of the operator.

    The forge already knows what this repository was forked from; prompting for
    a fact it will hand over is friction, and a hand-typed URL is a chance to
    typo the repository every later measurement is taken against.
    """
    data = gh_json(["repo", "view", "--json", "parent"])
    if not isinstance(data, dict):
        return None
    parent = data.get("parent")
    if not isinstance(parent, dict):
        return None
    owner = (parent.get("owner") or {}).get("login")
    name = parent.get("name")
    if not owner or not name:
        return None
    return f"https://github.com/{owner}/{name}.git"


def ensure_upstream(root: Path) -> None:
    existing = remote_url("upstream", root)
    if existing:
        print(f"[OK]   upstream remote exists: {existing}")
        return

    url = os.environ.get("UPSTREAM_URL", "").strip() or derive_parent_url()
    if url and not os.environ.get("UPSTREAM_URL", "").strip():
        print(f"[INFO] derived upstream from the fork's parent: {url}")
    # Adding an empty remote "succeeds", and then every later script reports a
    # blank upstream while printing its own success banner. Refuse instead.
    if not url:
        die(
            "no 'upstream' remote, and no URL to add one with.",
            "Either this clone is not a fork the forge knows about, or gh could not",
            "read its parent. Re-run with the URL supplied:",
            "  UPSTREAM_URL=https://github.com/<owner>/<repo>.git \\",
            "    python3 kaichi-contributing-fork-setup.py",
        )
    added = run(["git", "-C", str(root), "remote", "add", "upstream", url])
    if added.returncode != 0:
        die(f"could not add the upstream remote: {added.stderr.strip()}")
    print(f"[OK]   added upstream -> {url}")


def disable_push(root: Path) -> None:
    """Point the push URL at a sentinel, keeping any sentinel already there."""
    current = remote_url("upstream", root, push=True) or ""
    if not current.startswith("DISABLED"):
        run(["git", "-C", str(root), "remote", "set-url", "--push", "upstream", DISABLED_PUSH])
    print(
        f"[OK]   upstream push URL: {remote_url('upstream', root, push=True)}"
        " (a stray 'git push upstream' now fails)"
    )


def main(argv: list[str] | None = None) -> int:
    if argv:
        die(f"unexpected argument: {argv[0]}", "This script takes no arguments.")

    root = repo_root()
    require_gh()

    ensure_upstream(root)
    disable_push(root)

    origin = remote_url("origin", root)
    if origin:
        print(f"[INFO] origin (your fork, push OK): {origin}")
    else:
        print("[WARN] no 'origin' remote -- the fork you push to is unknown", file=sys.stderr)

    # Verify rather than assert: the checks below read back what the steps above
    # claim to have done, so a step that silently no-ops cannot pass.
    print()
    print("-- verifying")
    failures = 0
    push_url = remote_url("upstream", root, push=True) or ""
    if push_url.startswith("DISABLED"):
        print("  [OK]   push to upstream is blocked")
    else:
        print("  [FAIL] upstream push URL is NOT disabled")
        failures += 1
    if remote_url("upstream", root):
        print("  [OK]   upstream is present to fetch from")
    else:
        print("  [FAIL] upstream remote is missing")
        failures += 1

    print()
    print("  Reminder: the clean upstream diff comes from branching, not hiding.")
    print("  Cut every contribution branch fresh off upstream/main and move only")
    print("  code onto it.")
    print()
    if failures:
        print(f"[FAIL] setup incomplete -- {failures} problem(s) to fix before contributing")
        return EXIT_ANSWER_IS_NO
    print("[OK]   clone topology is set up")
    return EXIT_OK


if __name__ == "__main__":
    raise SystemExit(main(sys.argv[1:]))
