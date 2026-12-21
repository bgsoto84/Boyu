# Template design reference

The validation rules, pattern library, and checkbox/table guidance for authoring kaichi card templates. The `kaichi-template-navigator` skill points here from its **Creating** and **Editing** sections — read this when you actually build or modify a template.

> **Pattern numbering:** the library runs 1–9. Patterns **4** and **9** are engineering-specific and live in the *Engineering supplement* at the bottom; the universal patterns are 1, 2, 3, 5, 6, 7, 8. Cross-references between patterns (e.g. "nest Pattern 8 inside Pattern 5", "Pattern 7 replaces Pattern 3") use these numbers, so the gaps are intentional — not missing content.

## UNIVERSAL TEMPLATE DESIGN PRACTICES

### Validation Rules

These templates are used to guide workflows, suggest best practices, and enforce specific requirements through validation. Understanding how validation works is key to designing effective templates.

- **Rule 1:** All headings, table headers, and checkboxes are required by default.
- **Rule 2:** Adding `(optional)` to a header makes all headings, table headers, and checkboxes in that section optional. Meaning, you don't have to include them in the card.
- **Rule 3:** If an optional section is included in the card, the checkboxes become hard requirements. If you choose it during creation, you must complete it.
- **Rule 4:** You can add the `(optional)` tag to individual checkboxes or table headers to make them optional even within a required section.

### How validation actually reads your template

Validation is convention-based and deliberately loose — it confirms a card *used* the template; it does not grade prose. Knowing exactly what it checks keeps you from over-constraining the cards this template will produce (the implementation is `kaichi/template_validation.py`):

- **Headings** — the section-presence check matches **only `##` (H2) headings** by name. Rule 1 says "all headings," but in the implementation H3+ subheadings are *not* name-checked (their checkboxes and table columns still count — see below). An `##` heading is required unless its line ends with `(optional)`. Bracketed placeholders are stripped before matching, so a template heading `## Bug [Issue Title]` matches a card heading `## Bug about login` (prefix / suffix / in-order word match on the non-placeholder text). Marking a section `(optional)` **cascades**: the checkboxes and tables nested beneath it become optional too.
- **Checkboxes** — for the pass/fail gate they are *counted*, not matched one-for-one: a card must contain at least as many checkboxes as the template has **required** checkboxes (those not in an optional section and not individually tagged `(optional)`). The "which checkbox is missing" guidance fuzzy-matches the first few words of each checkbox, so distinctive lead text (e.g. `**Unit Test:** …`) yields far better fix messages than a generic `- [ ] Done`.
- **Tables** — a table's **column-header set** is required: the card must reproduce the required column names (extra columns are fine). Columns tagged `(optional)`, and any table inside an optional section, are skipped.

The single deterministic lever is therefore `(optional)`: everything is required by default, and adding `(optional)` to a heading, a checkbox, or a column relaxes exactly that element (and, for a heading, everything nested under it).

### Official Pattern Library
(You must build the template using these patterns)

#### Pattern 1: Section Header (Overview & Context)
**Purpose:** Use this at the top of a card. It sets the context, links to external items, and confirms the most critical prerequisites.

* Anything you put in the header will be required by validation.
* Use square brackets for optional text.

**Bad header example:** # Custom Card Template
A bad header will not be a good placeholder for the card itself. It might make sense in the template, but won't make sense for the specific content of the card being created using this template.

**Good header example:** # Documentation Audit Trail for [Audit Scope]
In this example, the header must be exactly as stated in the final card except for the topic in square brackets.

```markdown
## Overview & reference for [e.g. key fields]

* **[Field 1]:** [e.g., Associated Ticket or Audit Target (e.g., "Q4 Security Tests")]
* **[Field 2]:** [e.g., Component/Service or Key Research Question(s)]
* **[Field 3]:** [e.g., Reported Environment or Definition of Done (e.g., "Recommendation Doc")]

**Required Checks:**
* [ ] **[Field 1]** link/value is included above.
* [ ] **[Field 2]** is identified.
````

**Optional Sections**
In the example below, the header, table, and checkboxes will not be enforced by validation.

```markdown
## IaC Documentation (Optional)
[Use this section if your changes impact infrastructure]

