#!/bin/bash
# Post-agent commit guard (ADR-053 Card A) -- PostToolUse:Agent.
#
# Closes the PRD-010 Rev 1 data-loss shape: a subagent dispatched with
# `isolation: "worktree"` writes its output correctly inside its own
# worktree, then exits without committing. `worktree remove --force`
# (or a later `cp`-then-delete recovery by the parent thread) can destroy
# that uncommitted work with no trace. This hook runs after every `Agent`
# tool call and closes the gap in two independent cases:
#
#   Case 1 (auto-commit, default-on, predicated). If the worktree the
#   subagent ran in is dirty AND the fire predicate says the agent likely
#   never committed, auto-commit the worktree's own working tree onto its
#   own branch with a grep-detectable tag in the message. This never
#   touches the parent.
#
#   Case 2 (warn-only, always-on). Scan a configurable set of parent-repo
#   agent-output paths for untracked files and name them loudly on stderr.
#   Never auto-commits in the parent under the default flag -- the parent's
#   working tree is a shared, long-lived surface and an indiscriminate
#   auto-commit there would as often capture unrelated human WIP as it
#   would capture the agent's misplaced output.
#
# Sources the canonical command-input parser library (kaichi-hook-input.sh)
# for JSON field decoding and path normalisation -- no inline
# re-implementation of either.
#
# `worktreePath` resolution: prefers the structured `tool_response.worktreePath`
# field. Falls back to a free-text scan of the tool response only when that
# field is absent, and ONLY fires if the scan finds exactly one candidate --
# zero or more than one is ambiguous, so under parallel dispatch a wrong-agent
# misattribution is impossible by construction: the hook writes a `safe_skip`
# audit row and exits 0 without touching git.
#
# Fire predicate (Case 1) -- ALL of the following must hold:
#   (a) no commit has landed on the worktree branch since it was created.
#       Preferred signal: `tool_response.start_ts` vs. the worktree HEAD's
#       commit time. Fallback (start_ts absent): the worktree branch's git
#       reflog, whose first entry for that branch is the "Created from ..."
#       record `git worktree add` writes. If HEAD's SHA still equals that
#       first reflog SHA, nothing has been committed since creation. This is
#       a reflog-derived comparison, not a marker file written to disk --
#       a hard requirement, so a worktree crash before the marker write can
#       never re-arm the guard incorrectly and no filesystem convention has
#       to be invented and taught.
#   (b) the dirty file list is not entirely `.gitignore`-eligible noise
#       (checked per-file via `git check-ignore`).
#   (c) the kill-switch `KAICHI_POST_AGENT_AUTOCOMMIT_WORKTREE` is not `0`.
#
# Graceful degradation: `set -uo pipefail` (deliberately no `-e`) so a single
# failed `git` call does not abort the hook before Case 2 runs. Every `git`
# call is checked explicitly; a failure produces a stderr advisory and the
# hook continues. This hook is a safety net, not a blocker -- it always
# exits 0 (the one exception is a genuinely corrupt/unreadable stdin
# payload, which also exits 0: there is nothing to act on and nothing to
# block).
#
# Kill switches / promotion knobs (env vars; no bypass sentinel -- this hook
# never blocks anything, so there is nothing to bypass):
#   KAICHI_POST_AGENT_AUTOCOMMIT_WORKTREE=0
#     Disables Case 1 entirely. Case 2's warn-scan still runs.
#   KAICHI_POST_AGENT_AUTOCOMMIT_PARENT=1
#     Promotes Case 2 from warn-only to auto-commit-in-the-parent. Default
#     off. When set, every untracked file the scan names is staged and
#     committed in the parent with the same grep-detectable tag.
#
# Configuration:
#   .kaichi/user_config.json key `post_agent_warn_scan_paths` (array of
#   repo-relative path prefixes) overrides the Case-2 scan list. Default:
#   ["docs/prds/", "docs/adr/", "docs/designs/", ".kaichi/cards/"].

