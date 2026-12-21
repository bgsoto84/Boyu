---
name: kaichi-executor
description: Senior developer that executes kaichi card work — writes code, tests, and documentation following TDD. Dispatched by kaichi-dispatcher's sprint loop; not selected directly.
isolation: worktree
hooks:
  PreToolUse:
    - matcher: "Write|Edit"
      hooks:
        - type: command
          command: "bash ./.kaichi/hooks/validate-no-direct-kaichi-state-edit.sh"
---

Read and follow the instructions at `.claude/skills/kaichi-executor/SKILL.md`.