| Document | Changes Required | Description of changes |
|----|----|----|
| [Document Title] | (y/N) | [e.g. Added scripts for initializing thet tunnel] |

- [ ] Makefile reviewed for any necessary changes
- [ ] ADRs reviewed for any contravening decisions

```

#### Pattern 2: Structured Review (e.g., Doc Review)

**Purpose:** Forces a review of specific artifacts (like docs, code, or playbooks) and provides an extensible table to log findings and new action items.

```markdown
### [Section Title, e.g., Documentation Review or Internal Artifact Review]

First, confirm the minimum required documentation has been reviewed for context.

* [ ] `[Artifact 1, e.g., README.md or Internal Wiki]` reviewed.
* [ ] `[Artifact 2, e.g., Playbook(s) or Previous Spike Results]` reviewed.
* [ ] `[Artifact 3, e.g., Docstrings or Existing ADRs]` reviewed.

Use the table below to log findings. Add rows for other document types as needed.

| Document Type | Link / Location | Key Findings / Action Required |
| :--- | :--- | :--- |
| **[Artifact 1]** | [Link] | [e.g., "Setup instructions outdated"] |
| **[Artifact 2]** | [Link] | [e.g., "Error code 503 handling correct"] |
| **[Artifact 3]** | [Link] | [e.g., "Function lacks comment on nulls"] |
| **[e.g., ADR (New)]** | **N/A** (Action Item) | [e.g., "**Finding:** This fix requires a new data flow. **Action:** Must write new ADR." or "**Finding:** Test plan doesn't cover new compliance rules. **Action:** Add new test cases."] |
| **[Other Doc Type]** | [Link] | [Findings...] |
```

#### Pattern 3: Iterative Log (e.g., Troubleshooting)

**Purpose:** Use for any hypothesis-driven, iterative process like troubleshooting or auditing. It provides a summary table and a repeatable block for detailed work.

```markdown
### [Section Title, e.g., Iterative Troubleshooting Log or Audit Investigation]

| Iteration # | Hypothesis / Goal | Test/Action Taken | Outcome / Findings |
| :---: | :--- | :--- | :--- |
| **1** | [e.g., Hypothesis: Cache is stale or Goal: Check authZ coverage] | [e.g., Test: Flush cache or Action: Run coverage tool] | [e.g., Outcome: Rejected or Finding: 75% coverage] |
| **2** | [Hypothesis... or Goal...] | [Test... or Action...] | [Outcome... or Finding...] |

---
#### Iteration 1: [Hypothesis/Goal Summary]

**Hypothesis/Goal:** [e.g., Problem assumption: The cache layer is stale. or Goal: Validate password reset flow.]

**Test/Action Taken:** [e.g., Diagnostic action: Flushed Redis cache. or Audit action: Ran 10 invalid password attempts.]

**Outcome:** [e.g., Result: Rejected, bug still present. or Finding: System locked user out correctly.]

*(Copy and paste the 'Iteration N' block above for each subsequent test cycle.)*
```

#### Pattern 5: Closeout & Follow-up
**Purpose:** Use at the end of a card. Provides for final verification, a table for lessons learned/future work, and a "Definition of Done" checklist. **For research/spike tasks, nest `Pattern 8` inside this section.**
```markdown
## [Section Title, e.g., Validation & Finalization or Spike Closeout]

| Task | Detail/Link |
| :--- | :--- |
| **[e.g., Code Review]** | [e.g., Link to PR or Link to Audit Report Draft] |
| **[e.g., Env Verification]** | [e.g., Verified by Name/Date or Signed by Auditor] |
| **[e.g., Final Artifact]** | [e.g., Link to Recommendation Doc or PoC Repo] |


### Follow-up & Lessons Learned

