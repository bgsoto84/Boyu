#!/bin/bash
# PostToolUse hook: auto-logs every Bash tool call to the active agent JSONL log.
#
# Reads the current log path from .kaichi/agents/.active-log (written by agent_log_init).
# If no active log exists, exits silently (no-op outside agent sessions).
#
# Appended entry format:
#   {"timestamp":"...","operation":"hook_cmd","command":"..."}
#
# This is the safety net — agents don't need to remember to wrap commands.
#
# PYTHON-FREE (ADR-089 forbidden pattern 4 / PRD-028 SC4). The old version
# probed a dev-virtualenv interpreter for JSON parsing and silently `exit 0`'d
# when none was found — on a Python-less binary client that meant no command
# logs at all, plus a dangling, unsatisfiable interpreter reference. This hook
# now sources the shared pure-bash decode library (hooks/lib/kaichi-hook-input.sh)
# and extracts the single `command` field with `kaichi_decode_command`
# (param-expansion → sed → jq; no fork in the common case, no Python).
# Resolves the sentinel path via the shared workspace resolver (DD-113) to
# work correctly from worktrees and submodules -- the same resolver
# agent-log.sh uses to write the sentinel, so reader and writer agree.

# Source the shared pure-bash decode library (no Python). Suppress the
# library's env-var deprecation nag: this observational logger fires on every
# Bash call and must not spew a warning per invocation. Sourced FIRST so the
# sentinel lookup below uses the shared resolver rather than a naive
# --show-toplevel guess.
LIB_DIR="$(cd "$(dirname "$0")" 2>/dev/null && pwd)/lib"
if [ ! -f "$LIB_DIR/kaichi-hook-input.sh" ]; then
  exit 0
fi
# shellcheck disable=SC2034  # read by kaichi-hook-input.sh on source, below; not local
KAICHI_HOOK_INPUT_SUPPRESS_DEPRECATION=1
# shellcheck source=lib/kaichi-hook-input.sh
. "$LIB_DIR/kaichi-hook-input.sh"

SENTINEL="$(_kaichi_workspace_root)/.kaichi/agents/.active-log"

if [ ! -f "$SENTINEL" ]; then
  exit 0
fi

LOG_FILE=$(cat "$SENTINEL")
if [ -z "$LOG_FILE" ] || [ ! -f "$LOG_FILE" ]; then
  exit 0
fi

INPUT=$(cat)
# CRLF → LF so the pure-bash/sed decoders see clean line endings on Windows.
INPUT="${INPUT//$'\r'/}"

CMD="$(kaichi_decode_command "$INPUT")"
if [ -z "$CMD" ]; then
  # No command field (or unparseable) — nothing to log; parity with the old
  # `if not cmd: sys.exit(1)` no-write path.
  exit 0
fi

TS=$(date -u +%Y-%m-%dT%H:%M:%SZ)
CMD_ESC="$(_kaichi_json_escape "$CMD")"
printf '{"timestamp":"%s","operation":"hook_cmd","command":"%s"}\n' "$TS" "$CMD_ESC" >> "$LOG_FILE"

exit 0
