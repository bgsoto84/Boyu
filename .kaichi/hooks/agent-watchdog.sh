#!/bin/bash
# Agent watchdog: monitors trace files for staleness and writes marker files.
#
# Usage:
#   bash .kaichi/hooks/agent-watchdog.sh <agent_id_prefix> [timeout_seconds] [poll_seconds] [max_lifetime_seconds]
#   bash .kaichi/hooks/agent-watchdog.sh --stop
#
# The watchdog monitors .kaichi/agents/traces/ for JSONL files matching the
# agent_id_prefix. If no new lines are appended within timeout_seconds, it
# writes a stale marker file that the dispatcher can check.
#
# Arguments:
#   agent_id_prefix  - Partial match for the trace filename. With the
#                      session_id-based agent-trace.sh, this is "agent-{short_id}"
#                      where short_id is the first 8-12 chars of the Claude Code
#                      `session_id` for the dispatched agent (equivalently the
#                      short form of the Agent tool's returned `agentId`).
#   timeout_seconds  - Seconds of inactivity before marking stale (default: 300 = 5 min)
#   poll_seconds     - How often to check (default: 30)
#   max_lifetime_seconds - Hard ceiling on the watchdog's own lifetime, counted
#                      from start and covering trace discovery too (default:
#                      12 x timeout_seconds, i.e. 1h at the default threshold)
#
# Outputs:
#   .kaichi/agents/traces/{matched_file}.stale  - Written when agent appears hung
#   .kaichi/agents/traces/{matched_file}.alive  - Removed when stale, written when active
#
# The dispatcher checks for .stale files to detect hung agents.
#
# Lifetime -- the watchdog ends on its own; nothing has to signal it:
#   1. It writes .stale and exits as soon as the trace has been quiet for
#      timeout_seconds. A finished agent and a hung one look the same here, and
#      both are over for monitoring purposes. The .stale marker outlives the
#      process (the dispatcher reads it); the .alive marker does not.
#   2. Regardless of what the trace does, it exits once max_lifetime_seconds
#      have passed. This is the floor: it holds when the watched file never
#      goes quiet, when the prefix matches nothing, and when the dispatcher is
#      gone.
#   3. It exits when the trace file disappears, and on SIGTERM/SIGINT.
#
# Detached from the caller: standard input, output and error are redirected to
# /dev/null at startup, so a watchdog backgrounded with `&` can never keep the
# caller's pipe open and hold a non-interactive command from returning. The
# progress messages below therefore go nowhere; only the .stale marker and the
# exit status (1 when no trace file was found, 2 for rejected arguments, 0
# otherwise) report anything.
# A lifetime-ceiling exit writes no marker: monitoring simply ends.
#
# Handle for teardown: each watchdog records its pid in
# .kaichi/agents/traces/.watchdog-<pid>.pid and removes it on exit. `--stop`
# signals every watchdog still listed there (after checking the pid still
# belongs to a watchdog) and clears the pid files. Marker files are left to the
# caller.
#
# IMPORTANT: `session_id` (not `agent_id`/`agent_type`) is the reliable
# per-agent discriminator in Claude Code PreToolUse hooks. Older watchdog
# versions searched for a description-derived prefix ({SPRINTTAG}-{cardid}-...)
# that never appears in the trace filename — the search exhausted MAX_WAIT
# on every dispatch. See EXTFB cards qm53xi (filename scheme) and bsqw1z
# (start-ordering) for the full history.
#
# Two-strategy file discovery:
#   Strategy 1: glob for *{AGENT_PREFIX}*.jsonl (exact ID match when the
#               dispatcher passes the agent's short ID).
#   Strategy 2: if Strategy 1 exhausts its wait, fall back to the newest
#               agent-*.jsonl created since this watchdog started. This
#               degrades gracefully if the session_id format changes.

set -euo pipefail

STOP_MODE=0
if [ "${1:-}" = "--stop" ]; then
  STOP_MODE=1
  AGENT_PREFIX=""