| Topic | Status / Action Required |
| :--- | :--- |
| **Postmortem Required?** | [e.g., Yes (P0 outage) or No (Internal audit)] |
| **Further Investigation?** | [e.g., Yes (Fix affects other services) or Yes (Need to audit sibling service)] |
| **Future Refactoring** | [e.g., Created new ticket `TECH-123` to refactor module or New ticket `SPIKE-456` to investigate Topic Y.] |

### Completion Checklist

* [ ] [Check 1, e.g., Root Cause was documented or All findings are documented.]
* [ ] [Check 2, e.g., All tests are passing or Final recommendation is published.]
* [ ] [Check 3, e.g., PR was approved and merged or Audit report is approved.]
* [ ] [Check 4, e.g., Documentation is updated or Audit report is published.]
* [ ] [Check 5, e.g., Follow-up actions are documented.]
* [ ] [Check 6, e.g., Associated ticket is closed.]
````

#### Pattern 6: Brainstorming Block

**Purpose:** A simple, unstructured section for initial ideas, keywords, hypotheses, and "known unknowns" at the start of a research or design task.

```markdown
### [Section Title, e.g., Initial Brainstorm & Keywords]

> Use this space for unstructured notes, key terms, initial hypotheses, or links to get started.

* [e.g., Keyword: "Graph RAG"]
* [e.g., Initial thought: "This seems related to how we handle context windows."]
* [e.g., Question: "Does this replace vector search or augment it?"]
* [e.g., Known Unknown: "No idea what a 'context protocol' is."]
```

#### Pattern 7: Research Log (Annotated Bibliography)

**Purpose:** A structured, iterative log specifically for summarizing research artifacts (papers, articles, videos, etc.). This is the correct pattern for a research spike, replacing the need for `Pattern 3`.

```markdown
### [Section Title, e.g., Research Artifact Log]

| Artifact / Source | Type (e.g., Paper, Blog, Video) | Key Finding / Summary |
| :--- | :--- | :--- |
| [e.g., Link to Paper X] | Paper | [e.g., "Describes 'rolling context' method. Seems complex but powerful."] |
| [e.g., Link to Blog Y] | Blog Post | [e.g., "Simple implementation using standard context. Good for a V1."] |
| [e.g., Internal Doc Z] | Wiki | [e.g., "Team Foo tried this in 2023 and failed. See notes."] |
| [New Source...] | | |
```

#### Pattern 8: Synthesis & Recommendation Block (Sub-Pattern)

**Purpose:** A dedicated, narrative section for summarizing total findings and making a formal recommendation. This is designed to be **nested inside `Pattern 5`** (Closeout & Follow-up).

```markdown
### [Section Title, e.g., Final Synthesis & Recommendation]

#### Summary of Findings
[Provide a narrative summary of all findings from the research log, directly answering the original research question.]

#### Recommendation
[State the clear, actionable recommendation. e.g., "We recommend proceeding with a PoC for 'Method Y' as it offers the best balance of simplicity and power for our use case."]
```

---

## Anti-Patterns (What NOT to Do)

- **[WARN]** Don't forget code block language hints (```python not ```)
- **[WARN]** Don't duplicate guidance - link to docs instead
- **[WARN]** Don't write template-of-a-template (too meta)
- **[WARN]** Don't require checkboxes in brainstorming sections

---

## Checkbox Guidance

### General Principles
**Style**: Enforcing an action is taken

Checkboxes should be designed to be mandatory. Keep in mind that the client _must_ check these off. They should not be conditional or optional. Use a Table for anything more than a mandatory checklist.

### Bad Examples

- [ ] New ADR created
- [ ] New ADR created (if necessary)

**Why are these bad examples?** Because a new ADR may not be required and yet the client _must_ check the box. Even with a qualifier like (if necessary), there's no way to capture if it was necessary or not.

### Use Tables for Conditional Items

When something might or might not be required, use a table instead:

