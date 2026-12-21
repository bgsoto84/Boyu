#!/bin/bash
# PreToolUse hook: logs every tool call to a per-agent trace file.
# Wire this into agent frontmatter on matcher "*" to capture all tool activity.
#
# Log locations:
#   .kaichi/agents/traces/agent-{session_id_12}.jsonl   (per-agent file, watchdog target)
#   .kaichi/agents/traces/session-{date}.jsonl          (shared session file, backward compat)
#
# Each line is a JSON object with: timestamp, tool_name, tool_input (bounded
# known-key summary), the session id, and — for dispatched sub-agents — the
# agent_type/agent_id role-attribution fields so downstream tools can correlate
# tool calls to an agent AND to its role.
#
# Set AGENT_TRACE=0 to disable tracing entirely.
# Set AGENT_TRACE_VERBOSE=1 to log full field values (no truncation).
# Default: tracing on, values truncated to 200 chars.
#
# PYTHON-FREE (ADR-089 forbidden pattern 4 / PRD-028 SC4). This hook is on the
# hottest path (PreToolUse `.*`, fires on every tool call), so it MUST NOT spawn
# a Python interpreter or a `kaichi`/PyInstaller binary per call — on a
# Python-less binary client the old dev-virtualenv interpreter probe found
# nothing and silently `exit 0`'d, starving the metrics engine of all trace data
# while leaving a dangling, unsatisfiable interpreter path. Instead we source
# the shared pure-bash decode library (hooks/lib/kaichi-hook-input.sh) and
# capture the BOUNDED, KNOWN key set the metrics engine actually reads
# (`tool_name`, `command`, `file_path`, `card_id`, plus the top-level
# `agent_type`/`agent_id` role-attribution fields — verified against
# trace_metrics.py: classify_call/extract_card_id/parse_trace_file and the
# per-phase/summary/breakdown/By-Role tables consume these; only the third-tier
# extract_sprint/extract_cycle `inp.values()` fallback scans arbitrary keys, and
# it degrades gracefully). If a payload is genuinely unparseable, we write a
# LEGIBLE "tracing unavailable" marker to the traces dir — never a bare `exit 0`.
#
# ROLE ATTRIBUTION vs. FILENAME KEYING — two distinct concerns, do not conflate:
#
#   * The per-agent trace FILENAME stays session-keyed:
#     `agent-{session_id_12}.jsonl`. `session_id` is the reliable, always-present
#     discriminator for the *filename*, and it is the watchdog's contract — the
#     dispatcher starts `agent-watchdog.sh` with an `agent-{short_id}` prefix and
#     its Strategy-2 fallback globs `agent-*.jsonl`. Routing the filename to
#     `{agent_type}-{agent_id}.jsonl` would break both watchdog strategies, so the
#     filename must NOT be role-routed. (EXTFB card qm53xi, 2026-04-08, established
#     session_id as the filename key after a description-derived prefix failed.)
#
#   * ROLE attribution rides on the per-LINE `agent_type`/`agent_id` fields, which
#     Claude Code DOES populate for dispatched sub-agents. The consumer
#     (trace_metrics.py `parse_trace_file`) reads these per-line fields and they
#     OVERRIDE the filename-derived role — so session-keyed filenames still yield
#     correct By-Role/per-card attribution. The BINRCH1 python->bash rewrite
#     (commit 35535c7a) dropped this decode, collapsing every dispatched agent to
#     a fabricated role-less bucket; it is restored here. qm53xi's "agent_id/
#     agent_type are unreliable" note was over-generalized: it correctly argued
#     against FILENAME-keying on them, but they ARE captured reliably as line
#     fields (hundreds of role-bearing traces confirm this through 2026-06-24).

if [ "${AGENT_TRACE:-1}" = "0" ]; then
  exit 0
fi

INPUT=$(cat)
# CRLF → LF so the pure-bash/sed decoders see clean line endings on Windows.
INPUT="${INPUT//$'\r'/}"

VERBOSE="${AGENT_TRACE_VERBOSE:-0}"

