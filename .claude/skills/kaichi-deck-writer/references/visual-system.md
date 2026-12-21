# Deck Visual System — normative HTML grammar, runtime behaviors, and acceptance runbook

This is the **single normative reference** for the kaichi deck visual system. Two
audiences bind to it:

- **The writer** (`kaichi-deck-writer`) composes every deck *within* this grammar and
  never outside it. All chrome comes from the embedded `assets/deck.css`; the writer
  authors **no freeform CSS** — no `<style>` element beyond the one embedded asset, no
  `style=` attributes, no hard-coded colors anywhere.
- **The reviewer** (`kaichi-deck-reviewer`) recognizes departures from this grammar as
  craft findings.

The line this system draws (from the design): *the PRD forbids templating the content;
it demands system-izing the chrome.* Content — structure, slide count, emphasis, what
goes on each slide — is per-artifact editorial judgment. Chrome — typography, palette,
layout, runtime behavior — is fixed here and in the two assets, so any two decks
generated months apart read as one considered system.

---

## 1. Document skeleton

A deck is one self-contained HTML file. Both assets are embedded **verbatim** — never
linked, never fetched, never edited per-deck:

```html
<!DOCTYPE html>
<html lang="en">
<head>
  <meta charset="utf-8">
  <meta name="viewport" content="width=device-width, initial-scale=1">
  <title>…deck title…</title>
  <style>
  /* contents of assets/deck.css, verbatim */
  </style>
</head>
<body>
  <main class="deck deck--adr">
    <section class="slide slide--title" id="s1"> … </section>
    <section class="slide" id="s2"> … </section>
    …
    <section class="slide slide--colophon" id="sN"> … </section>
  </main>
  <script>
  /* contents of assets/deck-nav.js, verbatim */
  </script>
</body>
</html>
```

Rules:

- Exactly **one** `<style>` element (the embedded `deck.css`) and exactly **one**
  `<script>` element (the embedded `deck-nav.js`). Anything more is chrome drift.
- No external references of any kind: no `<link>`, no `@import`, no webfonts, no
  `src=` pointing off-file, no `file://` or absolute filesystem paths.
- Every `<section class="slide">` carries a stable `id` (`s1`, `s2`, …) so slides are
  linkable and in-file anchors never dangle.
- The `lang` attribute is required; the `viewport` meta is required (phone reading is
  a first-class path).
- The `<main class="deck">` root carries **exactly one artifact-type modifier** —
  `deck--prd`, `deck--adr`, or `deck--design` — chosen by the source's type (a `NOM-*`
  nomination takes `deck--adr`). It is required and load-bearing: it sets the deck's
  per-type accent color (PRD blue, ADR/NOM amber, design-doc teal), so the whole deck
  reads in its type's color and two decks of different types are distinguishable on
  sight. Omitting it (or using the wrong one) is a chrome error, not a default.

## 2. Grammar vocabulary

A deck is `<main class="deck deck--{prd|adr|design}">` containing only
`<section class="slide">` elements. Inside a slide, the writer composes freely from the
vocabulary below — this constrains the *chrome*, not the argument.

### 2.1 Slide variants

| Class | Role | Notes |
| :--- | :--- | :--- |
| `.slide` | Any slide | The base frame: viewport-height minimum, snap-aligned, content vertically centered, footer pinned to the bottom edge. |
| `.slide--title` | Opening slide | Larger display headline (`h1.headline`), the **artifact-type badge** (`p.artifact-type`, §2.2) as its first element, kicker above the headline, provenance stamp visible in the foot. One per deck, first. |
| `.slide--ask` | The decision / ask slide | Accent-tinted panel with a strong left rule — the one slide that must read as "this is what we're asking you to decide." |
| `.slide--colophon` | Closing provenance slide | Small, muted type. Carries source path (repo-relative), source commit, generation date, steering history, and the authority sentence: the source document remains authoritative. One per deck, last. |

### 2.2 Text roles (per slide)

