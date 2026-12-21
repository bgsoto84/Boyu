#!/bin/bash
# Worktree write-target guard (ADR-053 Decision item 2, Card B) —
# PreToolUse hook on Write|Edit|MultiEdit|PowerShell|NotebookEdit.
#
# Motivation (ADR-053 Failure 1, feedback gj5624 / 4p5rx3): a subagent
# dispatched with `isolation: "worktree"` calls `Write` with an absolute
# `file_path` that — through a typo or a hallucination — resolves to the
# PARENT repo's filesystem instead of the worktree's. Bash CWD is
# harness-pinned to the worktree on every tool call; `Write`/`Edit`
# `file_path` is NOT symmetrically pinned. The worktree branch ends up with
# zero commits and the misdirected file sits untracked in the parent, where
# a later `cp` from another agent silently overwrites it (PRD-010 Rev 1 was
# unrecoverable this way). This hook closes that gap at write time.
#
# Algorithm:
#   1. Decode tool_name; dispatch via the shared library's tool-name table
#      (file_path-bearing: Write/Edit/MultiEdit/NotebookEdit; command-
#      bearing: PowerShell; anything else: discovery -> exit 0).
#   2. Worktree-set-membership via `git worktree list --porcelain` (NOT a
#      `^worktree-agent-` branch-name regex, which would break the instant
#      Claude Code renames its worktree-branch prefix). Resolve the current
#      branch from this hook process's own CWD (harness-pinned, same as any
#      other PreToolUse subprocess), find that branch's entry in the parent
#      repo's worktree list, and ask "is that entry's path under
#      `.claude/worktrees/`?". Any ambiguity here (git call fails, no
#      matching entry — e.g., a `git worktree add` still mid-flight, or the
#      branch isn't checked out anywhere) fails OPEN: exit 0. This hook only
#      has an opinion about worktree-isolated sessions; if it cannot
#      positively confirm one, there is nothing safe to enforce.
#   3. Out-of-scope branches (parent `sprint/<tag>`, `main`, non-worktree
#      dispatch) exit 0 WITHOUT inspecting file_path at all.
#   4. In scope: an absolute file_path (POSIX, MSYS-mount, or Windows
#      colon-drive form) that does not resolve under the worktree root is
#      rejected (exit 2) with a BLOCKED: message naming both the actual
#      target and the expected prefix. A relative file_path passes through
#      unconditionally — the harness already pins the resolution CWD.
#      PowerShell command text is scanned best-effort for a known
#      write-cmdlet plus a Windows-drive-form absolute path argument; full
#      PowerShell tokenisation (splatting, variables, pipelines) is out of
#      scope, matching the sibling ADR-045 hook's PowerShell coverage.
#
# Cross-platform path comparison: `kaichi_normalize_path` (shared library)
# converts backslashes to forward slashes AND a leading Windows colon-drive
# form to lowercased Git-Bash MSYS mount form, so `C:/`, `C:\`, `/c/`, and
# `//c/` variants of the SAME path all normalise identically. This hook does
# no path string manipulation beyond `case`-statement prefix checks against
# the normalised strings.
#
# Bypass: mcp__kaichi__allow_hook_bypass_once(hook_name="worktree-write-guard",
# target=<normalised path>, reason="...") writes a single-use sentinel under
# .kaichi/audit/bypasses/ that this hook consumes atomically on its next
# matching firing (kaichi_check_bypass_sentinel, shared with every other
# ADR-054 hook). No env-var bypass exists — Claude Code does not propagate
# Bash-tool env vars to the PreToolUse hook subprocess (feedback v54m4p).
#
# Settings wiring (which tool calls actually reach this script) is out of
# scope for this card — see SCAFREL2:3.

set -u

LIB_DIR="$(cd "$(dirname "$0")" && pwd)/lib"
# shellcheck source=lib/kaichi-hook-input.sh disable=SC1091
. "$LIB_DIR/kaichi-hook-input.sh"

# Wire up hook-invocation audit. The EXIT trap installed here emits exactly
# one row to .kaichi/audit/hook_invocations.jsonl per invocation, regardless
# of which exit path the hook takes (SCAFREL1/bgv98b).
kaichi_audit_init "worktree-write-guard" ""

PAYLOAD=$(kaichi_read_payload) || exit 0
TOOL_NAME=$(kaichi_decode_tool_name "$PAYLOAD")
kaichi_audit_set_tool "$TOOL_NAME"

