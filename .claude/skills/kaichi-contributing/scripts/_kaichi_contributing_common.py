"""Shared plumbing for the kaichi-contributing scripts.

This module is **not** a general-purpose entry point and has no ``main``. The
kaichi-contributing skill drives the ``kaichi-contributing-*.py`` scripts that
sit beside this file; this module holds only the parts more than one of them
needs -- the ``gh`` preflight, the git-remote reads, the window arithmetic and
the per-target state layout -- so that a fix lands once instead of three times.

Reads:  ``git remote`` URLs for the repository the caller is standing in, and
        ``.kaichi/contrib/<target>/`` beneath the workspace root.
Writes: nothing by itself; it creates ``.kaichi/contrib/<target>/`` only when a
        caller asks for the directory with ``create=True``.

Deployed by kaichi and regenerated on update, so a local edit here is lost on
the next update -- change the copy in the kaichi source tree instead.
"""

from __future__ import annotations

import json
import os
import re
import shutil
import subprocess
import sys
from collections.abc import Iterable, Sequence
from datetime import datetime, timedelta, timezone
from pathlib import Path
from typing import Any, NoReturn

# Two distinct failure meanings, kept apart on purpose. 1 means "it ran and the
# answer is no"; 2 means "it could not run at all". A caller that collapses them
# reads a broken environment as a clean verdict, which is the one wrong answer
# these scripts exist to avoid.
EXIT_OK = 0
EXIT_ANSWER_IS_NO = 1
EXIT_CANNOT_RUN = 2

# The state tree these scripts share, one directory per upstream target.
CONTRIB_RELATIVE = Path(".kaichi") / "contrib"

# The five scripts the skill deploys. Named here once so the selftest and any
# future sibling agree on the roster rather than each keeping its own copy.
SKILL_SCRIPTS: tuple[str, ...] = (
    "kaichi-contributing-measure.py",
    "kaichi-contributing-preflight.py",
    "kaichi-contributing-sweep.py",
    "kaichi-contributing-fork-setup.py",
    "kaichi-contributing-selftest.py",
)


def die(*lines: str, code: int = EXIT_CANNOT_RUN) -> NoReturn:
    """Print an actionable message to stderr and exit.

    Every caller of this passes a message naming the next action, never just
    the symptom: a script that stops without saying what to do sends the reader
    back into the source to find out.
    """
    for line in lines:
        print(line, file=sys.stderr)
    raise SystemExit(code)


def run(cmd: Sequence[str], *, cwd: Path | None = None) -> subprocess.CompletedProcess[str]:
    """Run a command, capturing both streams. Never raises.

    A missing binary comes back as a failed result rather than an exception:
    every caller already handles "it ran and said no", and a traceback out of
    one of these scripts tells the reader nothing they can act on. The message
    names the tool so the caller's own error can repeat it.
    """
    try:
        return subprocess.run(  # noqa: S603 - fixed argv, no shell
            list(cmd),
            cwd=str(cwd) if cwd is not None else None,
            capture_output=True,
            text=True,
            check=False,
        )
    except (FileNotFoundError, NotADirectoryError):
        return subprocess.CompletedProcess(
            list(cmd), returncode=127, stdout="", stderr=f"{cmd[0]} is not on PATH"
        )


# --------------------------------------------------------------------------
# Where things live
# --------------------------------------------------------------------------


def repo_root(start: Path | None = None) -> Path:
    """The working-tree root of the repository the caller is standing in.

    Resolved from the git common directory rather than the current toplevel, so
    a caller inside a linked worktree still gets the repository the remotes and
    the state belong to.
    """
    here = start or Path.cwd()
    proc = run(["git", "-C", str(here), "rev-parse", "--path-format=absolute", "--git-common-dir"])
    if proc.returncode != 0 or not proc.stdout.strip():
        # The reason is carried through rather than assumed: "not a git
        # repository" is the wrong next action when the real problem is that
        # git itself is missing, and the reader has no way to tell them apart
        # from the message alone.
        detail = proc.stderr.strip() or "git said nothing"
        die(
            f"cannot resolve a git repository at {here}: {detail}",
            "Run this from inside your fork's clone, with git installed.",
        )
    return Path(proc.stdout.strip()).parent