else
  AGENT_PREFIX="${1:?Usage: agent-watchdog.sh <agent_id_prefix> [timeout_seconds] [poll_seconds] [max_lifetime_seconds] | --stop}"
  for _n in "${2:-300}" "${3:-30}" "${4:-1}"; do
    case "$_n" in '' | *[!0-9]* | 0 | 0[0-9]* | ??????????*)
      echo "agent-watchdog.sh: timeout, poll and lifetime must be positive integers of at most nine digits, without leading zeros (got '$_n')" >&2
      exit 2
      ;;
    esac
  done
  # Detach from the caller before anything else can write: an inherited pipe held
  # by a long-lived background process keeps the caller's command from completing.
  exec </dev/null >/dev/null 2>&1
fi
TIMEOUT_SECS="${2:-300}"
POLL_SECS="${3:-30}"
MAX_LIFETIME_SECS="${4:-$((TIMEOUT_SECS * 12))}"

# Source the shared workspace resolver (DD-113). Own degradation arm: this
# script runs under `set -euo pipefail` as a long-lived background monitor, so
# a missing library must not abort it -- fall back to the pre-DD-113
# derivation instead, matching agent-log.sh's shape for the same reason.
_WATCHDOG_LIB_DIR="$(cd "$(dirname "$0")" 2>/dev/null && pwd)/lib"
if [ -f "$_WATCHDOG_LIB_DIR/kaichi-hook-input.sh" ]; then
  # shellcheck disable=SC2034
  KAICHI_HOOK_INPUT_SUPPRESS_DEPRECATION=1
  # shellcheck source=lib/kaichi-hook-input.sh disable=SC1091
  . "$_WATCHDOG_LIB_DIR/kaichi-hook-input.sh"
else
  # Narrowed per ADR-122 item 2 / DD-117 KDD-2, NOT the pre-DD-113
  # derivation this used to carry: a missing library degrades to LESS
  # CAPABILITY, never to LOOSER CORRECTNESS. No worktree redirect (the one
  # clause every prior attempt at this rule got wrong); a plain walk-up,
  # stray-checked at every step (KAICHI_STRAY_SUBTREE_RE, duplicated here as
  # a one-line constant rather than sourced); $KAICHI_WORKSPACE still
  # honored unconditionally; $PWD as the last resort, exactly as the real
  # library's own step 3. This watchdog never creates a .kaichi of its
  # own (only the traces directory inside an existing one), so no
  # ensure-state-dir counterpart is needed here.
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
fi

# Resolve repo root (works from worktrees and submodules; DD-113 Phase 4b)
TRACE_DIR="$(_kaichi_workspace_root)/.kaichi/agents/traces"
WATCHDOG_START_SECS=$(date +%s)
PID_FILE="$TRACE_DIR/.watchdog-$$.pid"

if [ "$STOP_MODE" = 1 ]; then
  # Signal every watchdog that registered a pid file. A pid is signalled only
  # while it still names a watchdog, so a recycled pid is never hit.
  for pf in "$TRACE_DIR"/.watchdog-*.pid; do
    [ -f "$pf" ] || continue
    pid=$(cat "$pf" 2>/dev/null || true)
    case "$pid" in '' | *[!0-9]*) rm -f "$pf"; continue ;; esac
    cmd=$({ tr '\0' ' ' < "/proc/$pid/cmdline"; } 2>/dev/null || ps -p "$pid" -o args= 2>/dev/null || true)
    if [ -z "$cmd" ]; then
      # Not running, or not verifiable here: clear the file only if the pid is gone.
      kill -0 "$pid" 2>/dev/null || rm -f "$pf"
      continue
    fi
    case "$cmd" in
      bash\ *agent-watchdog.sh* | */bash\ *agent-watchdog.sh*)
        kill "$pid" 2>/dev/null || true
        # Wait (bounded) for it to be gone, so it cannot rewrite a marker afterwards.
        for _ in 1 2 3 4 5 6 7 8 9 10; do
          kill -0 "$pid" 2>/dev/null || break
          sleep 0.5
        done
        ;;
    esac
    rm -f "$pf"
  done
  exit 0
fi

# Clean exit on SIGTERM / normal end
SLEEP_PID=""
cleanup() {
  if [ -n "$SLEEP_PID" ]; then kill "$SLEEP_PID" 2>/dev/null || true; fi
  # Remove alive marker if we created one
  if [ -n "${TRACE_FILE:-}" ] && [ -f "${TRACE_FILE}.alive" ]; then
    rm -f "${TRACE_FILE}.alive"
  fi
  rm -f "$PID_FILE"
  exit "${1:-0}"
}
trap cleanup SIGTERM SIGINT

