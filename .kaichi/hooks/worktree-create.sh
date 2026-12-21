#!/usr/bin/env bash
# WorktreeCreate hook for Claude Code.
#
# Why this exists: Claude Code's built-in `isolation: "worktree"` feature
# creates new worktrees from `origin/<default-branch>` (typically origin/main)
# rather than from the current HEAD. That's fine on a fresh main branch but
# breaks every long-running feature/sprint branch workflow — the agent ends
# up working on stale code that's missing all the sprint's commits, and any
# attempt to merge back either fast-forwards unrelated main commits into the
# sprint branch or forces cherry-picks.
#
# See: https://github.com/anthropics/claude-code/issues/27876
#
# This hook replaces that default. It is a thin `WorktreeCreate` shim: it parses
# the platform's stdin JSON for the worktree `name`, then delegates the actual
# git work (fork `worktree-<name>` from the parent's current HEAD, reuse the
# branch on crash recovery, ADR-051 parent-pin) to the harness-neutral
# `worktree-provision.sh` helper with `--base .claude/worktrees`. That helper is
# shared with the Hermes dispatcher, which calls it with `--base .worktrees`;
# keeping the git logic in one place means both harnesses fork identically.
#
# Contract (per Claude Code hook API):
#   stdin   JSON with fields { name, cwd, session_id, ... }
#           `name` is the worktree slug Claude Code selected (e.g. "agent-a1b2c3d4").
#   stdout  Absolute filesystem path of the created worktree — and ONLY that.
#   stderr  Any diagnostic output. Must not leak to stdout, which Claude parses.
#
# Exits non-zero on any failure; Claude Code surfaces the error back to the
# caller and aborts the sub-agent spawn.

set -euo pipefail

INPUT=$(cat)

# Parse the "name" field from the JSON payload. Prefer jq if present (fast,
# correct); fall back to python (guaranteed available on any dev machine
# running this project); last resort is a sed regex that works for the
# alphanumeric-hyphen names Claude Code generates.
if command -v jq >/dev/null 2>&1; then
  NAME=$(printf '%s' "$INPUT" | jq -r '.name')
elif command -v python >/dev/null 2>&1 && python -c "" >/dev/null 2>&1; then
  NAME=$(printf '%s' "$INPUT" | python -c 'import json,sys; print(json.load(sys.stdin).get("name",""))')
elif command -v python3 >/dev/null 2>&1 && python3 -c "" >/dev/null 2>&1; then
  NAME=$(printf '%s' "$INPUT" | python3 -c 'import json,sys; print(json.load(sys.stdin).get("name",""))')
else
  NAME=$(printf '%s' "$INPUT" | sed -n 's/.*"name"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' | head -n1)
fi

if [[ -z "$NAME" || "$NAME" == "null" ]]; then
  echo "worktree-create: stdin JSON missing 'name' field" >&2
  exit 1
fi

# Ensure git can resolve the parent repo from the delegate's CWD. Claude Code
# invokes hooks with the project directory as CWD; CLAUDE_PROJECT_DIR is the
# authoritative hint when set. `cd` there (best-effort) so the neutral helper's
# ADR-051 parent-pin resolves against the right repository. We do NOT echo this
# path — the stdout path comes from git inside the helper, host-native form —
# so the historical Windows MSYS-path stat() failure cannot recur here.
cd "${CLAUDE_PROJECT_DIR:-$PWD}" 2>/dev/null || true

# Delegate to the neutral helper living beside this script. It prints the
# worktree path on stdout (our contract) and diagnostics on stderr; `exec`
# hands both streams straight through.
HOOK_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
exec bash "$HOOK_DIR/worktree-provision.sh" "$NAME" --base .claude/worktrees