def workspace_root(start: Path | None = None) -> Path:
    """The directory the ``.kaichi/`` state tree hangs off.

    Anchored on the caller's working directory and walked upwards -- never on
    this file's own location. A deployed script lives in the skill directory,
    which is not where an adopter's state lives, and under a packaged binary a
    script's file path can point into a temporary extraction directory that is
    deleted on exit, so a write resolved that way silently evaporates.

    ``KAICHI_WORKSPACE`` wins if set, matching the resolution an adopter's
    other tooling already follows. Otherwise the walk **stops at the repository
    root**: a fork clone's contribution state belongs to that clone, and an
    unbounded walk would silently adopt an unrelated ancestor's board if the
    clone happened to sit inside one. Inside a normal workspace -- where the
    marker is at the repository root -- the two answers are identical.
    """
    override = os.environ.get("KAICHI_WORKSPACE", "").strip()
    if override:
        return Path(override).resolve()

    here = (start or Path.cwd()).resolve()
    ceiling = repo_root(here)
    candidate = here
    while True:
        if (candidate / ".kaichi").is_dir():
            return candidate
        if candidate == ceiling or candidate == candidate.parent:
            return ceiling
        candidate = candidate.parent


_SLUG_UNSAFE = re.compile(r"[^a-z0-9._-]")


def slugify(part: str) -> str:
    """Lowercase, and map anything outside ``[a-z0-9._-]`` to a hyphen."""
    return _SLUG_UNSAFE.sub("-", part.strip().lower())


def target_slug(owner: str, repo: str) -> str:
    """Directory name for one upstream target.

    The join is a **double** underscore because the obvious single hyphen
    collides: ``foo/bar-baz`` and ``foo-bar/baz`` would both flatten to
    ``foo-bar-baz`` and share one state directory.
    """
    return f"{slugify(owner)}__{slugify(repo)}"


def target_slug_from_full_name(full_name: str) -> str:
    """``owner/repo`` -> the state directory name for that target."""
    owner, _, repo = full_name.partition("/")
    return target_slug(owner, repo)


def contrib_root(workspace: Path | None = None) -> Path:
    """``<workspace>/.kaichi/contrib`` -- the parent of every per-target dir."""
    return (workspace or workspace_root()) / CONTRIB_RELATIVE


def contrib_dir(slug: str, workspace: Path | None = None, *, create: bool = False) -> Path:
    """The per-target state directory for ``slug``."""
    path = contrib_root(workspace) / slug
    if create:
        path.mkdir(parents=True, exist_ok=True)
    return path


# --------------------------------------------------------------------------
# git remotes and identity
# --------------------------------------------------------------------------


def remote_url(name: str, root: Path, *, push: bool = False) -> str | None:
    """The URL of remote ``name``, or ``None`` when the remote is absent."""
    cmd = ["git", "-C", str(root), "remote", "get-url"]
    if push:
        cmd.append("--push")
    cmd.append(name)
    proc = run(cmd)
    if proc.returncode != 0:
        return None
    url = proc.stdout.strip()
    return url or None


_HOST_PREFIX = re.compile(r"^.*github\.com[:/]", re.IGNORECASE)


def github_full_name(url: str | None) -> str | None:
    """``owner/repo`` from a GitHub remote URL, or ``None`` if it is not one."""
    if not url:
        return None
    trimmed = _HOST_PREFIX.sub("", url.strip())
    if trimmed == url.strip():  # no github.com host -- not a GitHub remote
        return None
    trimmed = trimmed.removesuffix(".git").strip("/")
    parts = [p for p in trimmed.split("/") if p]
    if len(parts) < 2:
        return None
    return f"{parts[0]}/{parts[1]}"


def github_owner(url: str | None) -> str | None:
    """The account half of a GitHub remote URL.

    Identity is derived, never hardcoded. A hardcoded account is a silent
    wrong-answer bug: run by anyone else the sweep enumerates someone else's
    threads, finds none of yours, and prints its summary as if all were well.
    """
    full = github_full_name(url)
    return full.split("/")[0] if full else None


# --------------------------------------------------------------------------
# gh
# --------------------------------------------------------------------------


