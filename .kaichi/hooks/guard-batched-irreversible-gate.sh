#!/usr/bin/env bash
# Batched-irreversible-action guard hook (card yfcwy6) -- PreToolUse:Bash.
#
# Blocks batching a VERIFICATION with an IRREVERSIBLE outbound action in a
# single Bash command. The block fires only when ALL THREE of these are present
# in one command:
#
#   (a) an IRREVERSIBLE action -- gh pr merge / gh release create|delete|edit /
#       git push --force / git push --delete / rm -rf.
#   (b) a VERIFICATION smell -- a test runner (pytest / go test / cargo test /
#       npm test / make test|check / jest / vitest), a result-read via
#       tail|head|grep|cat of a .output/.log/.jsonl file, or a `| tail` /
#       `| head` exit-code-masking pipe.
#   (c) a BATCHED separator -- `&&`, `;`, or a newline joins the two statements.
#
# Why: a command's exit code is the ONLY honest gate for an irreversible
# action, and a pipe (`pytest ... | tail`) returns the FILTER's exit code (0),
# masking a real failure. Batching the check and the action in one block also
# runs the action regardless of what the check found. Both bit once: a PR
# merged past a failing suite because the gate and the merge shared one command
# and the exit code was eaten by a `| tail`. Verify ALONE, read the REAL exit
# code, THEN act -- in a SEPARATE command.
#
# The scan runs over the MASKED command text (quoted strings, heredoc bodies,
# $(...) and backticks are replaced with neutral placeholders by the shared
# ADR-054 masker), so an irreversible token that appears only inside a quoted
# string -- e.g. `pytest -q && echo "remember to gh pr merge later"` -- does
# NOT false-block. The masker leaves shell operators (`&&` / `;` / newline /
# `|`) intact, so the separator and `| tail` detection are unaffected. It does
# NOT strip `#` comments -- this hook does not rely on comment masking.
#
# This is a PRODUCTIVITY guard, not a security fence: it FAILS OPEN (exit 0) on
# any parse error, missing library, empty/malformed input, or non-`Bash` tool
# payload -- it must never wedge the shell. There is NO bypass sentinel: the fix
# is always "split the command," never "override."
#
# Portability: bash + grep + the shared library only (no python3 dependency).

# Source the canonical input-parsing library (ADR-054 Decision 1). The library
# is shipped alongside this hook under hooks/lib/.
LIB_DIR="$(cd "$(dirname "$0")" 2>/dev/null && pwd)/lib"
if [ -z "$LIB_DIR" ] || [ ! -f "$LIB_DIR/kaichi-hook-input.sh" ]; then
  # Library missing -- degrade-open. Without the shared decoder/masker this
  # hook cannot reliably scan, so it MUST NOT block (fail-open against
  # legitimate ops). The settings merger guarantees the library ships with the
  # hook, so this branch is defensive only.
  echo "guard-batched-irreversible-gate: WARNING -- kaichi-hook-input.sh library not found; degrading to allow-all." >&2
  exit 0
fi
# shellcheck source=lib/kaichi-hook-input.sh
. "$LIB_DIR/kaichi-hook-input.sh"

# Wire up hook-invocation audit. The EXIT trap emits exactly one row to
# .kaichi/audit/hook_invocations.jsonl per invocation regardless of exit path.
kaichi_audit_init "guard-batched-irreversible-gate" "Bash"

set -uo pipefail

# Read the payload. Empty/unreadable input fails open.
INPUT="$(cat 2>/dev/null || true)"
[ -z "$INPUT" ] && exit 0
# Normalise CRLF so grep/sed parsing is stable on Windows payloads.
INPUT="${INPUT//$'\r'/}"

# Only `Bash` command payloads reach the scan; everything else fails open.
TOOL_NAME="$(kaichi_decode_tool_name "$INPUT" 2>/dev/null || true)"
DISPATCH="$(kaichi_classify_tool_dispatch "$TOOL_NAME" 2>/dev/null || true)"
[ "$DISPATCH" = "command" ] || exit 0
[ "$TOOL_NAME" = "Bash" ] || exit 0

# Decode the Bash command through the shared library (no ad-hoc JSON parse).
COMMAND="$(kaichi_decode_command "$INPUT" 2>/dev/null || true)"
[ -z "$COMMAND" ] && exit 0
kaichi_audit_set_target "$COMMAND"

# Build the masked-command text used for the scan. Heredoc bodies, quoted
# strings, $(...) and backticks become neutral placeholders so an irreversible
# token inside prose never matches. Structure (separators, newlines) is kept.
MASKED="$(kaichi_mask_command_text "$COMMAND" 2>/dev/null || true)"
[ -z "$MASKED" ] && exit 0

# ---------------------------------------------------------------------------
# Detection = AND of three signals over the masked command.
# ---------------------------------------------------------------------------

# (a) Irreversible / high-blast outbound actions.
irr_re='\bgh pr merge\b|\bgh release (create|delete|edit)\b|\bgit push\b[^|&;]*--force|\bgit push\b[^|&;]*--delete|\brm -rf\b'

# (b) Verification / exit-code-mask smells: a test runner, a result-read of a
#     .output/.log/.jsonl file, or a `| tail` / `| head` exit-code mask.
verify_re='\bpytest\b|python[0-9.]* -m pytest|\bgo test\b|\bcargo test\b|\bnpm (run )?test\b|\bmake (test|check)\b|\bjest\b|\bvitest\b|(tail|head|grep|cat)[^|&;]*\.(output|log|jsonl)|\|[[:space:]]*(tail|head)\b'

has_irr=0
has_verify=0
has_sep=0
printf '%s' "$MASKED" | grep -Eq "$irr_re" && has_irr=1
printf '%s' "$MASKED" | grep -Eq "$verify_re" && has_verify=1

# (c) Two statements batched into one command: `&&`, `;`, or a newline. `|`
#     alone is NOT a statement separator here -- it is part of the `| tail`
#     verification signal. Separators inside quoted strings were masked away
#     above, so they do not count.
case "$MASKED" in
  *"&&"*|*";"*) has_sep=1 ;;
esac
case "$MASKED" in
  *$'\n'*) has_sep=1 ;;
esac

if [ "$has_irr" = 1 ] && [ "$has_verify" = 1 ] && [ "$has_sep" = 1 ]; then
  kaichi_audit_mark_block "batched irreversible+verification"
  _message=$(
    echo "BLOCKED: this command batches a verification (test run / result-read / '| tail') with an IRREVERSIBLE action (merge, release, force-push, or rm -rf) in one step."
    echo ""
    echo "Split them:"
    echo "  1. Run the check ALONE."
    echo "  2. Read its REAL exit code (never a piped one -- 'pytest | tail' returns tail's exit 0, masking a failure)."
    echo "  3. Only then run the irreversible action, in a SEPARATE command."
    echo ""
    echo "This exact combination merged a PR past a red suite once. Verify, read, then act."
  )
  kaichi_block_exit "$_message"
fi
exit 0
