---
name: kaichi-sprint-report
description: Generate a durable sprint report (overview + profiling + per-agent reasoning) for a sprint tag, written to docs/reports/<TAG>/ as one markdown file plus a self-contained HTML page. Use when you want a lasting, shareable record of how a sprint went, where its time/tool-calls went, and what each agent decided and why — on demand, or automatically at sprint close-out.
---

# Kaichi Sprint Report

Produces one fused **sprint report** for a sprint tag — a durable, committed lifecycle artifact that
lives alongside a project's PRDs, design docs, and decision records. It reconciles every source of a
sprint (live cards + archived folders + dispatch / gate0 / reviewer verdicts + agent traces + per-agent
reasoning) into ONE report with two coordinated views over the SAME resolved data: a markdown file and
a self-contained, professional HTML page.

## When to use
- **On demand** — you (or the team's agent) want a report of a given sprint, live or archived.
- **At sprint close-out** — generate one so every finished sprint leaves a durable record (traces are
  freshest then, and the saved report is what survives once they age out).

## How to generate

The generator is the **`sprint_report` MCP tool** — call it from your session (it reaches the report engine through the MCP surface your harness already speaks, so it works on every install shape, including one where the `kaichi` binary is not on PATH):

```
sprint_report(sprint="<TAG>")
```

This writes the per-sprint folder **`docs/reports/<TAG>/`** (created if absent), containing:
- `<TAG>-report.md` — the markdown report
- `index.html` — a self-contained professional HTML rendering (open it directly; no server, no network, no build step)

The tool returns the written paths (`output_dir` / `markdown_path` / `html_path`) and the three-state `profiling_state`. An unknown tag returns `resolved=false` with the discovered `found_tags` named in the response, so a typo is self-correcting — never a crash or a blank.

### Options
- `to_stdout=true` — return the markdown in the response `markdown` field and write nothing
- `fmt="md"|"html"|"both"` — which files a folder render emits (default `both`)
- `output="PATH"` — a `.md`/`.html` path writes that single file; any other path is treated as a folder

## Reasoning section (what each agent decided and why)

Running the report **harvests the per-agent reasoning at that moment** — the harvest runs from inside
the same command that renders the report, so the reasoning artifacts are present on the same run (no
earlier step to remember, and a re-run re-harvests). The report then renders a **Reasoning** section
keyed by `role / card`, each entry marked with the tier of evidence that survived:

- `tier: full` — reconstructed from the agent's full transcript (ordered reason / action / outcome).
- `tier: synthesis` — the transcript was lost, so the parent's final synthesis is shown instead.
- `tier: unavailable` — nothing survived; the entry says so out loud rather than vanishing.

Optional semantic `agent_log_event` labels an agent emitted **overlay** the harvested reasoning when
present; they never replace it, and the reasoning renders fine without them. If no reasoning could be
harvested at all, the section renders a named "Reasoning unavailable" block — at close-out an empty
reasoning section is a failure signal, never silence.

**Captured evidence is reproduced verbatim apart from four fixed neutralisations**, applied on every
report whether or not anything was withheld: carriage returns become newlines, ANSI and other control
bytes are dropped, a line-leading conflict-marker run (`=======` and friends) is displaced by one
space so the repo's own merge-conflict check does not reject the file, and trailing whitespace is
stripped from every line. Nothing visible is deleted — a displaced marker keeps all its characters,
and only end-of-line padding goes. So a report's captured tool output differs from the harvested trail
on disk in exactly those places, and nowhere else; the report says so in the section itself.

## The report is bounded, and it tells you when that bites

The report is written into `docs/reports/`, a **committed** tree, so it has a size ceiling: a report
nobody can commit is not a durable record at all. The substance — header, overview, profiling — is
never bounded; it measures in single-digit KB. The reasoning section is the elastic part, because
a long sprint's harvested trails run to megabytes of verbatim tool output.

**Whenever the whole report fits, nothing is withheld and the report says nothing about bounding.**
Silence means complete — that is the contract, so never read an unbounded-looking report as
possibly-truncated.

When the trails are too large to carry whole, the section opens with a **Bounded record** note
stating, for that run, how many reasoning blocks, recorded lines, and characters were rendered out of
the totals, with the withheld figures beside them, and where the unabridged trails are on disk. Each
affected entry also carries its own line-and-character count. The counts are computed from that run,
not boilerplate — you can subtract them and they agree.

What the bound spends first is the chain of thought: `reason` lines are funded before the verbatim
`action`/`outcome` evidence, and every entry keeps its heading and tier whatever else it loses. The
harvested order is never rearranged. So a bounded report still tells you what each agent decided and
why; what it trades away is the full transcript of every tool call — which stays on disk.

**The trails on disk are git-ignored and prunable.** If the report tells you it withheld something you
need, copy the named artifacts somewhere durable before they age out.

## What it guarantees (honesty)

The report never fabricates. When the traces are gone it says profiling is unavailable rather than
showing a table of zeros. When the traces are session-keyed (no per-agent type), it collapses the
would-be per-agent rows into a single `unclassified / session-level` bucket and names the gap. It
always states that token accounting is not captured rather than inventing a token count. An empty
reasoning section reads as a named gap, not a blank — and a bounded one reads as bounded, with real
counts. What you get is a true record of what was derivable — and where it wasn't, it says so.