| Class | Element | Role |
| :--- | :--- | :--- |
| `.artifact-type` | `<p class="artifact-type">` (title slide only) | **Required first element of the title slide.** The pill badge naming which kind of source this deck presents, in the deck's per-type accent. Its text is the fixed artifact-class label for the source type — `Product Requirements` (PRD), `Architecture Decision` (ADR or NOM), or `Design Document` (design doc) — never a freeform string and never the bare ID. It must agree with the `deck--{type}` root modifier; the ID and status stay in the kicker/footer, not here. |
| `.kicker` | `<p class="kicker">` | One short context line above the headline ("Why now", "The decision", "Alternative considered"); on the title slide it carries the ID · scope · status context (e.g. `PRD-011 · kaichi · Draft`), never the artifact-type label (that is the badge's job). Optional off the title slide. |
| `.headline` | `<h1 class="headline">` (title slide) or `<h2 class="headline">` (all others) | **The assertive, full-sentence claim of the slide** — a complete thought that survives headline-only skimming, never a topic label. "Index rebuilds now dominate p95 at 10k cards", not "Performance". Required on every slide except the colophon (optional there). |
| `.evidence` | `<div class="evidence">` | The body: prose, lists, tables, comparison grids, figures, code, inline SVG. Enough on-slide substance to carry the argument without a presenter. |
| `.slide-foot` | `<footer class="slide-foot">` | Per-slide footer, format: `source-id · commit · n/N` (e.g. `ADR-NNN · 3fbe743 · 4/11`). `n/N` here is static text written at generation time; the live indicator is the runtime's job. |

Composition example (the canonical slide shape):

```html
<section class="slide" id="s4">
  <p class="kicker">Why now</p>
  <h2 class="headline">Index rebuilds now dominate p95 at 10k cards</h2>
  <div class="evidence">
    <p>…on-slide substance that carries the argument without a presenter…</p>
  </div>
  <footer class="slide-foot">ADR-NNN · 3fbe743 · 4/11</footer>
</section>
```

### 2.3 Evidence utilities

| Class | Shape | Use |
| :--- | :--- | :--- |
| `.grid-2` | `<div class="grid-2">` with any two children | Two-column evidence layout (before/after, problem/solution, chart + reading). Collapses to one column on narrow viewports. |
| `.stat` | `<div class="stat">` containing `<span class="stat-value">` + `<span class="stat-label">` | One big number with its label. Compose several inside a `.grid-2` for a stat row. |
| `.callout` | `<div class="callout">` | The one boxed takeaway on a slide — accent left rule on a tinted panel. Use sparingly: one per slide at most. |
| `.vs` | `<div class="vs">` containing two or more `<div class="vs-option">` panels | Alternatives comparison (the ADR shape). Each option opens with an `<h3>` label. Mark the selected option `vs-option--chosen`. |

`.vs` composition example:

```html
<div class="vs">
  <div class="vs-option">
    <h3>Freeform per-deck styling</h3>
    <p>Maximal freedom — and per-generation taste variance. Rejected.</p>
  </div>
  <div class="vs-option vs-option--chosen">
    <h3>One curated stylesheet</h3>
    <p>Chrome is fixed and versioned; content stays editorial.</p>
  </div>
</div>
```

### 2.4 Design-doc evidence shapes

Three named shapes carry the design-doc arc's recurring evidence (see
`references/arcs.md`, the Design Doc arc). They are ordinary grammar classes —
available to any deck, but they exist because a design-doc deck's sequencing,
architecture, and right-sizing movements need them. Reach for them when the
content is genuinely that shape; a design-doc deck is not required to use all
three (or any of them).

| Class | Shape | Use |
| :--- | :--- | :--- |
| `.sequence` | `<ol class="sequence">` containing `<li class="sequence-step">` items | **Build-sequence / phases.** The implementation-order movement as a numbered vertical timeline. Nodes number themselves from document order — reordering steps renumbers automatically. Each step opens with an `<h3>` phase label. |
| `.components` | `<div class="components">` containing `<div class="component">` cards | **Architecture / component map.** Peer building blocks of the one design and their roles — a labeled block diagram. Each card opens with an `<h3>` component name. For genuine wiring/topology (arrows between parts), use the inline-SVG valve (§3); this is the labeled-parts layout. |
| `.rightsize` | `<div class="rightsize">` containing three `<div class="rightsize-option">` panels | **Right-sizing comparison.** This design against a simpler and a bigger option on one scope axis — the "every element earns its keep" argument made visual. Order the panels simpler → chosen → bigger; mark the chosen middle `rightsize-option--chosen` (the flanks recede as roads not taken). Distinct from `.vs`: `.vs` compares discrete alternatives, `.rightsize` places one design on a scope spectrum. |

`.sequence` composition example:

```html
<ol class="sequence">
  <li class="sequence-step">
    <h3>Storage layer behind the backend protocol</h3>
    <p>Land the seam first — everything downstream depends on it.</p>
  </li>
  <li class="sequence-step">
    <h3>Migrate the read path, dual-read for one release</h3>
    <p>Reads move before writes so a rollback is a config flip.</p>
  </li>
</ol>
```