def require_gh() -> None:
    """Stop with exit 2 unless ``gh`` is installed and authenticated.

    Preflighted rather than discovered mid-run: without it the forge reads come
    back empty and every one of these scripts would report "nothing found",
    which reads exactly like a clean result.
    """
    if shutil.which("gh") is None:
        die(
            "gh is not on PATH -- these scripts read the forge through the GitHub CLI.",
            "Install it from https://cli.github.com/ , then run: gh auth login",
        )
    proc = run(["gh", "auth", "status"])
    if proc.returncode != 0:
        die(
            "gh is installed but not authenticated -- forge reads would come back empty.",
            "Authenticate and re-run: gh auth login",
        )


def gh_json(args: Sequence[str]) -> Any | None:
    """Run ``gh <args>`` and parse its stdout as JSON.

    Returns ``None`` when the call fails or the output is not JSON. Callers
    decide what an absent answer means; this helper never invents one.
    """
    proc = run(["gh", *args])
    if proc.returncode != 0:
        return None
    out = proc.stdout.strip()
    if not out:
        return None
    try:
        return json.loads(out)
    except json.JSONDecodeError:
        return None


def gh_api_pages(path: str, *, per_page: int = 100, max_pages: int = 20) -> list[Any]:
    """Read a paginated GitHub REST list endpoint into one list.

    Paging is done here rather than through the CLI's own paginator because the
    paginator concatenates one JSON document per page, which is not a JSON
    document. The page cap is stated rather than unbounded: a thread with more
    than ``per_page * max_pages`` comments is a signal about the thread, not a
    reason to keep reading forever.
    """
    joiner = "&" if "?" in path else "?"
    collected: list[Any] = []
    for page in range(1, max_pages + 1):
        data = gh_json(["api", f"{path}{joiner}per_page={per_page}&page={page}"])
        if not isinstance(data, list) or not data:
            break
        collected.extend(data)
        if len(data) < per_page:
            break
    return collected


# --------------------------------------------------------------------------
# time
# --------------------------------------------------------------------------

_WINDOW = re.compile(r"^(\d+)\s*([mhdw])$", re.IGNORECASE)
_UNITS = {"m": "minutes", "h": "hours", "d": "days", "w": "weeks"}

EPOCH_ISO = "1970-01-01T00:00:00Z"


def now_utc() -> datetime:
    return datetime.now(timezone.utc)


def iso_utc(moment: datetime) -> str:
    """The ``Z``-suffixed UTC form the GitHub API expects."""
    return moment.astimezone(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")


def parse_window(spec: str) -> timedelta:
    """``30m`` / ``24h`` / ``7d`` / ``2w`` -> a duration.

    Computed here rather than shelled out to ``date``, whose relative-date form
    is a GNU extension that is simply absent on macOS and the BSDs.
    """
    match = _WINDOW.match(spec.strip())
    if not match:
        raise ValueError(f"unrecognised window {spec!r} -- use a form like 24h, 7d, 30m or 2w")
    amount, unit = int(match.group(1)), match.group(2).lower()
    return timedelta(**{_UNITS[unit]: amount})


# --------------------------------------------------------------------------
# maintainer roster
# --------------------------------------------------------------------------


def read_maintainers(state_dir: Path, env_value: str | None = None) -> list[str]:
    """The maintainer logins to flag, from the environment or the roster file.

    The roster is data, not code: the measurement script regenerates it into the
    per-target state directory, so it cannot drift from the measured baseline.
    """
    if env_value and env_value.strip():
        return sorted({w for w in env_value.split() if w})
    roster = state_dir / "MAINTAINERS.txt"
    if not roster.is_file():
        return []
    logins: set[str] = set()
    for raw in roster.read_text(encoding="utf-8").splitlines():
        line = raw.strip()
        if line and not line.startswith("#"):
            logins.add(line.split()[0])
    return sorted(logins)


def one_line(text: str | None, limit: int = 220) -> str:
    """Collapse a forge body to a single truncated line for terminal output."""
    if not text:
        return ""
    flattened = " ".join(text.split())
    return flattened[:limit]


def unique_ints(values: Iterable[Any]) -> list[int]:
    """Sorted, de-duplicated integers from a loosely-typed forge payload."""
    out: set[int] = set()
    for value in values:
        if isinstance(value, bool):
            continue
        if isinstance(value, int):
            out.add(value)
        elif isinstance(value, str) and value.isdigit():
            out.add(int(value))
    return sorted(out)
