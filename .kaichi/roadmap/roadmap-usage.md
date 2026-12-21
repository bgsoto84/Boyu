# Roadmap Usage Guide

This guide explains how to use the roadmap MCP tools for hierarchical project planning.

## Quick Start

Three common operations using path-based addressing:

```python
# Browse and read the roadmap structure -- one bounded level at a time
read_roadmap()                          # milestones (+ document envelope under `node`)
read_roadmap(path="m1")                 # m1's own fields + its stories
read_roadmap(path="m1/s1")              # s1's own fields + its projects
read_roadmap(path="m1/s1/infra-core")  # a project + its features

# Update content (partial updates supported)
upsert_roadmap({"status": "done"}, path="m1/s1/infra-core/terraform-setup")
```

## Path Format

Paths use `/` as separator. Depth determines scope:

| Depth | Example | Scope | Target |
|-------|---------|-------|--------|
| 1 | `"m1"` | milestone | Milestone v1 |
| 2 | `"m1/s1"` | story | Story m1 in v1 |
| 3 | `"m1/s1/infra-core"` | project | Project infra-core |
| 4 | `"m1/s1/infra-core/terraform-setup"` | feature | Feature terraform-setup |

Paths work with `read_roadmap`, `upsert_roadmap`, and `delete_from_roadmap`.

## Hierarchy

```
milestones (v1, v2, ...)
  └─ stories (m1, m2, ...)
      └─ projects (groups of related work)
          └─ features (specific deliverables)
```

Each level has a status: `todo`, `in_progress`, `verifying`, or `done`. `verifying`
means code-complete-pending-verification — the work is implemented but not yet confirmed
done. These four values are the only ones the roadmap schema accepts; any other status
(including `blocked`) is rejected.

**Branch status is rolled up on read.** For a milestone/story/project, `read_roadmap`
and `search_roadmap` report the *effective* status computed from the node's leaf
descendants — the same value the rendered board shows — not the stored scalar. A story
whose leaves are all `done` reads `done` even if its stored status is `todo`, and a
branch stored `done` whose leaves are all `todo` reads `todo`. A branch that *has*
leaf descendants therefore ignores its stored `status` on read (a future cleanup may
drop it). The one exception is a **childless** branch (a project/story with no
descendants): it is treated as its own leaf and reports its stored `status`. Feature
(leaf) nodes report their stored status verbatim, and `upsert_roadmap` still writes to
the stored field as before.

## Merge Semantics

`upsert_roadmap` uses deep-merge for updates. Only the fields you provide are changed;
everything else (including child collections) is preserved.

```python
# Update just the status — title, description, features all preserved
upsert_roadmap({"status": "done"}, path="m1/s1/infra-core")

# Add a new field — existing fields untouched
upsert_roadmap({"priority": "critical"}, path="m1/s1/infra-core")

# Create new content — provide all required fields
upsert_roadmap({
    "id": "m2",
    "title": "Release 2.0",
    "status": "todo",
    "stories": {}
}, path="m2")
```

When creating new items, fetch `roadmap://schema` to see required fields per scope.

## Browsing & Navigation

`read_roadmap` is the single bounded read surface. It returns the addressed node's
own fields plus one level of children -- never a recursive dump -- so drill down a
level at a time. Each call returns `{node, children, node_counts, pagination}`. Pass
`fields=[...]` to project each child down to just those fields (anchors `id`/`title`
are always included); `fields=None` (the default) returns all of each child's metadata.

```python
# Step 1: See what milestones exist
read_roadmap()
# → children: [{id: "m1", title: "Initial Release", ...}], node_counts: {children: 3, ...}

# Step 2: Drill into a milestone (its stories)
read_roadmap(path="m1")
# → children: [{id: "s1", title: "Core Infrastructure", ...}]

# Step 3: See projects in a story, projecting only the fields you need
read_roadmap(path="m1/s1", fields=["status", "priority"])

# Step 4: Read a project and its features
read_roadmap(path="m1/s1/infra-core")
```

Use `search_roadmap` for text search across the roadmap with breadcrumb paths in results.

### Pagination

Both read tools are bounded by default, so neither can spend your whole context on one
call. They use different envelope shapes -- check which tool you are calling before you
read the envelope.

`read_roadmap` paginates the `children` list and has no unbounded opt-out. Its envelope is
`{total, offset, limit, returned, has_more, next_offset}`; loop until `has_more` is false:

```python
page = read_roadmap(path="m1", limit=50)        # first 50 children
while page["pagination"]["has_more"]:
    page = read_roadmap(path="m1", limit=50,
                        offset=page["pagination"]["next_offset"])
```

`search_roadmap` paginates its `matches` list with the page-based envelope `list_cards`
uses -- `{page, per_page, total_count, total_pages, has_next, has_prev, showing_count}` --
and defaults to page 1 with `per_page=50`. `total_matches` is always the FULL count, so a
bounded response still tells you what it withheld. Unlike `read_roadmap` it does offer an
opt-out, because an exhaustive search is sometimes the actual question:

```python
page = search_roadmap("terraform")              # first 50 matches
while page["pagination"]["has_next"]:
    page = search_roadmap("terraform", page=page["pagination"]["page"] + 1)

everything = search_roadmap("terraform", all_results=True)   # explicit, unbounded
```

## Error Recovery

When a tool returns an error, it includes the available siblings to help you navigate:

```
Error: Milestone 'm9' not found
Suggestion: Available milestones: v1, v2. Use read_roadmap(path='...') to browse.
```

Common recovery patterns:

| Error | Recovery |
|-------|----------|
| "Milestone 'X' not found" | Check available milestones with `read_roadmap()` |
| "Story 'X' not found" | Check stories with `read_roadmap(path="m1")` |
| "Schema validation failed" | Fetch `roadmap://schema` and check required fields |
| "roadmap.yaml not found" | Run `update()` to create roadmap infrastructure |

## Deleting Content

Deletion requires `confirm=True` and tracks cascade effects:

```python
# Delete a single feature
delete_from_roadmap(path="m1/s1/infra-core/terraform-setup", confirm=True)

# Delete a project (cascades to all its features)
delete_from_roadmap(path="m1/s1/infra-core", confirm=True)
# → cascade_deleted: {features: 6, feature_ids: [...]}
```

## Addressing

`read_roadmap`, `upsert_roadmap`, and `delete_from_roadmap` are all addressed by a
single `path` string (the older `scope` + `*_id` parameter style has been removed):

```python
read_roadmap(path="m1/s1")
upsert_roadmap(content, path="m1/s1/infra-core")
delete_from_roadmap(path="m1/s1/infra-core", confirm=True)
```

## Reconciling roadmap status against cards

The roadmap goes stale by design: cards reference the roadmap, but the roadmap does
not derive its status from cards. When every card for a project finishes, the project
node stays `in_progress` until someone flips it with `upsert_roadmap`. Run
`reconcile_roadmap()` to find exactly those disagreements:

```python
reconcile_roadmap()                       # whole roadmap
reconcile_roadmap(path="m1/s1")           # a subtree
reconcile_roadmap(include_ok=True)        # also list nodes assessed clean
```

It is **read-only** — it never writes. Each node is joined to its cards via the two
signals the roadmap actually carries — `cards_ref` id tokens and `sprints_ref` sprint
tags — resolved against the active **and archived** card stores, every token
existence-confirmed (unresolvable tokens are surfaced per-node in `unresolved_refs`,
never counted). A node with neither ref field is *unassessable* and reported as such,
never as "clean". It reports two mismatch kinds:

- **`node_behind`** — the node's effective status is `todo`/`in_progress` but all its
  resolved cards are done-equivalent (done or archived). A leaf node carries a
  ready-to-apply `suggested_flip` (`to_options: [verifying, done]`); apply it
  deliberately via `upsert_roadmap` (a `verifying` node with all cards done is the
  honest waiting state and is not flagged).
- **`node_ahead`** — the node is `done` but ≥ 1 resolved card is still open. Reported in
  its own tally with no suggested flip (finishing the card, pruning the ref, or
  reopening the node is owner judgment).

Effective status is roll-up-honest: a branch node is judged on its computed roll-up
over its leaves; suggested flips are emitted for leaf nodes only. Output is paginated
(`limit`/`offset`), applied to each returned list independently.

## MCP Resources (Read-Only)

- **`roadmap://roadmap-schema`** — JSON schema for validation rules
- **`roadmap://roadmap-usage-guide`** — This document
- **`roadmap://current-roadmap`** — Current roadmap.yaml content

## Release History

The roadmap no longer carries an embedded changelog. Record release history in
the project's `CHANGELOG.md`, and annotate completed roadmap nodes with
`released_as` metadata (the package version a node shipped in) via
`upsert_roadmap`. This keeps a single, GitHub-visible source of truth for what
shipped when.