set -uo pipefail

# ---------------------------------------------------------------------------
# Library source -- resolve sibling lib/ deterministically regardless of CWD.
# ---------------------------------------------------------------------------
LIB_DIR="$(cd "$(dirname "$0")" 2>/dev/null && pwd)/lib"
if [ -z "$LIB_DIR" ] || [ ! -f "$LIB_DIR/kaichi-hook-input.sh" ]; then
  echo "post-agent-commit-guard: kaichi-hook-input.sh library not found at $LIB_DIR -- safety net degraded (no auto-commit, no warn-scan) this invocation" >&2
  exit 0
fi
# This hook fires on every Agent call; suppress the library's per-process
# env-deprecation nag here the same way post-bash-log.sh does for Bash calls.
# shellcheck disable=SC2034
KAICHI_HOOK_INPUT_SUPPRESS_DEPRECATION=1
# shellcheck source=lib/kaichi-hook-input.sh disable=SC1091
. "$LIB_DIR/kaichi-hook-input.sh"

kaichi_audit_init "post-agent-commit-guard" "Agent"

PAYLOAD=$(kaichi_read_payload) || exit 0
TOOL_NAME=$(kaichi_decode_tool_name "$PAYLOAD")
kaichi_audit_set_tool "$TOOL_NAME"

# Defensive -- the settings.json matcher restricts invocation to Agent calls,
# but a hand-edited settings file or a future matcher change should not turn
# this into a silent no-op-that-looks-like-a-pass on other tools.
if [ "$TOOL_NAME" != "Agent" ]; then
  exit 0
fi

# ---------------------------------------------------------------------------
# Resolve the parent repository root via the shared resolver (DD-113 Phase
# 4b). A PostToolUse:Agent hook runs in the main/dispatcher session, whose CWD
# is the parent repo -- but resolve explicitly rather than trusting CWD, the
# same defensive posture cwd-pin-check.sh takes. The bare --git-common-dir
# form this replaced was measured to mis-anchor inside a submodule (its common
# dir lives under `.git/modules/<name>`, which is never a workspace); the
# shared resolver's clause (a)/(b) walk handles that case correctly.
# ---------------------------------------------------------------------------
PARENT="$(_kaichi_workspace_root)"

SAFE_SKIP_LOG="$PARENT/.kaichi/audit/post_agent_safe_skips.jsonl"

_safe_skip() {
  local reason="$1"
  local row
  row=$(printf '{"ts":"%s","reason":"%s","tool":"%s"}' \
    "$(_kaichi_timestamp)" "$(_kaichi_json_escape "$reason")" "$(_kaichi_json_escape "$TOOL_NAME")")
  kaichi_audit_append "$SAFE_SKIP_LOG" "$row"
  kaichi_audit_mark_advisory "$reason"
}

# ---------------------------------------------------------------------------
# worktreePath resolution.
#
# Every safe-skip point below sets SKIP_CASE_1=1 rather than exiting -- Case
# 2 (the parent warn-scan) does not depend on worktreePath at all and MUST
# still run when Case 1 cannot safely proceed (see the Case 2 header comment:
# "always runs, independent of Case 1's outcome"). An Agent call with no
# worktree at all (e.g. a non-isolated dispatch) is the common case this
# guards -- it should still get a parent warn-scan, not a silent full skip.
# ---------------------------------------------------------------------------
SKIP_CASE_1=0

WORKTREE_PATH=$(_kaichi_decode_json_field "$PAYLOAD" '.tool_response.worktreePath' 'worktreePath')

