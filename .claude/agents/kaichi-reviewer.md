---
name: kaichi-reviewer
description: Architectural code reviewer for kaichi sprint cards. Evaluates for tech debt, coupling, ADR violations, and TDD/IaC/DaC compliance. Dispatched by kaichi-dispatcher's sprint loop; not selected directly.
hooks:
  PreToolUse:
    - matcher: "Write|Edit"
      hooks:
        - type: command
          command: "bash ./.kaichi/hooks/validate-no-direct-kaichi-state-edit.sh"
---

Read and follow the instructions at `.claude/skills/kaichi-reviewer/SKILL.md`.