# Fallback resolver, used ONLY when the shared library cannot be sourced at
# all (a broken install) -- the library-missing degradation arm below, in the
# same shape agent-log.sh and agent-watchdog.sh use for the same reason.
# Sourcing the real library below REDEFINES this to the canonical
# implementation, which is the answer everywhere else in the tree (DD-113).
#
# Narrowed per ADR-122 item 2 / DD-117 KDD-2: a missing library degrades to
# LESS CAPABILITY, never to LOOSER CORRECTNESS. No worktree redirect (the
# one clause every prior attempt at this rule got wrong); a plain walk-up,
# stray-checked at every step (KAICHI_STRAY_SUBTREE_RE, duplicated here as a
# one-line constant rather than sourced -- three copies of a single
# `grep`-able regex is not the drift risk a shared fallback file would be);
# $KAICHI_WORKSPACE still honored unconditionally (the caller's own
# assertion, not this fallback's to second-guess); $PWD as the last resort,
# exactly as the real library's own step 3 -- callers refuse on this, never
# create against it.
_KAICHI_DEGRADED_STRAY_RE='\.kaichi[/\\](cards|roadmap|audit)([/\\]|$)'
_kaichi_workspace_root() {
  if [ -n "${KAICHI_WORKSPACE:-}" ]; then
    printf '%s' "$KAICHI_WORKSPACE"
    return 0
  fi
  local d="$PWD"
  while :; do
    if [ -d "$d/.kaichi" ] && ! [[ "$d" =~ $_KAICHI_DEGRADED_STRAY_RE ]]; then
      printf '%s' "$d"
      return 0
    fi
    [ "$d" = "/" ] && break
    d="${d%/*}"
    [ -z "$d" ] && d="/"
  done
  printf '%s' "$PWD"
}
# Degraded form of the no-create rule: the walk above only ever returns a
# directory that itself carries `.kaichi/` (or honors $KAICHI_WORKSPACE
# unconditionally), so "create only inside an already-existing `.kaichi/`"
# needs no case analysis over arbitrary path shapes -- only whether the walk
# found one at all.
_kaichi_ensure_state_dir_degraded() {
  local dir="$1"
  [ -d "$dir" ] && return 0
  local root
  root="$(_kaichi_workspace_root)"
  if [ -n "${KAICHI_WORKSPACE:-}" ] || [ -d "$root/.kaichi" ]; then
    mkdir -p "$dir" 2>/dev/null
    return $?
  fi
  return 1
}
TRACE_DIR="$(_kaichi_workspace_root)/.kaichi/agents/traces"

# Emit a legible "tracing unavailable" marker to an observable location and
# exit 0. Used when the payload cannot be decoded at all — the honest
# alternative to a silent no-op (PRD-028 SC3 legibility invariant). The
# stderr line is unconditional (costs nothing, materialises nothing); the
# on-disk marker is written only when TRACE_DIR actually exists -- the
# no-create rule applies here exactly as it does to every other write in
# this file (ADR-122 item 2).
_trace_unavailable() {
  local ts
  ts=$(date -u +%Y-%m-%dT%H:%M:%SZ)
  if [ -d "$TRACE_DIR" ]; then
    printf '%s tracing unavailable: unparseable PreToolUse payload (no tool_name/command/file_path/card_id/session_id decoded)\n' \
      "$ts" >> "$TRACE_DIR/trace-unavailable.log" 2>/dev/null || true
  fi
  echo "agent-trace: tracing unavailable — unparseable payload (see $TRACE_DIR/trace-unavailable.log)" >&2
  exit 0
}

# Source the shared pure-bash decode library (no Python, no per-call spawn).
# Suppress the library's env-var deprecation nag: this observational hook fires
# on every tool call and must not spew a warning per invocation.
LIB_DIR="$(cd "$(dirname "$0")" 2>/dev/null && pwd)/lib"
if [ ! -f "$LIB_DIR/kaichi-hook-input.sh" ]; then
  _kaichi_ensure_state_dir_degraded "$TRACE_DIR" || true
  _trace_unavailable
fi
# shellcheck disable=SC2034  # read by kaichi-hook-input.sh on source, below; not local
KAICHI_HOOK_INPUT_SUPPRESS_DEPRECATION=1
# shellcheck source=lib/kaichi-hook-input.sh
. "$LIB_DIR/kaichi-hook-input.sh"

# Now that the resolver is available, anchor TRACE_DIR to the real workspace
# root rather than the naive git-common-dir guess above (DD-113) -- a
# submodule workspace, or a linked worktree, resolves differently than the
# bare --git-common-dir form did. No-create rule (Phase 6): declines rather
# than materialising a `.kaichi/` nobody asked for, and writes no trace when
# declined rather than failing two redirections silently.
TRACE_DIR="$(_kaichi_workspace_root)/.kaichi/agents/traces"
if ! _kaichi_ensure_state_dir "$TRACE_DIR"; then
  _decline_ts=$(date -u +%Y-%m-%dT%H:%M:%SZ)
  echo "NOTE: $_decline_ts agent-trace declined — no existing .kaichi/ tree to create $TRACE_DIR under" >&2
  exit 0