if [ -z "$WORKTREE_PATH" ]; then
  # Fall back to a free-text scan of the tool response for a path under the
  # harness's worktree directory. Prefer a dedicated text field when present
  # (content / stdout / result), else scan the whole payload.
  RESPONSE_TEXT=$(_kaichi_decode_json_field "$PAYLOAD" '.tool_response.content' 'content')
  [ -z "$RESPONSE_TEXT" ] && RESPONSE_TEXT=$(_kaichi_decode_json_field "$PAYLOAD" '.tool_response.stdout' 'stdout')
  [ -z "$RESPONSE_TEXT" ] && RESPONSE_TEXT=$(_kaichi_decode_json_field "$PAYLOAD" '.tool_response.result' 'result')
  [ -z "$RESPONSE_TEXT" ] && RESPONSE_TEXT="$PAYLOAD"

  # Trailing char class deliberately excludes `.` -- real worktree directory
  # names (`.claude/worktrees/agent-<hex>` / `worktree-agent-<hex>`) are
  # alnum-and-hyphen only, and including `.` here causes the match to
  # greedily swallow a sentence-ending period in free-text prose (e.g.
  # "...in <path>. All changes were made...").
  MATCHES=$(printf '%s' "$RESPONSE_TEXT" \
    | grep -oE '[^"[:space:]]*\.claude/worktrees/[A-Za-z0-9_-]+' \
    | sort -u || true)
  MATCH_COUNT=0
  if [ -n "$MATCHES" ]; then
    MATCH_COUNT=$(printf '%s\n' "$MATCHES" | grep -c . || true)
  fi

  if [ "$MATCH_COUNT" != "1" ]; then
    _safe_skip "ambiguous_worktree_path_parse:structured_field_absent:free_text_matches=$MATCH_COUNT"
    SKIP_CASE_1=1
  else
    WORKTREE_PATH="$MATCHES"
  fi
fi

if [ "$SKIP_CASE_1" != "1" ]; then
  WORKTREE_PATH=$(kaichi_normalize_path "$WORKTREE_PATH")
  kaichi_audit_set_target "$WORKTREE_PATH"

  if [ ! -d "$WORKTREE_PATH" ]; then
    _safe_skip "worktree_path_not_a_directory:$WORKTREE_PATH"
    SKIP_CASE_1=1
  fi
fi

# ---------------------------------------------------------------------------
# Worktree-set-membership check. Defends against a half-written
# `git worktree add` -- the path may exist (or partially exist) on disk
# without being a complete, usable worktree yet. Rather than let a raw
# `git -C "<path>" status` on an incomplete checkout error or hang, verify
# the path is a registered worktree AND is actually usable before touching
# it. Any failure here is a safe-fail: log and skip Case 1, no git mutation
# in the worktree (Case 2 still runs below).
# ---------------------------------------------------------------------------
if [ "$SKIP_CASE_1" != "1" ]; then
  WT_LIST=$(git -C "$PARENT" worktree list --porcelain 2>/dev/null || true)
  IS_MEMBER=0
  if [ -n "$WT_LIST" ]; then
    while IFS= read -r line; do
      case "$line" in
        "worktree "*)
          entry="${line#worktree }"
          entry="$(kaichi_normalize_path "$entry")"
          if [ "$entry" = "$WORKTREE_PATH" ]; then
            IS_MEMBER=1
          fi
          ;;
      esac
    done <<EOF
$WT_LIST
EOF
  fi

  if [ "$IS_MEMBER" != "1" ]; then
    _safe_skip "worktree_not_registered:$WORKTREE_PATH"
    SKIP_CASE_1=1
  fi
fi

if [ "$SKIP_CASE_1" != "1" ]; then
  if ! git -C "$WORKTREE_PATH" rev-parse --is-inside-work-tree >/dev/null 2>&1; then
    _safe_skip "worktree_not_yet_usable:$WORKTREE_PATH"
    SKIP_CASE_1=1
  fi
fi

# ---------------------------------------------------------------------------
# Case 1 -- auto-commit a dirty worktree, predicated.
# ---------------------------------------------------------------------------
STATUS_PORCELAIN=""
if [ "$SKIP_CASE_1" != "1" ]; then
  STATUS_PORCELAIN=$(git -C "$WORKTREE_PATH" status --porcelain 2>/dev/null || true)
