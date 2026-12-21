#!/usr/bin/env bash
# worktree-provision.sh — harness-neutral worktree provisioning primitive.
#
# Forks a worktree branch `worktree-<name>` from the PARENT repository's current
# local HEAD and adds a git worktree for it under a base directory. Prints ONLY
# the absolute worktree path on stdout; all diagnostics go to stderr.
#
# Why this exists: the fork-from-current-HEAD + crash-recovery branch-reuse
# logic used to live inline in the Claude-only `worktree-create.sh`, welded to
# `.claude/worktrees`. The Hermes dispatcher needs the same battle-tested
# primitive under a different base dir (`.worktrees`). This helper is the one
# shared implementation both harnesses call; the base directory is the only
# per-harness knob.
#
# Fork-from-HEAD (not origin/main) is the whole point — see the parity note in
# worktree-create.sh and https://github.com/anthropics/claude-code/issues/27876.
#
# The parent repo is resolved with the ADR-051 parent-pin form
# (`dirname "$(git rev-parse --path-format=absolute --git-common-dir)"`) so the
# fork always targets the parent repository's HEAD even when this helper is
# invoked from inside a worktree subdirectory (the Hermes dispatcher case). Do
# NOT substitute `--show-toplevel`: from within a worktree that resolves to the
# worktree, not the parent, and the fork would target the wrong ref.
#
# Usage:
#   worktree-provision.sh <name> [--base <dir>]
#
#   <name>        worktree slug (e.g. "agent-a1b2c3d4"); the branch created is
#                 `worktree-<name>`.
#   --base <dir>  base directory under which the worktree dir is created. A
#                 relative dir is resolved against the parent repo root; an
#                 absolute dir is used as-is. Default: .claude/worktrees
#
# stdout  absolute filesystem path of the created (or reused) worktree — ONLY.
# stderr  diagnostics.
# Exits non-zero on any failure.

set -euo pipefail

NAME=""
BASE=".claude/worktrees"

while [[ $# -gt 0 ]]; do
  case "$1" in
    --base)
      if [[ $# -lt 2 ]]; then
        echo "worktree-provision: --base requires an argument" >&2
        exit 1
      fi
      BASE="$2"
      shift 2
      ;;
    --base=*)
      BASE="${1#--base=}"
      shift
      ;;
    -*)
      echo "worktree-provision: unknown option '$1'" >&2
      exit 1
      ;;
    *)
      if [[ -n "$NAME" ]]; then
        echo "worktree-provision: unexpected extra argument '$1'" >&2
        exit 1
      fi
      NAME="$1"
      shift
      ;;
  esac
done

if [[ -z "$NAME" ]]; then
  echo "worktree-provision: missing required <name> argument" >&2
  echo "usage: worktree-provision.sh <name> [--base <dir>]" >&2
  exit 1
fi

# Resolve the parent repository root (ADR-051 parent-pin). Using
# --git-common-dir (not --show-toplevel) keeps this pinned to the parent repo
# even when the invoking CWD has drifted into a worktree subdirectory. The
# absolute path form is host-native (e.g. C:/... on Windows), so the path we
# echo on stdout is always one the platform can stat().
COMMON_DIR="$(git rev-parse --path-format=absolute --git-common-dir)"
PARENT="$(dirname "$COMMON_DIR")"

# Resolve the base directory: relative bases hang off the parent repo root;
# an absolute base is honoured as given.
if [[ "$BASE" = /* || "$BASE" =~ ^[A-Za-z]:[/\\] ]]; then
  BASE_DIR="$BASE"
else
  BASE_DIR="$PARENT/$BASE"
fi

WORKTREE_PATH="$BASE_DIR/$NAME"
BRANCH_NAME="worktree-$NAME"

# Always branch from the parent repo's current HEAD — that's the whole point of
# this helper. Resolve it before any fetch so the fork is tied to the caller's
# intent, not the remote.
BASE_REF="$(git -C "$PARENT" rev-parse HEAD)"
BASE_BRANCH="$(git -C "$PARENT" rev-parse --abbrev-ref HEAD)"

echo "worktree-provision: name=$NAME base=$BASE_BRANCH ($BASE_REF) path=$WORKTREE_PATH" >&2

mkdir -p "$(dirname "$WORKTREE_PATH")"

if git -C "$PARENT" show-ref --verify --quiet "refs/heads/$BRANCH_NAME"; then
  # Branch already exists — reuse it. This supports the dispatcher's recovery
  # paths after a crashed session.
  git -C "$PARENT" worktree add "$WORKTREE_PATH" "$BRANCH_NAME" >&2
else
  git -C "$PARENT" worktree add -b "$BRANCH_NAME" "$WORKTREE_PATH" "$BASE_REF" >&2
fi

# stdout must be ONLY the absolute path. Native path separators for the OS.
printf '%s' "$WORKTREE_PATH"