DISPATCH=$(kaichi_classify_tool_dispatch "$TOOL_NAME")

if [ "$DISPATCH" != "file_path" ] && [ "$DISPATCH" != "command" ]; then
  exit 0
fi

# ---------------------------------------------------------------------------
# Worktree-set-membership detection (AC1/AC2/AC7).
# ---------------------------------------------------------------------------

# Resolve the parent repository from this process's own CWD. Read-class git,
# unpinned — the failure mode of a wrong read here is "cannot determine
# scope" (handled below as fail-open), never a silent wrong-target write.
PARENT_GIT_COMMON_DIR=$(git rev-parse --path-format=absolute --git-common-dir 2>/dev/null) || PARENT_GIT_COMMON_DIR=""
if [ -z "$PARENT_GIT_COMMON_DIR" ]; then
  # Not inside a git repo (or git unavailable) at all -- nothing to enforce.
  exit 0
fi
PARENT_DIR=$(dirname "$PARENT_GIT_COMMON_DIR")

CURRENT_BRANCH=$(git symbolic-ref --quiet --short HEAD 2>/dev/null) || CURRENT_BRANCH=""
if [ -z "$CURRENT_BRANCH" ] || [ "$CURRENT_BRANCH" = "HEAD" ]; then
  # Detached HEAD or unresolvable -- cannot identify "the current branch's
  # worktree", so cannot confirm membership. Fail open.
  #
  # `symbolic-ref` (not `rev-parse --abbrev-ref`) deliberately: it reads the
  # HEAD ref pointer itself rather than resolving it to a commit, so it
  # still returns the branch name on an unborn HEAD (a linked worktree
  # whose branch has zero commits yet -- an ordinary state, not a
  # corrupted one). `rev-parse --abbrev-ref HEAD` fails there identically
  # to a genuine detached HEAD (exit 128), which used to make this fail-open
  # branch wrongly swallow the unborn case too.
  exit 0
fi

WORKTREE_LIST=$(git -C "$PARENT_DIR" worktree list --porcelain 2>/dev/null) || WORKTREE_LIST=""
if [ -z "$WORKTREE_LIST" ]; then
  exit 0
fi

# Parse the porcelain format (blocks separated by a blank line; each block
# opens with `worktree <path>` and may carry `HEAD <sha>`, `branch
# refs/heads/<name>`, `bare`, `detached`, `locked [<reason>]`,
# `prunable [<reason>]`). We only need `worktree` + `branch`; every other
# line is ignored, which keeps this tolerant of a half-written
# `git worktree add` (a partial entry with no `branch` line yet simply never
# matches CURRENT_BRANCH below, and the guard falls through to fail-open).
MATCHED_WT_PATH=""
_cur_path=""
while IFS= read -r _line || [ -n "$_line" ]; do
  case "$_line" in
    "worktree "*)
      _cur_path="${_line#worktree }"
      ;;
    "branch "*)
      _cur_branch="${_line#branch }"
      _cur_branch="${_cur_branch#refs/heads/}"
      if [ -n "$_cur_path" ] && [ "$_cur_branch" = "$CURRENT_BRANCH" ]; then
        MATCHED_WT_PATH="$_cur_path"
      fi
      ;;
    "")
      _cur_path=""
      ;;
    *)
      ;;
  esac
done <<< "$WORKTREE_LIST"

if [ -z "$MATCHED_WT_PATH" ]; then
  # This branch has no confirmed worktree entry (still being created, or the
  # listing failed to include it for any other reason). Fail open.
  exit 0
fi