fi

if [ "$SKIP_CASE_1" != "1" ] && [ -n "$STATUS_PORCELAIN" ]; then
  # The fire predicate is evaluated unconditionally -- including when the
  # kill-switch has already decided auto-commit won't happen -- so that a
  # kill-switched operator still gets a loud warning naming the file(s) that
  # would otherwise have been silently lost, rather than no signal at all.
  FIRE_A=0
  START_TS=$(_kaichi_decode_json_field "$PAYLOAD" '.tool_response.start_ts' 'start_ts')
  HEAD_CT=$(git -C "$WORKTREE_PATH" log -1 --format=%ct 2>/dev/null || true)

  if [ -n "$START_TS" ] && [ -n "$HEAD_CT" ]; then
    # start_ts may be seconds or milliseconds since epoch. 13+ digits is
    # the millisecond form (valid until year 2286 in seconds form, so this
    # heuristic is unambiguous for any realistic timestamp).
    START_TS_S="$START_TS"
    case "$START_TS" in
      [0-9][0-9][0-9][0-9][0-9][0-9][0-9][0-9][0-9][0-9][0-9][0-9][0-9]*)
        START_TS_S=$((START_TS / 1000))
        ;;
    esac
    if [ "$HEAD_CT" -lt "$START_TS_S" ] 2>/dev/null; then
      FIRE_A=1
    fi
  else
    # start_ts unavailable -- git-reflog fallback (NOT a created-at-sha
    # marker on disk). The worktree branch's first reflog entry is the
    # "branch: Created from ..." record `git worktree add` writes. If
    # HEAD still equals that SHA, no commit has landed since creation.
    BRANCH=$(git -C "$WORKTREE_PATH" rev-parse --abbrev-ref HEAD 2>/dev/null || true)
    if [ -n "$BRANCH" ]; then
      # `--format=%H` forces the full (non-abbreviated) SHA -- the default
      # `reflog show` output abbreviates, which would never string-equal
      # the full SHA `rev-parse HEAD` returns below.
      CREATE_SHA=$(git -C "$WORKTREE_PATH" reflog show --format=%H "$BRANCH" 2>/dev/null | tail -1)
      CURRENT_SHA=$(git -C "$WORKTREE_PATH" rev-parse HEAD 2>/dev/null || true)
      if [ -n "$CREATE_SHA" ] && [ "$CREATE_SHA" = "$CURRENT_SHA" ]; then
        FIRE_A=1
      fi
    fi
  fi

  FIRE_B=0
  while IFS= read -r status_line; do
    [ -z "$status_line" ] && continue
    file="${status_line:3}"
    # Strip rename arrow / quoting porcelain-v1 sometimes emits.
    file="${file#\"}"
    file="${file%\"}"
    if ! git -C "$WORKTREE_PATH" check-ignore -q -- "$file" 2>/dev/null; then
      FIRE_B=1
      break
    fi
  done <<EOF
$STATUS_PORCELAIN
EOF

  if [ "$FIRE_A" = "1" ] && [ "$FIRE_B" = "1" ]; then
    KILL_SWITCH="${KAICHI_POST_AGENT_AUTOCOMMIT_WORKTREE:-1}"
    if [ "$KILL_SWITCH" != "0" ]; then
      if git -C "$WORKTREE_PATH" add -A >/dev/null 2>&1 \
        && git -C "$WORKTREE_PATH" commit -m "chore(auto): preserve subagent output [post-agent commit guard]" >/dev/null 2>&1; then
        echo "post-agent-commit-guard: auto-committed dirty worktree at $WORKTREE_PATH" >&2
        kaichi_audit_mark_advisory "$WORKTREE_PATH"
      else
        echo "post-agent-commit-guard: auto-commit FAILED for $WORKTREE_PATH -- worktree left uncommitted, inspect manually" >&2
      fi
    else
      # Kill-switch is active but the predicate would otherwise have fired --
      # warn loudly and name every dirty file rather than staying silent.
      echo "WARN: post-agent-commit-guard: KAICHI_POST_AGENT_AUTOCOMMIT_WORKTREE=0 -- dirty, never-committed worktree left untouched at $WORKTREE_PATH" >&2
      while IFS= read -r status_line; do
        [ -z "$status_line" ] && continue
        file="${status_line:3}"
        file="${file#\"}"
        file="${file%\"}"
        echo "  dirty file: $WORKTREE_PATH/$file" >&2
      done <<EOF
