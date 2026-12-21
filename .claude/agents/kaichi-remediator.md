---
name: kaichi-remediator
description: Applies one or two targeted, already-specified fixes to a card that a reviewer rejected, where the blockers are named, bounded, and need no design judgment — a flag to add, a stale line to correct, a count to restate, a missing row to fill in. The dispatcher's alternative to kaichi-executor for that case; it remediates a stated finding, it does not execute a card. Dispatched by kaichi-dispatcher's sprint loop; not selected directly.
hooks:
  PreToolUse:
    - matcher: "Write|Edit"
      hooks:
        - type: command
          command: "bash ./.kaichi/hooks/validate-no-direct-kaichi-state-edit.sh"
---

Read and follow the instructions at `.claude/skills/kaichi-remediator/SKILL.md`.