NORM_WT=$(kaichi_normalize_path "$MATCHED_WT_PATH")
case "$NORM_WT" in
  */.claude/worktrees/*)
    ;;
  *)
    # Out-of-scope branch (parent sprint/<tag>, main, ...). Exit WITHOUT
    # inspecting file_path at all (AC2).
    exit 0
    ;;
esac

# ---------------------------------------------------------------------------
# Shared block-message composer.
# ---------------------------------------------------------------------------
_emit_worktree_block() {
  local tool="$1" raw_target="$2" norm_target="$3" refusal_line="${4:-}"
  kaichi_audit_mark_block "$norm_target"
  local message
  message=$(
    echo "BLOCKED: write target is outside the active worktree."
    echo "  Tool: $tool"
    echo "  file_path: $raw_target"
    echo "  Expected prefix: $MATCHED_WT_PATH"
    if [ -n "$refusal_line" ]; then
      echo "  $refusal_line"
    fi
    echo "Use a relative path or rewrite the absolute path under the worktree root."
    echo ""
    echo "To allow a one-off write to the parent (e.g., kaichi-state-mediated"
    echo "card write), call mcp__kaichi__allow_hook_bypass_once(hook_name=\"worktree-write-guard\", target=\"$norm_target\", reason=\"...\")."
  )
  kaichi_block_exit "$message"
}

# ---------------------------------------------------------------------------
# Write / Edit / MultiEdit / NotebookEdit — classify the decoded file_path.
# ---------------------------------------------------------------------------
if [ "$DISPATCH" = "file_path" ]; then
  FILE_PATH=$(kaichi_decode_file_path "$PAYLOAD")
  [ -z "$FILE_PATH" ] && exit 0

  # Relative paths pass through unconditionally -- the harness already pins
  # the resolution CWD to the worktree (AC4). Absolute forms: POSIX/MSYS
  # (`/...`) or Windows colon-drive (`C:...`).
  case "$FILE_PATH" in
    /*|[A-Za-z]:*)
      ;;
    *)
      exit 0
      ;;
  esac

  NORM_FILE=$(kaichi_normalize_path "$FILE_PATH")
  case "$NORM_FILE" in
    "$NORM_WT"/*|"$NORM_WT")
      exit 0
      ;;
  esac

  SENTINEL_ID=$(kaichi_check_bypass_sentinel "worktree-write-guard" "$NORM_FILE")
  BYPASS_RC=$?
  if [ "$BYPASS_RC" = "0" ]; then
    kaichi_audit_consumed_append "$SENTINEL_ID" "worktree-write-guard" "$NORM_FILE"
    kaichi_audit_mark_bypass "$SENTINEL_ID" "$NORM_FILE"
    exit 0
  fi

  BYPASS_REFUSAL_LINE=$(kaichi_bypass_refusal_line "$BYPASS_RC" "worktree-write-guard" "$NORM_FILE")
  _emit_worktree_block "$TOOL_NAME" "$FILE_PATH" "$NORM_FILE" "$BYPASS_REFUSAL_LINE"
fi

# ---------------------------------------------------------------------------
# PowerShell -- best-effort command-text scan. Full PowerShell tokenisation
# (splatting, variables, pipelines) is out of scope, matching the
# proportionate coverage the sibling ADR-045 hook gives PowerShell payloads.
# Only fires when a known write cmdlet is present, to avoid false-positives
# on read-only commands (Get-Content, Test-Path, ...).
# ---------------------------------------------------------------------------
if [ "$DISPATCH" = "command" ]; then
  COMMAND=$(kaichi_decode_command "$PAYLOAD")
  [ -z "$COMMAND" ] && exit 0

  if printf '%s' "$COMMAND" | grep -qiE '\b(Set-Content|Out-File|Add-Content|New-Item|Move-Item|Copy-Item)\b'; then
    while IFS= read -r CAND; do
      [ -z "$CAND" ] && continue
      NORM_CAND=$(kaichi_normalize_path "$CAND")
      case "$NORM_CAND" in
        "$NORM_WT"/*|"$NORM_WT")
          continue
          ;;
      esac
      SENTINEL_ID=$(kaichi_check_bypass_sentinel "worktree-write-guard" "$NORM_CAND")
      BYPASS_RC=$?
      if [ "$BYPASS_RC" = "0" ]; then
        kaichi_audit_consumed_append "$SENTINEL_ID" "worktree-write-guard" "$NORM_CAND"
        kaichi_audit_mark_bypass "$SENTINEL_ID" "$NORM_CAND"
        exit 0
      fi
      BYPASS_REFUSAL_LINE=$(kaichi_bypass_refusal_line "$BYPASS_RC" "worktree-write-guard" "$NORM_CAND")
      _emit_worktree_block "$TOOL_NAME" "$CAND" "$NORM_CAND" "$BYPASS_REFUSAL_LINE"
    done < <(printf '%s' "$COMMAND" | grep -oiE '[A-Za-z]:[\\/][^"'"'"'[:space:];|&]*')
  fi
fi

exit 0
