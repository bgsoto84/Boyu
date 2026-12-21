#!/usr/bin/env python3
"""Check that this machine can actually run the contributing method.

Driven by the kaichi-contributing skill; not a general-purpose entry point.
Run it on a fresh clone, before you start, and after ``kaichi update``.

It verifies the ENVIRONMENT, not the method's prose and not its rules: that the
five sibling scripts are present and loadable, that ``gh`` is installed and
authenticated, that the fork topology resolves with the upstream push URL
disabled, and that the per-target state directory exists. It makes no claim
about anything it did not execute, and it verifies no kaichi tool -- the method
is skill-driven end to end and adds nothing to the tool surface.

Reads:  the sibling scripts beside this file, ``gh``, the clone's git remotes,
        and ``.kaichi/contrib/``.
Writes: nothing.

Exit 0 = every check passed. 1 = it ran and something is wrong.
2 = it could not run at all (no repository, no ``gh``).

Deployed by kaichi and regenerated on update, so a local edit here is lost on
the next update -- change the copy in the kaichi source tree instead.
"""

from __future__ import annotations

import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))

from _kaichi_contributing_common import (  # noqa: E402
    EXIT_ANSWER_IS_NO,
    EXIT_OK,
    SKILL_SCRIPTS,
    contrib_dir,
    contrib_root,
    github_full_name,
    remote_url,
    repo_root,
    require_gh,
    run,
    target_slug_from_full_name,
    workspace_root,
)


class Report:
    """A running tally. A check that cannot run is a failure, never a pass."""

    def __init__(self) -> None:
        self.passed = 0
        self.failed = 0

    def group(self, title: str) -> None:
        print()
        print(f"-- {title}")

    def ok(self, message: str) -> None:
        self.passed += 1
        print(f"  [OK]   {message}")

    def bad(self, message: str) -> None:
        self.failed += 1
        print(f"  [FAIL] {message}")

    def warn(self, message: str) -> None:
        print(f"  [WARN] {message}")


def check_siblings(report: Report, scripts_dir: Path) -> None:
    report.group("the five skill scripts are present and loadable")
    for name in SKILL_SCRIPTS:
        path = scripts_dir / name
        if not path.is_file():
            report.bad(f"{name} is MISSING from {scripts_dir}")
            continue
        try:
            compile(path.read_text(encoding="utf-8"), str(path), "exec")
        except (SyntaxError, ValueError) as exc:
            report.bad(f"{name} does not load: {exc}")
        else:
            report.ok(f"{name} present and loadable")


def check_topology(report: Report, root: Path) -> str | None:
    """Verify the fork topology. Returns the upstream ``owner/repo`` if it holds."""
    report.group("the fork topology")

    origin = remote_url("origin", root)
    if origin:
        report.ok(f"origin (your fork, push OK): {origin}")
    else:
        report.bad("no 'origin' remote -- the fork you push to is unknown")

    upstream_url = remote_url("upstream", root)
    if not upstream_url:
        report.bad("no 'upstream' remote -- run kaichi-contributing-fork-setup.py to establish it")
        return None
    report.ok(f"upstream remote resolves: {upstream_url}")

    push_url = remote_url("upstream", root, push=True) or ""
    if push_url.startswith("DISABLED"):
        report.ok("upstream push URL is disabled -- 'git push upstream' cannot reach it")
    else:
        report.bad("upstream push URL is NOT disabled -- run kaichi-contributing-fork-setup.py")

    full_name = github_full_name(upstream_url)
    if not full_name:
        report.bad(f"upstream remote is not a GitHub URL this method can read: {upstream_url}")
        return None
    return full_name


def check_state(report: Report, root: Path, upstream: str | None) -> None:
    report.group("the per-target state directory")
    workspace = workspace_root()
    root_dir = contrib_root(workspace)

    if upstream is None:
        # Without an upstream there is no target to name, so report on the tree
        # as a whole rather than staying silent -- a group that can quietly
        # check nothing is worse than no group at all.
        children: list[str] = []
        if root_dir.is_dir():
            children = sorted(p.name for p in root_dir.iterdir() if p.is_dir())
        if children:
            report.warn(f"no upstream to match, but .kaichi/contrib/ holds: {', '.join(children)}")
        else:
            report.bad(
                f"no per-target state at {root_dir} (.kaichi/contrib/<target>/) -- it is "
                "created when the method first measures or checks against a target"
            )
        return

    slug = target_slug_from_full_name(upstream)
    state = contrib_dir(slug, workspace)
    if not state.is_dir():
        report.bad(
            f"no state directory for {upstream} at {state} (.kaichi/contrib/{slug}/) -- run "
            "kaichi-contributing-measure.py to create it"
        )
        return
    report.ok(f"state directory for {upstream}: {state}")

    for name, why in (
        ("baseline.json", "the measurement -- run kaichi-contributing-measure.py"),
        ("LEDGER.md", "the standing record -- written on your first engagement"),
    ):
        if (state / name).is_file():
            report.ok(f"{name} present")
        else:
            report.warn(f"{name} absent: {why}")

    # The sweep mark is a read-side artifact. Tracked, it would dirty the tree
    # on every sweep and land in someone's pull request.
    mark = state / "WATCH.state"
    tracked = run(
        ["git", "-C", str(root), "ls-files", "--error-unmatch", str(mark)],
    )
    if tracked.returncode == 0:
        report.bad(f"{mark} is TRACKED -- every sweep would dirty the tree")
    else:
        report.ok("the sweep mark is not tracked")


def main(argv: list[str] | None = None) -> int:
    if argv:
        print(f"unexpected argument: {argv[0]}", file=sys.stderr)
        print("This script takes no arguments.", file=sys.stderr)
        return 2

    # Preflighted before anything else, and before a single check runs: without
    # gh the forge reads come back empty, and a topology verdict taken on an
    # unusable environment is a wrong answer dressed as a real one.
    require_gh()

    root = repo_root()
    report = Report()

    check_siblings(report, Path(__file__).resolve().parent)
    upstream = check_topology(report, root)
    check_state(report, root, upstream)

    print()
    print("=" * 40)
    print(f"  {report.passed} passed, {report.failed} failed")
    if report.failed == 0:
        print("  [OK]   this clone can run the contributing method")
        return EXIT_OK
    print(f"  [FAIL] {report.failed} thing(s) to fix before contributing")
    return EXIT_ANSWER_IS_NO


if __name__ == "__main__":
    raise SystemExit(main(sys.argv[1:]))