`.components` composition example:

```html
<div class="components">
  <div class="component">
    <h3>Ingest worker</h3>
    <p>Normalizes card writes; the only writer of the index.</p>
  </div>
  <div class="component">
    <h3>Query API</h3>
    <p>Read-only; serves the board and roadmap views.</p>
  </div>
</div>
```

`.rightsize` composition example:

```html
<div class="rightsize">
  <div class="rightsize-option">
    <h3>Simpler</h3>
    <p>In-memory index. Rebuilds on every start — dies past ~10k cards.</p>
  </div>
  <div class="rightsize-option rightsize-option--chosen">
    <h3>This design</h3>
    <p>SQLite with WAL. Survives the scale target; one new dependency.</p>
  </div>
  <div class="rightsize-option">
    <h3>Bigger</h3>
    <p>External search service. Solves a scale we do not have; ops cost we can't carry.</p>
  </div>
</div>
```

Standard HTML inside `.evidence` is styled by the system and needs no classes:
paragraphs, `ul`/`ol`, `table` (+ `thead`), `blockquote`, `figure`/`figcaption`,
`code`/`pre`, `a`, `hr`, `strong`/`em`. Prefer these over inventing structure.

## 3. The inline-SVG escape valve

The **only** sanctioned way to put custom visual evidence on a slide is inline SVG,
under these rules:

1. **Token palette only.** SVG shapes take their colors exclusively from the fill/stroke
   utility classes below, which resolve to `var(--…)` tokens in `deck.css`. Raw color
   literals (`fill="#4caf50"`, `stroke="red"`) and `style=` attributes are violations.
   (Colors are classes, not `fill="var(--…)"` attributes, because CSS `var()` does not
   resolve inside SVG presentation attributes.)

   | Fill classes | Stroke classes |
   | :--- | :--- |
   | `.fill-data-1` … `.fill-data-6` | `.stroke-data-1` … `.stroke-data-6` |
   | `.fill-good`, `.fill-warn`, `.fill-bad` | `.stroke-good`, `.stroke-warn`, `.stroke-bad` |
   | `.fill-accent`, `.fill-ink`, `.fill-muted`, `.fill-surface` | `.stroke-accent`, `.stroke-ink`, `.stroke-muted`, `.stroke-rule` |
   | `.fill-inverse` (light label ink for `<text>` on a dark fill), `.fill-surface-tint` (pale label-box ground) | — |
   | `.fill-none` | — |

2. **Data-ink standard.** Every mark encodes data or labels it: no decorative imagery,
   no gradients, no drop shadows, no clip-art, no raster embeds (`<image>`, data-URI
   bitmaps). If a mark could be deleted without losing information, delete it.
3. **Text color follows what it sits on (contrast is not optional).** SVG `<text>`
   inherits the deck's font stack and defaults to the dark label ink — correct for a label
   on the paper ground **or on a light fill** (`.fill-surface`, `.fill-surface-tint`). A
   label placed **on a dark fill** — any `.fill-data-1…6`, `.fill-accent`, `.fill-ink`,
   `.fill-good`, `.fill-warn`, `.fill-bad` — **must** carry `.fill-inverse` (a light label).
   Never dark-on-dark or light-on-light. `.fill-muted` is a de-emphasis mark/stroke color,
   **never a ground for a label** — it is too mid-toned to read against either ink; fill a
   shape that must carry a label from a light or dark band token instead. The target is WCAG
   AA: **4.5:1** for normal label text, **3:1** for large text and data-bearing marks; the
   palette is built so that following this rule meets it (the light label clears 4.5:1 on
   every dark fill). Do not set `font-family` or a raw color on `<text>`.
4. **Sizing.** Give the `<svg>` a `viewBox` and no fixed `width`/`height` attributes;
   `deck.css` scales it to the slide (`max-width: 100%`).
5. A deck with zero SVG is fine. The valve exists for evidence that genuinely needs a
   picture (a trend, a comparison, a timeline) — not for decoration.

Minimal example (a two-bar comparison). Labels *beside* a bar sit on the paper ground and
take the default dark ink; a label placed *inside* a dark fill carries `.fill-inverse` (rule
3) so it reads light-on-dark:

```html
<svg viewBox="0 0 320 120" role="img" aria-label="p95 latency before and after: 840ms vs 210ms">
  <rect class="fill-data-1" x="10"  y="20" width="120" height="28"></rect>
  <rect class="fill-data-2" x="10"  y="64" width="30"  height="28"></rect>
  <text class="fill-inverse" x="18" y="39">before</text>  <!-- inside the dark bar: light label -->
  <text x="140" y="39">840 ms before</text>               <!-- on paper: default dark label -->
  <text x="50"  y="83">210 ms after</text>
</svg>
```

