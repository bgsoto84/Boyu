---
name: kaichi-template-navigator
description: 'Chooses, creates, edits or audits kaichi card templates in .kaichi/templates/ — the shapes every card is validated against. Use for template work, never for card or document content. Keywords: card template, .kaichi/templates, which template, new template, template variant, edit the template, lint templates, audit templates, bug template, feature template, spike.'
---

# Kaichi Template Navigator

Use this to **choose**, **create**, **edit**, or **audit** the card templates that live in
`kaichi/templates/` (committed source) and deploy to `.kaichi/templates/` (what the validator
reads). kaichi normally serves this guidance through MCP *prompts* (`create_template`,
`edit_template`, `whats_the_right_template`), but Claude Code can't invoke MCP prompts — so the
authoritative guidance is reproduced here and in `references/template-design.md`.

**A template makes cards; it is not a card you fill out.** You are writing the *instructions* for
the cards a template will produce — not filling something in yourself. kaichi validates a card
against its template at creation and at completion; a card that doesn't conform is held as a
`draft` until corrected. That validation contract is the whole reason templates exist, so design
every template around it.

**Scope.** This is an admin/maintainer skill for working ON the kaichi repo. It shapes
*templates*, not the roadmap/PRD/ADR/card *content* that flows through them — those have their own
`kaichi-*` skills. If the request is "fill in this bug card" or "write the feature spec," this is
the wrong tool.

## The validation contract (design around this)

Templates guide workflows and enforce process through validation. The one deterministic lever is
**`(optional)`**:

- **Everything is required by default** — every `##` section heading, every checkbox, and every
  table column. (Subheadings below `##` aren't name-checked, but their checkboxes and columns still
  count.)
- **`(optional)` relaxes exactly one element.** On a section heading it cascades (the checkboxes and
  tables nested beneath it become optional too). On a single checkbox or column it relaxes just that
  item.
- **An optional section a card *does* include becomes hard-required** — once chosen at creation, its
  checkboxes must be ticked, because `complete_card` auto-blocks on any unticked box.

Headings match with placeholders stripped (`## Bug [Issue Title]` matches `## Bug about login`);
checkboxes are counted for the gate (a card needs at least as many as the template requires) and
fuzzy-matched on lead text for fix messages; tables require their column-header set. The full,
grounded mechanics are in **`references/template-design.md` → "How validation actually reads your
template."** Read that before you make non-obvious structural choices.

## Workflow 1 — Choose the right template

1. State the task in a sentence (e.g. "TDD bug fix in the pipeline," "research spike on RAG").
2. Run `list_templates()` — it returns the 9 canonical types and a flat list of every available
   template, each with its description and parsed sections.
3. Match the task to the closest template (the tips below cover the common judgment calls).

**Tips:**
- `spike-idea` for quick captures to flesh out later.
- `feature-sprint` or `spike-design-sprint` to *set up* a sprint, not to do the work.
- `spike-planning` when triaging multiple issues at once.
- When torn between variants, start from the base (`bug`, `feature`, `spike`).

## Workflow 2 — Create a template

You are an expert template generator producing a complete, prescriptive Markdown template,
assembled **only** from the Official Pattern Library in `references/template-design.md`.

**It must be a variant.** Canonical bases (`feature.md`, `bug.md`, …) are the immutable starting
points and can't be created/edited through this skill — always make `{canonical-type}-{variant}.md`.

- **9 canonical types** (source of truth: `kaichi/types.py`): `bug`, `chore`, `content`,
  `documentation`, `feature`, `feedback`, `refactor`, `spike`, `test`.
- **Variant** = a descriptive suffix: `bug-production.md`, `feature-api.md`,
  `spike-technical-design.md`. Hyphens, not underscores.
- **Save path (this repo):** write the committed source at
  `kaichi/templates/{type}-{variant}.md`, then deploy a copy to `.kaichi/templates/{type}-{variant}.md`
  — the deployed copy is the one validation actually reads. `.kaichi/templates/` is soft-protected
  (a direct write emits an advisory but is allowed). In a *client* repo only `.kaichi/templates/`
  exists, so write there directly.

**Assembly recipe:**

1. **Understand the goal** from the user's request (bug fix, feature, research spike, audit, …).
2. **Design for tracking, not authoring.** The template tracks the *progress* of a workflow and
   enforces process. It is **not** the artifact itself — e.g. a bug template is not *for* writing
   an ADR; a new ADR is an *outcome* the template ensures gets done.
3. **Select patterns** from the library that model that workflow. Use any pattern as many times as
   needed; you needn't use all of them. Patterns 4 and 9 are engineering-specific — use them for
   engineering types, not for `content`/`feedback`.
