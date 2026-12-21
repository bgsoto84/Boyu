#!/usr/bin/env bash
# agent-log.sh - Structured JSONL profiling utility for kaichi agents
#
# Source this script from any bash context to emit structured timing data.
# Output format: JSONL (one JSON object per line) for machine parsing.
#
# Required environment variables (export before sourcing; the AGENT_* env is the
# durable contract — the helpers re-derive the log path from it on every call):
#   AGENT_LOG_DIR    - Directory for log files. A RELATIVE value is anchored to
#                      the resolved workspace root (DD-113); an ABSOLUTE value
#                      is used verbatim. Created if missing INSIDE AN ALREADY-
#                      EXISTING `.kaichi/` tree; otherwise the write is
#                      declined with a `NOTE:` line rather than materialising a
#                      `.kaichi/` nobody asked for.
#   AGENT_ROLE       - Agent role (executor, reviewer, router, etc.)
#   AGENT_SPRINT_TAG - Sprint tag (e.g., AGENTLOG)
#   AGENT_CARD_ID    - Card ID (e.g., n8ead7)
#   AGENT_CYCLE      - Review cycle number (e.g., 1)
#
# Log path: $AGENT_LOG_DIR/{SPRINT_TAG}-{CARD_ID}-{ROLE}-{CYCLE}.jsonl
#
# Stateless-shell resilience:
#   The Claude Code Bash tool runs each call in a fresh shell, so the in-shell
#   $_AGENT_LOG_FILE that agent_log_init sets does NOT persist to the next call.
#   To survive this, every write helper (cmd/event/summary) self-resolves the
#   log path from the exported AGENT_* env when $_AGENT_LOG_FILE is unset, using
#   the SAME formula as agent_log_init (idempotent — events from any shell append
#   to the one canonical file). Calling agent_log_init once per logical run is
#   still recommended (it writes the header + sentinel and resets counters), but
#   logging from a shell that never ran init now appends correctly instead of
#   erroring. No combined "init + log in one shell" round-trip is required.
#
# Functions:
#   agent_log_init    - Create log file, write header entry
#   agent_log_cmd     - Run a command, capture duration and exit code
#   agent_log_event   - Write a manual JSONL entry with label + metadata
#   agent_log_summary - Write summary with totals (commands, failures, time)
#
# Example usage:
#   export AGENT_LOG_DIR=".kaichi/agents/executor/logs"
#   export AGENT_ROLE="executor"
#   export AGENT_SPRINT_TAG="SPRINT1"
#   export AGENT_CARD_ID="abc123"
#   export AGENT_CYCLE="1"
#   source .kaichi/hooks/agent-log.sh
#   agent_log_init
#   agent_log_cmd "git commit -m 'feat: add widget'"
#   agent_log_event "hook-fix" '{"attempt":2}'
#   agent_log_summary
#
# Portability: Uses only POSIX-compatible constructs plus bash SECONDS.
# Tested on MSYS2/Git Bash (Windows) and standard Linux bash.

# Source the shared workspace resolver + directory-creation policy (DD-113).
# agent-log.sh is SOURCED into an agent's own interactive shell (unlike a
# PreToolUse hook process, which is disposable), so a missing library must not
# abort that shell -- this supplies its own degradation arm (the pre-DD-113
# derivation) rather than aborting or assuming the hook-process exit shape
# agent-trace.sh uses.
_AGENT_LOG_LIB_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" 2>/dev/null && pwd)/lib"
if [ -f "$_AGENT_LOG_LIB_DIR/kaichi-hook-input.sh" ]; then
    # shellcheck disable=SC2034
    KAICHI_HOOK_INPUT_SUPPRESS_DEPRECATION=1
    # shellcheck source=lib/kaichi-hook-input.sh disable=SC1091
    . "$_AGENT_LOG_LIB_DIR/kaichi-hook-input.sh"
