#!/usr/bin/env python3
"""Stamp out a new kaichi template-variant skeleton.

Generates the deterministic, error-prone boilerplate — the YAML schema block, the title,
the When/When-NOT orientation notes, the patterns_used frontmatter, and the mandatory
validation footer — so you only have to paste in the pattern *bodies* from
`references/template-design.md`. It deliberately does NOT inline pattern bodies: the
reference is the single source of truth for those, and copying them here would let them
drift.

Usage:
    python3 .claude/skills/kaichi-template-navigator/scripts/new_variant.py \
        --type bug --variant production \
        --patterns 1,2,4,5 \
        --description "investigating and fixing a production incident" \
        --use-case "Use this for TDD-driven fixes to live production bugs." \
        [--dir kaichi/templates] [--force]

Then: paste each pattern body from references/template-design.md, fill placeholders,
run lint_template.py, deploy the file to .kaichi/templates/, and round-trip a card.
"""

from __future__ import annotations

import argparse
import sys
from pathlib import Path

# Pattern *titles* only (metadata for the frontmatter / TODO markers) — NOT the bodies.
PATTERN_TITLES = {
    1: "Pattern 1: Section Header (Overview & Context)",
    2: "Pattern 2: Structured Review (Doc Review)",
    3: "Pattern 3: Iterative Log (Troubleshooting)",
    4: "Pattern 4: Process Workflow (TDD) [engineering]",
    5: "Pattern 5: Closeout & Follow-up",
    6: "Pattern 6: Brainstorming Block",
    7: "Pattern 7: Research Log (Annotated Bibliography)",
    8: "Pattern 8: Synthesis & Recommendation Block (nest inside Pattern 5)",
    9: "Pattern 9: Phased Task Checklist [engineering]",
}


# Import the canonical types from kaichi so this never drifts from the source of truth.
def _find_repo_root(start: Path) -> Path:
    for parent in [start, *start.parents]:
        if (parent / "kaichi" / "types.py").is_file():
            return parent
    raise SystemExit(
        "ERROR: could not locate the kaichi package (kaichi/types.py) by walking up "
        "from this script. Run it from inside the kaichi repo."
    )


sys.path.insert(0, str(_find_repo_root(Path(__file__).resolve())))
from kaichi.types import CANONICAL_TYPES  # noqa: E402

FOOTER = """### Note on validation

This card follows a structured template. Keep its sections, checkboxes, and tables and fill
them in rather than removing them — kaichi validates card structure when the card is created
and when it is completed, and a non-conforming card is held as a draft until it is corrected.
"""


def build(
    card_type: str, variant: str, patterns: list[int], description: str, use_case: str
) -> str:
    title = f"{card_type.title()} {variant.replace('-', ' ').title()} Template"
    lines: list[str] = []
    lines.append("---")
    lines.append("# Template Schema Overview")
    lines.append("# This block describes the purpose of this template and the patterns it uses.")
    lines.append(f"description: A template for tracking the process of {description}.")
    lines.append(f"use_case: {use_case}")
    lines.append("patterns_used:")
    for p in patterns:
        lines.append(f'  - section: "[Section name for {PATTERN_TITLES[p]}]"')
        lines.append(f'    pattern: "{PATTERN_TITLES[p]}"')
    lines.append("---")
    lines.append("")
    lines.append(f"# {title}")
    lines.append("")
    lines.append(
        (
            "**When to use this template:** [One or two sentences — when this variant is"
            " the right"
            " fit.]"
        )
    )
    lines.append("")
    lines.append(
        "**When NOT to use this template:** [One or two sentences — when to reach\n"
        "for a different template.]"
    )
    lines.append("")
    for p in patterns:
        lines.append(
            f"<!-- TODO: paste the body of {PATTERN_TITLES[p]} from "
            "references/template-design.md, then customize its placeholders. -->"
        )
        lines.append("")
    lines.append(FOOTER)
    return "\n".join(lines).rstrip() + "\n"


def main(argv: list[str]) -> int:
    ap = argparse.ArgumentParser(description="Stamp a new kaichi template-variant skeleton.")
    ap.add_argument("--type", required=True, help="canonical type, e.g. bug")
    ap.add_argument("--variant", required=True, help="variant suffix, e.g. production")
    ap.add_argument(
        "--patterns",
        default="1,5",
        help="comma-separated pattern numbers from the library (default: 1,5)",
    )
    ap.add_argument("--description", default="[what this template tracks]")
    ap.add_argument("--use-case", default="[when to use this template]")
    ap.add_argument(
        "--dir", default="kaichi/templates", help="output dir (default: kaichi/templates)"
    )
    ap.add_argument("--force", action="store_true", help="overwrite if the file exists")
    args = ap.parse_args(argv)

    card_type = args.type.lower().strip()
    variant = args.variant.lower().strip().replace("_", "-")
    if card_type not in CANONICAL_TYPES:
        ap.error(f"--type '{card_type}' is not canonical ({', '.join(sorted(CANONICAL_TYPES))}).")
    if not variant:
        ap.error("--variant must be non-empty (canonical bases cannot be created via this skill).")
    try:
        patterns = [int(x) for x in args.patterns.split(",") if x.strip()]
    except ValueError:
        ap.error("--patterns must be comma-separated integers, e.g. 1,2,5")
    bad = [p for p in patterns if p not in PATTERN_TITLES]
    if bad:
        ap.error(f"unknown pattern number(s) {bad}; valid: {sorted(PATTERN_TITLES)}")

    out = Path(args.dir) / f"{card_type}-{variant}.md"
    if out.exists() and not args.force:
        print(f"Refusing to overwrite existing {out} (pass --force).", file=sys.stderr)
        return 1
    out.parent.mkdir(parents=True, exist_ok=True)
    out.write_text(
        build(card_type, variant, patterns, args.description, args.use_case), encoding="utf-8"
    )

    print(f"Wrote skeleton: {out}")
    print("Next steps:")
    print("  1. Paste each pattern body from references/template-design.md and fill placeholders.")
    print(
        "  2. Lint it:   python3 "
        f".claude/skills/kaichi-template-navigator/scripts/lint_template.py {out}"
    )
    print(
        f"  3. Deploy it: copy to .kaichi/templates/{card_type}-{variant}.md "
        "(what validation reads)."
    )
    print(
        f"  4. Round-trip: create_card('probe', template='{card_type}-{variant}') "
        "-> move_to_todo() -> get_validation_fixes()."
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main(sys.argv[1:]))