4. **Customize placeholders** (`[Section Title]`, `[Artifact 1]`, …) to the specific request.
5. **Open with a YAML schema block** (between `---` markers) describing the template:
   ```yaml
   ---
   # Template Schema Overview
   description: A template for tracking [e.g., investigating and fixing a known bug].
   use_case: [e.g., "Use this for TDD-based bug fixes."]
   patterns_used:
     - section: "[Section name]"
       pattern: "[Pattern ID, e.g., Pattern 1: Section Header]"
   ---
   ```
6. **Follow the frontmatter** with the title (`# [Template Title]`) and two one-line orientation
   notes: **When to use this template** and **When NOT to use this template.**
7. **No emojis.**
8. **End with the mandatory footer** (below).

To skip the boilerplate, run `scripts/new_variant.py` to stamp a valid skeleton (frontmatter,
orientation notes, footer) with placeholders for the patterns you'll paste from the reference.

### Mandatory footer

Every template ends with this validation note (shipped templates use the `### Note on validation`
H3 block; the `=== MANDATORY CARD FOOTER ===` delimiter is an accepted but rarely-used variant):

```markdown
### Note on validation

This card follows a structured template. Keep its sections, checkboxes, and tables and fill them in rather than removing them — kaichi validates card structure when the card is created and when it is completed, and a non-conforming card is held as a draft until it is corrected.
```

## Workflow 3 — Edit a template

Read the template's full current content first, then apply the requested change while keeping the
template sound:

- Preserve **all** validation semantics and proper structure (`##` for sections, `###`+ for
  subsections).
- Keep `(optional)` markers where they belong; keep any schema/frontmatter block.
- Apply the patterns and avoid the anti-patterns in `references/template-design.md`.
- If the edit would hurt quality (e.g. adds a conditional checkbox that a table should handle),
  say so and propose the better alternative rather than silently degrading the template.

Output the **complete** edited template, ready to save back to its file. Only canonical *variants*
are editable — not the bases.

## Workflow 4 — Audit / lint templates

Run `scripts/lint_template.py` over one template or the whole set to catch structural problems and
preview the exact "required surface" a template will force onto its cards. It reuses kaichi's real
validator (`kaichi/template_validation.py`), so its required-surface report is authoritative:

```bash
# one file (point it at your new draft, or any existing template):
python3 .claude/skills/kaichi-template-navigator/scripts/lint_template.py kaichi/templates/feature.md
# audit the whole deployed set (.kaichi/templates/):
python3 .claude/skills/kaichi-template-navigator/scripts/lint_template.py
```

Note: the linter reports genuine kaichi rule violations — a missing validation footer, a
non-canonical filename prefix, frontmatter that isn't a bare `---` block, an emoji — not false
positives. Fix them at the source in `kaichi/templates/`; the deployed `.kaichi/templates/` copy is
regenerated from there.

## Validate before you call it done

1. **Offline (fast, no side effects):** run `scripts/lint_template.py` on the file. Fix any ERROR;
   sanity-check the printed required surface against what you actually want cards to contain.
2. **Live round-trip (final confidence):** there is no standalone validator CLI — round-trip a card.
   `create_card("probe", template="{type}-{variant}")` validates immediately and creates a
   non-conforming card as `draft`; `get_validation_fixes(card_id)` then lists the exact misses. Fix
   the template, redeploy to `.kaichi/templates/`, and `move_to_todo(card_id)` to re-validate.
   (Archive the probe card when done.)

## Pattern library and full design rules

`references/template-design.md` is the shared design reference — read it whenever you create or
edit a template. It contains:

- **Validation rules** + the grounded "how validation reads your template" mechanics.
- **The Official Pattern Library, Patterns 1–9.** Numbering is intentionally non-contiguous:
  Patterns **4** and **9** are the engineering-specific patterns (TDD process workflow, phased
  task checklist) and live in the Engineering Supplement; the universal patterns are 1, 2, 3, 5,
  6, 7, 8. Cross-references ("nest Pattern 8 inside Pattern 5," "Pattern 7 replaces Pattern 3")
  rely on these stable numbers.
- **Anti-patterns** and **checkbox / table guidance** (use tables for conditional items; keep
  checkboxes mandatory and unconditional).

## Worked examples (real shipped templates)

Open these rather than inventing structure — they are the real, in-repo templates:

- `kaichi/templates/feature.md` — the fullest multi-pattern example (Patterns 1, 2, 4, 5, 6, 9).
- `kaichi/templates/bug.md` — TDD bug workflow (Patterns 1, 2, 3, 4, 5).
- `kaichi/templates/spike.md` — research spike with the synthesis/recommendation block (Pattern 8)
  nested in the closeout (Pattern 5); also uses Patterns 1, 2, 3, 6.
- `kaichi/templates/spike-requirements.md` — uses the research-log Pattern 7 (Patterns 1, 2, 3, 5, 7).
- `kaichi/templates/content-article.md` — a non-engineering (`content`) template that deliberately
  omits the engineering Patterns 4/9 (uses Patterns 1, 2, 3, 5, 6, 7).
- `kaichi/templates/example.md` — kaichi's own authoring guide (also via
  `generate_template_example()`).