## 4. Normative runtime behaviors

These behaviors are **normative**: they are what `deck.css` + `deck-nav.js` implement,
what the runbook below verifies, and what the reviewer checks a deck against.

**Reading form (CSS, no JS required):**

- The document scrolls natively; the scroll container carries
  `scroll-snap-type: y proximity` and every `.slide` carries
  `scroll-snap-align: start`. Snapping is *gentle*: it settles near slide starts and
  never fights the reader.
- **No fixed slide height.** Slides have a viewport minimum but grow with content; a
  slide taller than a phone viewport scrolls freely — proximity (never `mandatory`)
  snapping is what guarantees the reader is not trapped mid-slide.
- Print (`@media print`): exactly one slide per page (`break-after: page`), no clipped
  content, no screen-only chrome (position indicator, snap) in the output.
- Motion respects `prefers-reduced-motion`: smooth scrolling degrades to instant.

**Navigation (JS, `deck-nav.js`, ~60 lines, zero dependencies):**

- `keydown` on **unmodified keys only** (no Ctrl/Alt/Meta/Shift):
  ArrowDown / ArrowRight / PageDown → next slide; ArrowUp / ArrowLeft / PageUp →
  previous slide; Home → first; End → last. Each handled press calls
  `preventDefault()` — without it, native scrolling double-fires on the same
  keystroke. Modified combinations (Ctrl+Home, Shift+ArrowDown, …) are left to the
  browser untouched.
- One press moves exactly one slide (or to first/last for Home/End), clamped at the
  ends — no wraparound.
- A live position indicator (`.deck-pos`, created by the script, so it simply does not
  exist without JS) shows `n/N` and updates as slides change. "Current" is the slide
  crossing the vertical middle of the viewport (IntersectionObserver with a −50%
  root margin) — a definition that keeps working for slides taller than the viewport.
- Keys are ignored while focus is in an editable element (`input`, `textarea`,
  `contenteditable`).

**Noscript degradation (structural, not a fallback):**

- With JavaScript off the deck is a complete, well-typeset scrolling document: every
  slide visible in document order, nothing hidden, nothing collapsed, no broken
  layout, find-in-page and native scrolling fully functional. The script only *adds*
  (keyboard jumps, indicator); it gates nothing. This is also the email-preview and
  print-preview behavior for free — the offline-reading guarantee is robust because
  there is nothing to fail.

## 5. Chrome-discipline rules (summary for the advisory scan and the reviewer)

A conformant deck has:

1. Exactly one `<style>` (the verbatim `deck.css`) and one `<script>` (the verbatim
   `deck-nav.js`).
2. No `style=` attribute anywhere.
3. No color literal outside `deck.css` — SVG colors only via the fill/stroke classes.
4. No external load: `<link>`, `@import`, `url(http…)`, webfonts, remote images.
5. No `file://` URLs, no absolute local paths, no hostnames or usernames.
6. Only grammar classes from this document (unknown classes are drift).
7. All in-file anchors resolve to a slide `id`.
8. Every SVG label reads with adequate contrast against its own shape: light `.fill-inverse`
   on dark fills, default dark on light/paper; `.fill-muted` is never a label ground.

These are *advisory findings and reviewer craft judgments* — informative signals,
never a mechanical gate.

## 6. Asset-acceptance runbook (manual, scripted)

This is the acceptance procedure for the two assets, run against a sample deck that
exercises **every** grammar class in §2–§3 (all three slide variants, kicker, headline,
evidence, slide-foot, `.grid-2`, `.stat`, `.callout`, `.vs`/`.vs-option`,
`.sequence`/`.sequence-step`, `.components`/`.component`,
`.rightsize`/`.rightsize-option`, one
token-palette inline SVG) **plus one slide deliberately taller than a phone viewport
(~700 px)**. It is manual by design: SC2 is an observed property of a real file; no
automation pretends otherwise. Execute every step in each available browser
(Chrome/Chromium, Firefox, Safari/WebKit at minimum where present); record any
unavailable browser as a named residual, never a silent skip.

**Overall pass definition:** every step below records PASS in every browser exercised.
One FAIL anywhere is a runbook failure — fix the asset and re-run from R1.

### R1 — Reading form (`file://`, JS on)