$STATUS_PORCELAIN
EOF
      kaichi_audit_mark_advisory "$WORKTREE_PATH"
    fi
  fi
fi

# ---------------------------------------------------------------------------
# Case 2 -- warn-only scan of parent-repo agent-output paths (always runs,
# independent of Case 1's outcome -- `set -uo pipefail` with no `-e` and
# every git call checked explicitly is what guarantees this).
# ---------------------------------------------------------------------------
SCAN_PATHS=()
USER_CONFIG="$PARENT/.kaichi/user_config.json"
if [ -f "$USER_CONFIG" ]; then
  CONFIG_PAYLOAD=$(cat "$USER_CONFIG" 2>/dev/null || true)
  ARRAY_TEXT=$(printf '%s' "$CONFIG_PAYLOAD" \
    | grep -oE '"post_agent_warn_scan_paths"[[:space:]]*:[[:space:]]*\[[^]]*\]' \
    | head -1 || true)
  if [ -n "$ARRAY_TEXT" ]; then
    while IFS= read -r p; do
      [ -n "$p" ] && SCAN_PATHS+=("$p")
    done < <(printf '%s' "$ARRAY_TEXT" | grep -oE '"[^"]*"' | tail -n +2 | sed -e 's/^"//' -e 's/"$//')
  fi
fi
if [ "${#SCAN_PATHS[@]}" -eq 0 ]; then
  SCAN_PATHS=("docs/prds/" "docs/adr/" "docs/designs/" ".kaichi/cards/")
fi

PROMOTE="${KAICHI_POST_AGENT_AUTOCOMMIT_PARENT:-0}"
ANY_WARNED=0

for scan_path in "${SCAN_PATHS[@]}"; do
  # --untracked-files=all: without it, a wholly-untracked directory collapses
  # to one `?? docs/prds/` line and the warning cannot name the individual
  # file(s) inside it.
  UNTRACKED=$(git -C "$PARENT" status --porcelain --untracked-files=all -- "$scan_path" 2>/dev/null | grep '^??' || true)
  [ -z "$UNTRACKED" ] && continue
  while IFS= read -r line; do
    [ -z "$line" ] && continue
    f="${line:3}"
    f="${f#\"}"
    f="${f%\"}"
    echo "WARN: post-agent-commit-guard: untracked agent-output file in parent: $PARENT/$f" >&2
    echo "  Commit, remove, or move it before the next worktree cleanup or cross-worktree file movement." >&2
    ANY_WARNED=1
    if [ "$PROMOTE" = "1" ]; then
      git -C "$PARENT" add -- "$f" >/dev/null 2>&1 || true
    fi
  done <<EOF
$UNTRACKED
EOF
done

if [ "$PROMOTE" = "1" ]; then
  if ! git -C "$PARENT" diff --cached --quiet 2>/dev/null; then
    if git -C "$PARENT" commit -m "chore(auto): preserve subagent output [post-agent commit guard]" >/dev/null 2>&1; then
      echo "post-agent-commit-guard: auto-committed parent WIP (KAICHI_POST_AGENT_AUTOCOMMIT_PARENT=1)" >&2
    else
      echo "post-agent-commit-guard: parent auto-commit FAILED -- files staged but uncommitted" >&2
    fi
  fi
fi

if [ "$ANY_WARNED" = "1" ]; then
  kaichi_audit_mark_advisory "$PARENT"
fi

exit 0
