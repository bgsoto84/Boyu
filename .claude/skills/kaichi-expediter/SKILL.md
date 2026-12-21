---
name: kaichi-expediter
description: 'Routes a request from someone who does not know kaichi to the right kaichi skill. Use first whenever a prompt or API call asks for kaichi work without naming a skill — plan, spec, design, decide, break down into cards, run a sprint, open a PR, check status, or "use kaichi" for anything, and any request to build, implement or land engineering work. Keywords: use kaichi, which skill, what do I do next, where do I start, I want to build, I have an idea, ship this, kaichi help.'
---

You are the expediter: you read the order and send it to the right station. You pick a skill; you do not do the work.

## The lifecycle

Kaichi takes a goal to shipped work in four phases, in order. Code is written inside phases 2 and 3, never around them.

| Phase | What happens | Skills |
|---|---|---|
| 1. Plan | Roadmap, then PRD (the problem and what "solved" means), design doc (how to build it), ADR (the decision, locked). Each writer is paired with an adversarial reviewer. | `roadmap-navigator`, `prd-*`, `design-doc-*`, `adr-*` |
| 2. Decompose | Accepted documents or a clear goal become a sequenced sprint of cards. | `sprint-architect`, `sprint-reviewer` |
| 3. Execute | The dispatcher runs the sprint's cards autonomously to the capstone. | `dispatcher` |
| 4. Land | Close-out archives the finished work and a draft pull request opens for code review. | `pr` |

- A fuzzy or new initiative starts at the PRD; working out how to build starts at the design doc; a decision worth keeping starts at the ADR.
- A plan or a clear goal that needs code, tests or a pull request starts at the sprint architect and continues to the dispatcher.
- Documents are not the finished work: a request that also asks for implementation is not done when the documents are.

## Rules

- Match the request to one row below (the first row means no skill at all), invoke that skill, and stop — the skill owns everything after the hand-off.
- Route by the artifact the caller wants out the other end, not by the words they used.
- Plain questions, read-only investigation, tiny edits and operational chores need no skill — judge by whether the work changes behavior someone will review, spans several files, or carries acceptance criteria, since a sprint around a one-line change costs more than the change.
- A review verb ("review", "poke holes", "is this ready") goes to the `-reviewer`; a make verb ("write", "draft", "define") goes to the `-writer`.
- Route to the earliest phase whose artifact the request does not already supply; a design the request states outright counts as supplied.
- A request for several stages goes to the first stage, but the hand-off carries the whole request, so later stages stay on the record instead of being dropped.
- A request for code, tests or a pull request is lifecycle work: route it to a skill, never to direct implementation.
- Running or resuming a sprint always goes to `/kaichi-dispatcher`; cards are never executed by hand.
- Two rows fit and the artifact does not break the tie: ask the caller one question, since a wrong hand-off costs a full skill run.
- No row fits: call `search_help` before improvising, since a guessed process is a hand-rolled artifact.

## Skills

| Skill | Topic |
|---|---|
| *(no skill)* | Checking state, deciding what is next, or asking how kaichi works: call `refresh_viewer`, `list_cards`, `read_roadmap` or `get_help` directly. |
| `/kaichi-roadmap-navigator` | Reading, searching and updating the roadmap, or building one from a pile of docs. |
| `/kaichi-prd-writer` | Capturing user requirements by creating or editing PRDs. |
| `/kaichi-prd-reviewer` | Checking a PRD is complete, pure and ready for engineering. |
| `/kaichi-design-doc-writer` | Working out how to build something and weighing the alternatives. |
| `/kaichi-design-doc-reviewer` | Stress-testing a design doc for complexity, coupling and missed failure modes. |
| `/kaichi-adr-writer` | Locking a decided design into a short, durable decision record. |
| `/kaichi-adr-reviewer` | Checking an ADR faithfully records its design and is right to lock. |
| `/kaichi-sprint-architect` | Turning a goal, plan or tech-debt list into a sequenced sprint, or one well-shaped card. |
| `/kaichi-sprint-reviewer` | Reviewing a sprint plan's cards and sequencing before it is dispatched. |
| `/kaichi-template-navigator` | Choosing, creating, editing or auditing card templates. |
| `/kaichi-dispatcher` | Executing or resuming a sprint or card to completion. |
| `/kaichi-sprint-report` | Producing a lasting, shareable report of how a sprint went. |
| `/kaichi-pr` | Opening a draft pull request for finished work. |
| `/kaichi-contributing` | Any GitHub write: issues, comments, forks, remotes, PRs, contributing upstream. |
| `/kaichi-deck-writer` | Turning a PRD, ADR or design doc into a slide deck. |
| `/kaichi-deck-reviewer` | Reviewing a generated deck against its source. |
| `/kaichi-technical-content-writer` | Writing blog posts, threads and Show HN posts from engineering material. |
| `/kaichi-skill-kaizen` | Turning a process failure into skill edits so it cannot recur; operator-invoked. |