| Step | Action | Expected |
| :--- | :--- | :--- |
| R1.1 | Open the sample deck from a bare `file://` URL in a stock browser. | The deck renders immediately: light (paper-toned) background, dark ink, no network activity, no flash of unstyled content. |
| R1.2 | Scroll top to bottom with mouse wheel / trackpad / touch. | Continuous native scrolling. Near a slide boundary the view settles gently onto the slide start; mid-slide, scrolling is free (proximity, not mandatory). |
| R1.3 | Inspect one of each: title slide, standard slide, ask slide, colophon, `.grid-2`, `.stat`, `.callout`, `.vs`, `.sequence`, `.components`, `.rightsize`, table, inline SVG. | Each renders per §2–§3: legible modular type scale, assertive headline prominent, footer pinned at the slide's bottom edge, SVG colored only in palette tones, ask slide visibly distinct, colophon small and muted. Sequence nodes number in order with a connecting rail; component cards carry the accent top-rule; the right-size middle reads as chosen against recessed flanks. |
| R1.4 | Check the position indicator bottom-right. | Shows `1/N` on the first slide; updates to the correct `n/N` as slides change while scrolling. |

**Pass:** all four steps as expected; nothing clipped, overlapped, or unstyled.

### R2 — Print: one slide per page

| Step | Action | Expected |
| :--- | :--- | :--- |
| R2.1 | Open the browser's print preview (or print to PDF) on the sample deck. | Page count ≥ slide count; each slide starts on a fresh page. |
| R2.2 | Page through the whole preview. | No clipped content, no orphaned slide fragments beyond the tall slide's natural continuation, no dark backgrounds, no position indicator anywhere. |

**Pass:** every slide starts its own page; a slide taller than one page continues onto
the next rather than clipping; screen-only chrome absent.

### R3 — Keyboard navigation (JS on)

| Step | Action | Expected |
| :--- | :--- | :--- |
| R3.1 | From the top, press ArrowDown repeatedly through the whole deck. | Exactly one slide per press, each landing aligned to a slide start; no double-scroll; indicator increments 1/N → N/N. |
| R3.2 | Press ArrowUp repeatedly back to the top. | Exactly one slide per press in reverse; indicator decrements to 1/N. |
| R3.3 | Repeat one forward/back pair with PageDown/PageUp. | Same behavior as arrows. |
| R3.4 | Press End, then Home. | End lands on the last slide (indicator N/N); Home returns to the first (1/N). |
| R3.5 | Press ArrowDown on the last slide; ArrowUp on the first. | Nothing moves — clamped, no wraparound, no error. |
| R3.6 | Try Ctrl+End and Shift+ArrowDown. | The browser's native behavior, untouched — the script handles unmodified keys only. |

**Pass:** every press moves exactly one slide (or first/last), the indicator tracks
correctly both directions, modified keys are untouched.

### R4 — Noscript degradation (JS off)

| Step | Action | Expected |
| :--- | :--- | :--- |
| R4.1 | Disable JavaScript (or open in a no-JS context) and reload the sample deck. | Every slide fully visible in document order; identical typography and layout; no blank regions, nothing collapsed or hidden. |
| R4.2 | Scroll the full deck; use find-in-page for a string on the last slide. | Native scrolling works throughout; find-in-page locates and scrolls to the match. |
| R4.3 | Look for the position indicator. | Absent — it is created by the script and never exists without JS. |

**Pass:** the deck is a complete reading document with JS off; nothing depends on the
script.

### R5 — Tall slide on a phone viewport

| Step | Action | Expected |
| :--- | :--- | :--- |
| R5.1 | Emulate a narrow phone viewport (~375 × 700). | Layout reflows to one column (`.grid-2`/`.vs` stack); type remains legible; no horizontal scrolling. |
| R5.2 | Scroll into the deliberately-tall slide and stop mid-slide, away from its edges. | The view stays where the reader stopped — proximity snap does not yank to a slide edge. |
| R5.3 | Continue scrolling in small increments through the tall slide's full content. | All content reachable by free scroll; no trap, no skip. |

**Pass:** the tall slide reads like a normal document region on a phone; snap never
traps the reader mid-slide.

### Recording results

Record one log line per step — `step → browser → observed → PASS/FAIL` — in the
executing card's Implementation Notes (or the delivery message when run outside a
card), with any unavailable browser named as an explicit residual.

---

*Assets governed by this document:* `assets/deck.css`, `assets/deck-nav.js` — embedded
verbatim in every generated deck. Grammar gaps discovered in real decks are absorbed by
evolving these assets and this document together via normal PRs; every existing deck
picks the fix up on its next regeneration.