# The pid file is the teardown handle, so the traces directory must exist before
# the first trace write creates it -- but only inside a real .kaichi, never as a
# stray tree under whatever directory the resolver fell back to.
if [ -d "${TRACE_DIR%/agents/traces}" ]; then
  mkdir -p "$TRACE_DIR" 2>/dev/null || true
  echo "$$" > "$PID_FILE" 2>/dev/null || true
fi
trap 'rm -f "$PID_FILE"' EXIT

# Interruptible sleep: a trap runs only between foreground commands, so a plain
# `sleep` would delay SIGTERM handling by up to a full poll interval.
nap() {
  sleep "$1" &
  SLEEP_PID=$!
  wait "$SLEEP_PID" || true
  SLEEP_PID=""
}

past_lifetime() {
  [ $(($(date +%s) - WATCHDOG_START_SECS)) -ge "$MAX_LIFETIME_SECS" ]
}

# Wait for the trace file to appear (agent may not have started yet)
TRACE_FILE=""
WAIT_COUNT=0
MAX_WAIT=120  # seconds to wait for trace file to appear (raised 60->120 per qm53xi)

find_newest_agent_trace() {
  # Strategy 2: newest agent-*.jsonl file created since WATCHDOG_START_SECS.
  #
  # PYTHON-FREE recency (ADR-089 forbidden pattern 4 / PRD-028 SC4): the old
  # version probed a dev-virtualenv interpreter for a cross-platform mtime
  # comparison and returned empty on a Python-less binary client, silently
  # disabling the fallback while leaving a dangling, unsatisfiable interpreter
  # path. Strategy-1 (find by name, above) is already Python-free; this fallback
  # now uses portable shell:
  #   2a — GNU find -newermt (Linux, the launch platform per PRD-023);
  #   2b — POSIX `ls -t` (macOS/BSD, where -newermt/-printf are absent);
  #   2c — a bare `python3`/`python` leg ONLY for Windows Git Bash, where
  #        `find -newermt` is unavailable. A bare interpreter name (no dev
  #        virtualenv path) is SC4-clean per the worktree-create.sh
  #        graceful-chain precedent.
  local pick=""

  # 2a — GNU find with -newermt @epoch (+ -printf for mtime sort). Both are
  # GNU extensions, present together on Linux; picks the most recently
  # modified agent trace created at/after the watchdog start.
  pick=$(find "$TRACE_DIR" -maxdepth 1 -name 'agent-*.jsonl' -newermt "@$WATCHDOG_START_SECS" \
    -printf '%T@ %p\n' 2>/dev/null | sort -rn | head -1 | cut -d' ' -f2-) || true
  if [ -n "$pick" ] && [ -f "$pick" ]; then
    printf '%s' "$pick"
    return 0
  fi

  # 2b — POSIX `ls -t` fallback (macOS/BSD, no -newermt). Newest agent trace by
  # mtime. The since-start filter is relaxed here (best-effort fallback), which
  # is acceptable: Strategy-2 only runs after Strategy-1 exhausted MAX_WAIT.
  # shellcheck disable=SC2012  # deliberate POSIX `ls -t` fallback; the `find` path is Strategy 2a above
  pick=$(ls -t "$TRACE_DIR"/agent-*.jsonl 2>/dev/null | head -1) || true
  if [ -n "$pick" ] && [ -f "$pick" ]; then
    printf '%s' "$pick"
    return 0
  fi

  # 2c — Windows Git Bash fallback: bare python mtime compare (no -newermt
  # there; if ls -t also missed, honour the since-start recency filter).
  local py=""
  local candidate
  for candidate in python3 python; do
    if command -v "$candidate" >/dev/null 2>&1 && "$candidate" -c "" >/dev/null 2>&1; then
      py="$candidate"
      break
    fi
  done
  if [ -n "$py" ]; then
    pick=$("$py" -c "
import glob, os, sys
trace_dir = sys.argv[1]
start_secs = float(sys.argv[2])
candidates = []
for path in glob.glob(os.path.join(trace_dir, 'agent-*.jsonl')):
    try:
        mtime = os.path.getmtime(path)
    except OSError:
        continue
    if mtime >= start_secs:
        candidates.append((mtime, path))
if not candidates:
    sys.exit(1)
candidates.sort(reverse=True)
print(candidates[0][1])
" "$TRACE_DIR" "$WATCHDOG_START_SECS" 2>/dev/null) || true
    if [ -n "$pick" ] && [ -f "$pick" ]; then
      printf '%s' "$pick"
      return 0
    fi
  fi

  return 1
}

while [ -z "$TRACE_FILE" ]; do
  # Strategy 1: find the newest matching trace file by the prefix argument
  MATCH=$(find "$TRACE_DIR" -maxdepth 1 -name "*${AGENT_PREFIX}*.jsonl" -type f 2>/dev/null | head -1) || true
  if [ -n "$MATCH" ]; then
    TRACE_FILE="$MATCH"
    break
  fi

  if past_lifetime; then
    echo "watchdog: lifetime bound (${MAX_LIFETIME_SECS}s) reached before a trace file was found — exiting" >&2
    cleanup 1
  fi

  WAIT_COUNT=$((WAIT_COUNT + POLL_SECS))
  if [ "$WAIT_COUNT" -ge "$MAX_WAIT" ]; then
    # Strategy 2 fallback: newest agent-*.jsonl since watchdog start
    FALLBACK=$(find_newest_agent_trace || true)
    if [ -n "$FALLBACK" ]; then
      TRACE_FILE="$FALLBACK"
      echo "watchdog: prefix '$AGENT_PREFIX' not found in ${MAX_WAIT}s — falling back to newest agent trace: $TRACE_FILE" >&2
      break
    fi
    echo "watchdog: no trace file matching '$AGENT_PREFIX' or recent agent-*.jsonl found after ${MAX_WAIT}s — exiting" >&2
    cleanup 1
  fi
  nap "$POLL_SECS"
done

echo "watchdog: monitoring $TRACE_FILE (timeout=${TIMEOUT_SECS}s, poll=${POLL_SECS}s)" >&2

# Get initial line count
LAST_LINES=$(wc -l < "$TRACE_FILE" 2>/dev/null || echo 0)
LAST_ACTIVITY=$(date +%s)

# Write alive marker
date -u +%Y-%m-%dT%H:%M:%SZ > "${TRACE_FILE}.alive"

while true; do
  nap "$POLL_SECS"

  # Check if trace file still exists
  if [ ! -f "$TRACE_FILE" ]; then
    echo "watchdog: trace file removed — agent likely completed" >&2
    cleanup
  fi

  CURRENT_LINES=$(wc -l < "$TRACE_FILE" 2>/dev/null || echo 0)
  NOW=$(date +%s)

  if [ "$CURRENT_LINES" -gt "$LAST_LINES" ]; then
    # Activity detected
    LAST_LINES="$CURRENT_LINES"
    LAST_ACTIVITY="$NOW"

    # Remove stale marker if it exists, refresh alive marker
    rm -f "${TRACE_FILE}.stale"
    date -u +%Y-%m-%dT%H:%M:%SZ > "${TRACE_FILE}.alive"
  else
    # No new activity
    IDLE_SECS=$((NOW - LAST_ACTIVITY))

    if [ "$IDLE_SECS" -ge "$TIMEOUT_SECS" ]; then
      echo "watchdog: agent idle for ${IDLE_SECS}s (threshold: ${TIMEOUT_SECS}s) — marking stale" >&2

      # Write stale marker with diagnostics
      cat > "${TRACE_FILE}.stale" <<EOF
stale_since: $(date -u +%Y-%m-%dT%H:%M:%SZ)
idle_seconds: $IDLE_SECS
threshold_seconds: $TIMEOUT_SECS
trace_file: $TRACE_FILE
last_line_count: $CURRENT_LINES
last_line: $(tail -1 "$TRACE_FILE" 2>/dev/null || echo "unknown")
EOF

      # The agent is gone or hung: the marker above is the whole product and it
      # outlives this process. The dispatcher reads it and decides what to kill.
      cleanup
    fi
  fi

  # Last, so a hang that crosses the staleness threshold in this same poll is
  # still reported before the ceiling ends monitoring.
  if past_lifetime; then
    echo "watchdog: lifetime bound (${MAX_LIFETIME_SECS}s) reached — exiting" >&2
    cleanup
  fi
done