else
    # Degradation arm: the library is missing. Define the two primitives this
    # script needs -- narrowed per ADR-122 item 2 / DD-117 KDD-2, NOT the
    # pre-DD-113 derivation this used to carry: a missing library degrades to
    # LESS CAPABILITY, never to LOOSER CORRECTNESS. No worktree redirect (the
    # one clause every prior attempt at this rule got wrong); a plain
    # walk-up, stray-checked at every step (KAICHI_STRAY_SUBTREE_RE,
    # duplicated here as a one-line constant rather than sourced);
    # $KAICHI_WORKSPACE still honored unconditionally; $PWD as the last
    # resort, exactly as the real library's own step 3 -- callers refuse on
    # this. _kaichi_ensure_state_dir creates only inside an already-existing
    # `.kaichi/`, matching the real library's no-create rule instead of this
    # arm's old unconditional `mkdir -p` (a direct contradiction of ADR-115
    # Decision clause 1 this record closes).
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
    # unconditionally), so this needs no case analysis over arbitrary path
    # shapes -- only whether the walk found one at all.
    _kaichi_ensure_state_dir() {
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
fi

# Internal state
_AGENT_LOG_FILE=""
_AGENT_LOG_CMD_COUNT=0
_AGENT_LOG_FAIL_COUNT=0
_AGENT_LOG_TOTAL_DURATION=0
_AGENT_LOG_INIT_SECONDS=0

# _agent_log_timestamp - portable ISO 8601 timestamp
# Uses date command; works on GNU and BSD/MSYS2.
_agent_log_timestamp() {
    date -u +"%Y-%m-%dT%H:%M:%SZ" 2>/dev/null || date +"%Y-%m-%dT%H:%M:%S"
}

# _agent_log_derive_path - compute the canonical log-file path from AGENT_* env.
# MUST stay byte-for-byte identical to the path agent_log_init computes for the
# same AGENT_* values, so init and self-init resolve to the same file. Prints
# the absolute path on stdout ONLY on success; returns non-zero and PRINTS
# NOTHING (without aborting the caller) if any required var is unset OR if
# AGENT_LOG_DIR cannot be resolved to an existing directory (DD-113: a declined
# root is a failure, not a path -- this must never fall back to `/`).
#
# A RELATIVE AGENT_LOG_DIR is anchored to the resolved workspace root so a
# profiling run from a linked worktree lands its JSONL in the same repository
# as the sentinel `agent_log_init` points at it from (both delegate to
# _kaichi_workspace_root). An ABSOLUTE AGENT_LOG_DIR is used exactly as given —
# tests/test_agent_log.sh relies on this.
_agent_log_derive_path() {
    local log_dir="${AGENT_LOG_DIR:-}"
    local role="${AGENT_ROLE:-}"
    local sprint="${AGENT_SPRINT_TAG:-}"
    local card_id="${AGENT_CARD_ID:-}"
    local cycle="${AGENT_CYCLE:-}"
    if [ -z "$log_dir" ] || [ -z "$role" ] || [ -z "$sprint" ] || \
       [ -z "$card_id" ] || [ -z "$cycle" ]; then
        return 1
    fi
    case "$log_dir" in
        /*) : ;;  # absolute -- used verbatim
        *) log_dir="$(_kaichi_workspace_root)/$log_dir" ;;
    esac
    _kaichi_ensure_state_dir "$log_dir" || return 1
    printf '%s' "$(cd "$log_dir" && pwd)/${sprint}-${card_id}-${role}-${cycle}.jsonl"
}

# _agent_log_write - append a raw JSON string to the log file.
# Self-heals across stateless Bash tool shells: if $_AGENT_LOG_FILE is empty
# (this shell never ran agent_log_init), re-derive it from the exported AGENT_*
# env so the event still lands in the canonical file instead of erroring.
_agent_log_write() {
    local json_str="$1"
    if [ -z "$_AGENT_LOG_FILE" ]; then
        _AGENT_LOG_FILE="$(_agent_log_derive_path)" || {
            echo "agent-log: cannot resolve log path; AGENT_* env not set" >&2
            return 1
        }
    fi
    echo "$json_str" >> "$_AGENT_LOG_FILE"
}

# _agent_log_escape - escape a string for safe JSON embedding
# Handles backslashes, double quotes, newlines, tabs, carriage returns.
_agent_log_escape() {
    local s="$1"
    s="${s//\\/\\\\}"
    s="${s//\"/\\\"}"
    s="${s//$'\n'/\\n}"
    s="${s//$'\t'/\\t}"
    s="${s//$'\r'/\\r}"
    printf '%s' "$s"
}

# agent_log_init - create log file and write header entry
# Reads from environment: AGENT_LOG_DIR, AGENT_ROLE, AGENT_SPRINT_TAG,
#                          AGENT_CARD_ID, AGENT_CYCLE
agent_log_init() {
    local log_dir="${AGENT_LOG_DIR:?AGENT_LOG_DIR must be set}"
    local role="${AGENT_ROLE:?AGENT_ROLE must be set}"
    local sprint="${AGENT_SPRINT_TAG:?AGENT_SPRINT_TAG must be set}"
    local card_id="${AGENT_CARD_ID:?AGENT_CARD_ID must be set}"
    local cycle="${AGENT_CYCLE:?AGENT_CYCLE must be set}"

    # Reset counters
    _AGENT_LOG_CMD_COUNT=0
    _AGENT_LOG_FAIL_COUNT=0
    _AGENT_LOG_TOTAL_DURATION=0
    _AGENT_LOG_INIT_SECONDS=$SECONDS

    # Set log file path (absolute so hooks can find it from any cwd). Derived
    # via the shared helper so init and stateless-shell self-init always
    # resolve to the same file, and creates its directory only inside an
    # already-existing `.kaichi/` tree (DD-113 Phase 6).
    _AGENT_LOG_FILE="$(_agent_log_derive_path)"
    if [ -z "$_AGENT_LOG_FILE" ]; then
        echo "NOTE: agent-log declined to initialise — AGENT_LOG_DIR ('${log_dir}') has no existing .kaichi/ tree to create under" >&2
        return 1
    fi

    # Write header entry
    local ts
    ts="$(_agent_log_timestamp)"
    _agent_log_write "{\"timestamp\":\"${ts}\",\"operation\":\"init\",\"role\":\"${role}\",\"sprint\":\"${sprint}\",\"card_id\":\"${card_id}\",\"cycle\":${cycle}}"

    # Write sentinel for PostToolUse hook auto-logging. Delegates to the
    # shared workspace resolver (DD-113 Phase 4b) — the sentinel and the log
    # file it points at must land in the SAME repository, which matters from a
    # linked worktree: the hook in .claude/settings.json runs from the main
    # repo, so the sentinel must be there for both sides to agree, and its
    # own directory is only created inside an already-existing `.kaichi/`.
    local main_repo
    main_repo="$(_kaichi_workspace_root)"
    if _kaichi_ensure_state_dir "$main_repo/.kaichi/agents"; then
        echo "$_AGENT_LOG_FILE" > "$main_repo/.kaichi/agents/.active-log"
    fi
}

# agent_log_cmd - run a command, capture duration and exit code, write JSONL
# Args: command string to execute via eval
# Returns: the exit code of the command
agent_log_cmd() {
    local cmd="$1"
    local start_s=$SECONDS
    local exit_code=0

    # Run the command, capturing exit code
    eval "$cmd" || exit_code=$?

    local end_s=$SECONDS
    local duration=$((end_s - start_s))

    # Update counters
    _AGENT_LOG_CMD_COUNT=$((_AGENT_LOG_CMD_COUNT + 1))
    _AGENT_LOG_TOTAL_DURATION=$((_AGENT_LOG_TOTAL_DURATION + duration))
    if [[ "$exit_code" -ne 0 ]]; then
        _AGENT_LOG_FAIL_COUNT=$((_AGENT_LOG_FAIL_COUNT + 1))
    fi

    # Write entry
    local ts escaped_cmd
    ts="$(_agent_log_timestamp)"
    escaped_cmd="$(_agent_log_escape "$cmd")"
    _agent_log_write "{\"timestamp\":\"${ts}\",\"operation\":\"cmd\",\"command\":\"${escaped_cmd}\",\"duration_s\":${duration},\"exit_code\":${exit_code}}"

    return "$exit_code"
}

# agent_log_event - write a manual JSONL entry
# Args:
#   $1 - label (string identifier for the event)
#   $2 - metadata (optional JSON object string, default "{}")
agent_log_event() {
    local label="$1"
    local metadata="$2"
    if [[ -z "$metadata" ]]; then metadata="{}"; fi

    local ts escaped_label
    ts="$(_agent_log_timestamp)"
    escaped_label="$(_agent_log_escape "$label")"
    _agent_log_write "{\"timestamp\":\"${ts}\",\"operation\":\"event\",\"label\":\"${escaped_label}\",\"metadata\":${metadata}}"
}

# agent_log_summary - write summary entry with totals
# Call this at the end of an agent run to record aggregate metrics.
agent_log_summary() {
    local elapsed=$((SECONDS - _AGENT_LOG_INIT_SECONDS))
    local ts
    ts="$(_agent_log_timestamp)"
    _agent_log_write "{\"timestamp\":\"${ts}\",\"operation\":\"summary\",\"total_commands\":${_AGENT_LOG_CMD_COUNT},\"failed_commands\":${_AGENT_LOG_FAIL_COUNT},\"total_duration_s\":${elapsed}}"

    # Clean up sentinel (main repo, not worktree) — same resolver as init.
    local main_repo
    main_repo="$(_kaichi_workspace_root)"
    rm -f "$main_repo/.kaichi/agents/.active-log"
}
