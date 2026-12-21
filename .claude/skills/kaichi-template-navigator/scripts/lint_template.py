#!/usr/bin/env python3
"""Lint / audit kaichi card templates.

Two jobs, both grounded in kaichi's *real* validator (`kaichi/template_validation.py`)
so the output is authoritative, never a re-implementation:

1. Structural lint   — naming, frontmatter, mandatory footer, emojis, bare code fences.
2. Required surface  — exactly what kaichi will force onto every card made from this
                       template (headings, checkbox count, table columns, each required
                       checkbox + its section), plus a self-consistency check.

Usage (run via the repo venv so the kaichi package is importable):

    python3 .claude/skills/kaichi-template-navigator/scripts/lint_template.py [PATH ...]

With no PATH it audits every *.md in .kaichi/templates/ (excluding README.md / example.md).
Exit code is non-zero if any ERROR is found.
"""

from __future__ import annotations

import re
import sys
from pathlib import Path


def _find_repo_root(start: Path) -> Path:
    """Walk up from `start` until we find the repo's kaichi/template_validation.py."""
    for parent in [start, *start.parents]:
        if (parent / "kaichi" / "template_validation.py").is_file():
            return parent
    raise SystemExit(
        "ERROR: could not locate the kaichi package (kaichi/template_validation.py) "
        "by walking up from this script. Run it from inside the kaichi repo."
    )


REPO_ROOT = _find_repo_root(Path(__file__).resolve())
sys.path.insert(0, str(REPO_ROOT))

from kaichi.template_validation import (  # noqa: E402
    extract_required_checkbox_count,
    extract_required_checkboxes_detailed,
    extract_required_headings,
    extract_required_table_columns,
    validate_template_usage,
)
from kaichi.types import CANONICAL_TYPES  # noqa: E402

# Emoji-ish unicode blocks (NOT em-dash / en-dash / typographic punctuation, which are fine).
_EMOJI = re.compile(
    "[\U0001f300-\U0001faff\U00002600-\U000027bf\U0001f000-\U0001f0ff\U00002b00-\U00002bff]"
)

# Engineering canonical types inherit the engineering anti-patterns (no emoji, etc.).
# content/feedback are non-engineering and are exempt from those rules.
ENGINEERING_TYPES = {"feature", "bug", "refactor", "test", "chore", "spike", "documentation"}


class Report:
    def __init__(self) -> None:
        self.errors = 0
        self.warnings = 0

    def error(self, msg: str) -> None:
        self.errors += 1
        print(f"  [ERROR] {msg}")

    def warn(self, msg: str) -> None:
        self.warnings += 1
        print(f"  [WARN]  {msg}")

    def info(self, msg: str) -> None:
        print(f"  [INFO]  {msg}")


def _check_naming(path: Path, r: Report) -> None:
    stem = path.stem
    prefix = stem.split("-", 1)[0]
    if prefix not in CANONICAL_TYPES:
        r.error(
            f"filename prefix '{prefix}' is not a canonical type "
            f"({', '.join(sorted(CANONICAL_TYPES))})."
        )
        return
    if "-" not in stem:
        r.info(
            f"'{stem}' is a canonical BASE template — bases are immutable and cannot be "
            "created/edited through this skill; make a '{type}-{variant}' instead."
        )
    elif not stem.split("-", 1)[1].strip():
        r.error(f"'{stem}' has an empty variant name; use '{prefix}-<variant>'.")
    if "_" in stem:
        r.warn(f"'{stem}' uses an underscore; template names use hyphens.")


def _check_structure(text: str, card_type: str, r: Report) -> None:
    first = next((ln for ln in text.splitlines() if ln.strip()), "")
    if first.strip() != "---":
        r.error("missing YAML frontmatter schema block (file should open with '---').")

    if "Note on validation" not in text and "=== MANDATORY CARD FOOTER ===" not in text:
        r.error("missing the mandatory validation footer ('### Note on validation' block).")

    # The no-emoji rule is an *engineering* anti-pattern; content/feedback templates may
    # legitimately contain emoji (e.g. as data about a channel convention).
    if card_type in ENGINEERING_TYPES and _EMOJI.search(text):
        r.warn(
            "contains emoji — engineering templates should be emoji-free (engineering convention)."
        )

    # Bare code fences (no language hint) — an anti-pattern. Toggle fence state.
    in_fence = False
    for i, line in enumerate(text.splitlines(), 1):
        m = re.match(r"^\s*(`{3,})(.*)$", line)
        if not m:
            continue
        if not in_fence:
            in_fence = True
            if not m.group(2).strip():
                r.warn(
                    f"line {i}: code fence opened without a language hint (use ```markdown etc.)."
                )
        else:
            in_fence = False


def _print_required_surface(text: str, r: Report) -> None:
    headings = extract_required_headings(text)
    cb_count = extract_required_checkbox_count(text)
    columns = extract_required_table_columns(text)
    detailed = extract_required_checkboxes_detailed(text)

    print("  Required surface (what every card made from this template must contain):")
    print(f"    - required headings ({len(headings)}): {headings or '—'}")
    print(f"    - required checkboxes (count): {cb_count}")
    print(f"    - required table column-sets ({len(columns)}): {columns or '—'}")
    if detailed:
        print(f"    - required checkboxes by section ({len(detailed)}):")
        for cb in detailed:
            print(f"        [{cb.section}] {cb.text}")

    # Self-consistency: a template validated against itself must pass. If it doesn't,
    # the validator extracted a required element it then can't re-match — a malformed template.
    result = validate_template_usage(text, text)
    if not result.valid:
        r.error(
            "template is not self-consistent (validator can't match its own required elements):"
        )
        if result.missing_sections:
            r.error(f"  unmatched headings: {result.missing_sections}")
        if result.missing_checkboxes:
            r.error(f"  checkbox count short by: {result.missing_checkboxes}")
        if result.missing_tables:
            r.error(f"  unmatched table column-sets: {result.missing_tables}")


def lint_file(path: Path, r: Report) -> None:
    print(f"\n=== {path} ===")
    if not path.is_file():
        r.error("file not found.")
        return
    if path.name in {"README.md", "example.md"}:
        r.info("not a card template (README / authoring guide) — skipped.")
        return
    text = path.read_text(encoding="utf-8")
    card_type = path.stem.split("-", 1)[0]
    _check_naming(path, r)
    _check_structure(text, card_type, r)
    _print_required_surface(text, r)


def _default_targets() -> list[Path]:
    deployed = REPO_ROOT / ".kaichi" / "templates"
    if not deployed.is_dir():
        raise SystemExit(f"No paths given and {deployed} does not exist.")
    return [p for p in sorted(deployed.glob("*.md")) if p.name not in {"README.md", "example.md"}]


def main(argv: list[str]) -> int:
    targets = [Path(a) for a in argv] if argv else _default_targets()
    r = Report()
    for path in targets:
        lint_file(path, r)
    print(f"\nDone: {len(targets)} template(s), {r.errors} error(s), {r.warnings} warning(s).")
    return 1 if r.errors else 0


if __name__ == "__main__":
    raise SystemExit(main(sys.argv[1:]))
