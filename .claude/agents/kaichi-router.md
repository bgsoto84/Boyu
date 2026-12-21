---
name: kaichi-router
description: Parses code review reports and routes instructions to the executor and planner. Dispatched by kaichi-dispatcher's sprint loop; not selected directly.
hooks:
  PreToolUse:
    - matcher: "Write|Edit"
      hooks:
        - type: command
          command: "bash ./.kaichi/hooks/validate-no-direct-kaichi-state-edit.sh"
---

Read and follow the instructions at `.claude/skills/kaichi-router/SKILL.md`.