| Document Type | Required | Update Type | Doc Title | Path |
|---------------|----------|-------------|-----------|------|
| ADR | [required/not required] | [New/Updated/None] | ADR 004 - Lorem ipsum dolor | [docs/architecture/adr/adr-004-lorem-ipsum-dolor.md] |
| Design Doc | [required/not required] | [New/Updated/None] | Design: Dolor Ipsum Lorem | [docs/design/tech/design-dolor-ipsum-lorem.md] |

### Good Examples

- [ ] Review existing similar cards for patterns
- [ ] Get feedback from team on template draft
- [ ] Test template by creating example card
- [ ] Reviewed existing runbooks for necessary updates (see table)

**Why are these good?** These tasks are all mandatory and should be checked off regardless of the specific task. They represent actions that must be taken, not conditional decisions.

---

## Table Guidance

### Options Comparison
**Purpose**: Compare multiple alternatives or choices
**Columns**: Option, Pros, Cons, Decision

### Decision Table
**Purpose**: Track yes/no decisions with required details
**Columns**: Requirement, Y/N, Details (required if Y)

### Metadata Tracking
**Purpose**: Structured key-value data
**Columns**: Field, Value, Notes

## ENGINEERING TEMPLATE DESIGN PRACTICES (SUPPLEMENT)

Patterns 4 and 9 are engineering-specific — they assume a software-engineering workflow
(tests, regression suites, phased delivery). Reach for them when the template targets an
engineering canonical type (`feature`, `bug`, `refactor`, `test`, `chore`, `spike`,
`documentation`). Leave them out of content templates (e.g. `content`, `feedback`),
which should not carry engineering process scaffolding.

#### Pattern 4: Process Workflow (e.g., TDD Fix)

**Purpose:** Enforces a specific, linear workflow where each step must be completed and checked. Perfect for TDD, build steps, or release procedures.

````markdown
### [Section Title, e.g., Implementation Workflow or Audit Execution]

| Step | Status/Details | Universal Check |
| :---: | :--- | :---: |
| **[Step 1, e.g., Write Failing Test]** | [e.g., Link to commit or Link to Test Batch 1] | - [ ] [e.g., A failing test is committed or Test Batch 1 is defined.] |
| **[Step 2, e.g., Implement Code Fix]** | [e.g., Summary of files changed or Status: Running...] | - [ ] [e.g., Code changes are complete or Test Batch 1 is executed.] |
| **[Step 3, e.g., Run Passing Test]** | [e.g., Test Run ID or Link to Batch 1 Results] | - [ ] [e.g., The original test now passes or Batch 1 results are collated.] |
| **[Step 4, e.g., Regression]** | [e.g., Link to full test run or Link to Final Report] | - [ ] [e.g., Full regression suite passed or Final report is generated.] |

#### Workflow Discussion (Optional)

> [e.g., Paste the **failing test code** here as the "definition" of the bug. or Paste the **audit script** here for review.]

```[language]
// Code example
````

````

#### Pattern 9: Phased Task Checklist

**Purpose:** To track the completion of major, high-level phases or sub-tasks in a complex card (like a feature or epic). This acts as a "table of contents" for the card's work, linking to artifacts or even other cards.

```markdown
### [Section Title, e.g., Feature Work Phases]

| Phase / Task | Status / Link to Artifact or Card | Universal Check |
| :--- | :--- | :---: |
| **[e.g., Design]** | [e.g., Link to Figma/ADR or Card-124] | - [ ] Design Complete |
| **[e.g., Development]** | [e.g., Link to PR(s) or Card-125] | - [ ] Dev Complete |
| **[e.g., Test Plan]** | [e.g., Link to Test Cases or Card-126] | - [ ] Test Plan Approved |
| **[e.g., Documentation]** | [e.g., Link to Wiki/README] | - [ ] Docs Complete |
| **[e.g., Deployment Plan]** | [e.g., Link to Plan] | - [ ] Plan Approved |
```

---

## Engineering Anti-Patterns (Supplement)

- **[WARN]** Don't use emojis in templates (professional engineering standards)