fi

# Decode the bounded, known key set via the library's pure-bash decoders
# (param-expansion → sed → jq; no fork in the common case, no Python).
tool_name="$(kaichi_decode_tool_name "$INPUT")"
command="$(kaichi_decode_command "$INPUT")"
file_path="$(kaichi_decode_file_path "$INPUT")"
card_id="$(_kaichi_decode_json_field "$INPUT" '.tool_input.card_id' 'card_id')"
session_id="$(_kaichi_decode_json_field "$INPUT" '.session_id' 'session_id')"
# Top-level role-attribution fields (populated for dispatched sub-agents;
# absent for main-thread/user sessions). Carried as per-line fields, NOT baked
# into the filename — see the header ROLE ATTRIBUTION note.
agent_type="$(_kaichi_decode_json_field "$INPUT" '.agent_type' 'agent_type')"
agent_id="$(_kaichi_decode_json_field "$INPUT" '.agent_id' 'agent_id')"

# Total decode failure → legible marker, never a bare exit 0.
if [ -z "$tool_name" ] && [ -z "$command" ] && [ -z "$file_path" ] && \
   [ -z "$card_id" ] && [ -z "$session_id" ] && \
   [ -z "$agent_type" ] && [ -z "$agent_id" ]; then
  _trace_unavailable
fi

# Default tool_name to "unknown" when absent (parity with the old inline
# `data.get('tool_name', 'unknown')`).
[ -z "$tool_name" ] && tool_name="unknown"

ts=$(date -u +%Y-%m-%dT%H:%M:%SZ)

# Build the bounded-key `input` object. A field is included only when the
# decoder returned a non-empty value; values are truncated to 200 chars unless
# AGENT_TRACE_VERBOSE=1 (parity with the old summary truncation).
_field_value() {
  local v="$1"
  if [ "$VERBOSE" != "1" ] && [ "${#v}" -gt 200 ]; then
    v="${v:0:200}..."
  fi
  _kaichi_json_escape "$v"
}

input="{"
first=1
_add_field() {
  local key="$1" val="$2"
  [ -z "$val" ] && return 0
  local esc
  esc="$(_field_value "$val")"
  if [ "$first" -eq 0 ]; then
    input="$input,"
  fi
  input="$input\"$key\":\"$esc\""
  first=0
}
_add_field "command" "$command"
_add_field "file_path" "$file_path"
_add_field "card_id" "$card_id"
input="$input}"

tool_esc="$(_kaichi_json_escape "$tool_name")"
line="{\"ts\":\"$ts\",\"tool\":\"$tool_esc\",\"input\":$input"
if [ -n "$session_id" ]; then
  sess="${session_id:0:12}"
  sess_esc="$(_kaichi_json_escape "$sess")"
  line="$line,\"session\":\"$sess_esc\""
fi
# Role-attribution fields (parity with the pre-BINRCH1 Python hook): agent_id is
# truncated to 8 chars to match the consumer's 8-char hex prefix convention;
# agent_type is emitted in full. Both are omitted when absent — an honest
# fallback, never a fabricated role. The consumer's parse_trace_file reads these
# and overrides the filename-derived role, so the session-keyed filename still
# yields correct By-Role attribution.
if [ -n "$agent_id" ]; then
  short_aid="${agent_id:0:8}"
  aid_esc="$(_kaichi_json_escape "$short_aid")"
  line="$line,\"agent_id\":\"$aid_esc\""
fi
if [ -n "$agent_type" ]; then
  atype_esc="$(_kaichi_json_escape "$agent_type")"
  line="$line,\"agent_type\":\"$atype_esc\""
fi
line="$line}"

# Shared session file (backward compat).
printf '%s\n' "$line" >> "$TRACE_DIR/session-${ts:0:10}.jsonl"

# Per-agent file keyed on session_id (watchdog target). If session_id is
# missing (older platform version), write only to the shared file — the
# watchdog's Strategy-2 recency fallback still finds newest activity.
if [ -n "$session_id" ]; then
  short_sid="${session_id:0:12}"
  short_sid="${short_sid//\//_}"
  short_sid="${short_sid//\\/_}"
  printf '%s\n' "$line" >> "$TRACE_DIR/agent-${short_sid}.jsonl"
fi

exit 0
