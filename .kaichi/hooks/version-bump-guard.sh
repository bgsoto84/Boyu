#!/bin/bash
# Version-bump guard -- git pre-commit hook.
#
# Enforcement half of the release-cycle-versioning decision (ADR-084): the
# public version is a RELEASE-MANAGED, DERIVED act. release-please computes and
# writes it from Conventional Commits on a human-merged Release PR; nobody hand-
# bumps it. This hook blocks a staged change to either COMMITTED version string
# outside a sanctioned release context.
#
#   Guards:
#     pyproject.toml   [project].version        (the single hand-writable string)
#     .cz.toml         [tool.commitizen].version (machine-managed by release-please)
#
#   Sanctioned contexts (effectiveness order -- design "Version guard hook", S2):
#     PRIMARY -- current branch matches  release-please--*  : the local-commit
#                path a human uses when finalizing a Release PR release-please
#                raised.
#     PRIMARY -- KAICHI_ALLOW_VERSION_BUMP=1 in the env : the sanctioned one-off
#                (the v0.1.0 baseline cut, a conflict resolution). Audited to
#                .kaichi/audit/version_bumps.jsonl, mirroring ADR-045's
#                direct_edits.jsonl block-with-audited-bypass pattern.
#     belt-and-suspenders -- commit author == the release-please bot identity.
#                INERT on the local path: release-please commits via the GitHub
#                API and therefore never triggers a LOCAL pre-commit hook. This
#                branch exists only to no-op a bot-authored commit if this guard
#                is ever run server-side; it fires on nothing locally.
#
# Scope honesty (S2a): this hook guards EXACTLY the two committed version
# strings. Its pre-commit `files:` scope is `^(pyproject\.toml|\.cz\.toml)$`. It
# does NOT guard the derived scaffold token or the golden fixture -- those are
# regenerated, not hand-authored, surfaces, and the golden's own
# characterization test catches token drift. Narrowing the claim keeps it
# honest rather than implying a protection the `files:` scope never fires on.
#
# Honest tripwire (like cwd-pin-check.sh): this catches the *reflexive* hand-
# bump, not a determined evader. The durable control is release-please owning
# the write plus CI/manifest reconciliation.
#
# Invocation: pre-commit runs this with `language: system` and the matching
# staged files as positional arguments ($@). Because pre-commit only invokes it
# when a scoped file is staged AND this hook inspects `git diff --cached` for a
# change to the version LINE specifically, an edit that touches pyproject.toml
# but not the version line passes untouched.
#
# Env-var propagation note: unlike Claude Code PreToolUse hooks (where inline
# `VAR=1 <cmd>` does NOT reach the hook subprocess), a git pre-commit hook
# inherits the environment of the `git commit` process, so
# `KAICHI_ALLOW_VERSION_BUMP=1 git commit ...` reaches this hook as advertised.
#
# Portability: bash + git + grep + sed + date only (no jq), MSYS2/Git Bash
# compatible.

set -u

# ---------------------------------------------------------------------------
# Source the shared library for the workspace resolver, JSON escaping and the
# canonical handle reader (DD-113 Phase 4c). A missing library never changes
# this guard's block/allow VERDICT -- that is computed entirely below and does
# not depend on library presence -- it only degrades the audit write, which is
# already best-effort.
# ---------------------------------------------------------------------------
_VBG_LIB_DIR="$(cd "$(dirname "$0")" 2>/dev/null && pwd)/lib"
_VBG_LIB_AVAILABLE=0
if [ -f "$_VBG_LIB_DIR/kaichi-hook-input.sh" ]; then
  # shellcheck disable=SC2034
  KAICHI_HOOK_INPUT_SUPPRESS_DEPRECATION=1
  # shellcheck source=lib/kaichi-hook-input.sh disable=SC1091
  . "$_VBG_LIB_DIR/kaichi-hook-input.sh"
  _VBG_LIB_AVAILABLE=1
fi

# The resolved audit-file path, for display in the messages below. A
# function that PRINTS rather than a variable that is ASSIGNED the literal:
# this is message text only (never the block/allow decision, and never
# consumed by mkdir/cat/find/append), the same non-site shape as any other
# stderr line naming a location (DD-113 Phase 7).
_vbg_audit_file_display() {
  if [ "$_VBG_LIB_AVAILABLE" = "1" ]; then
    printf '%s' "$(_kaichi_workspace_root)/.kaichi/audit/version_bumps.jsonl"
  else
    printf '%s' ".kaichi/audit/version_bumps.jsonl"
  fi
}

# ---------------------------------------------------------------------------
# Audit ledger writer. Mirrors .kaichi/audit/direct_edits.jsonl (ADR-045):
# append-only JSONL, best-effort (a write failure never blocks an allowed
# commit). The hook is the only sanctioned writer. Resolves the workspace root
# through the shared library (DD-113 Phase 4c) so a commit made from a linked
# worktree lands its row in the PARENT's .kaichi/audit/ rather than stranding
# it in the worktree's own untracked (and gitignored, ADR-068) copy, and
# creates no `.kaichi/` tree that did not already exist (Phase 6).
# ---------------------------------------------------------------------------
_write_audit_entry() {
  local files="$1"
  if [ "$_VBG_LIB_AVAILABLE" != "1" ]; then
    return 0
  fi
  local audit_dir
  audit_dir="$(_kaichi_workspace_root)/.kaichi/audit"
  local audit_file="$audit_dir/version_bumps.jsonl"
  local ts handle branch
  ts=$(date -u +"%Y-%m-%dT%H:%M:%SZ" 2>/dev/null || date +"%Y-%m-%dT%H:%M:%S")
  branch=$(git rev-parse --abbrev-ref HEAD 2>/dev/null || echo "unknown")
  handle="$(_kaichi_handle)"
  if ! _kaichi_ensure_state_dir "$audit_dir"; then
    echo "NOTE: version-bump-guard declined to write the audit row — no existing .kaichi/ tree at $audit_dir" >&2
    return 0
  fi
  printf '{"timestamp":"%s","event":"version_bump_bypass","reason":"KAICHI_ALLOW_VERSION_BUMP=1","files":"%s","branch":"%s","handle":"%s"}\n' \
    "$(_kaichi_json_escape "$ts")" \
    "$(_kaichi_json_escape "${files# }")" \
    "$(_kaichi_json_escape "$branch")" \
    "$(_kaichi_json_escape "$handle")" \
    >> "$audit_file" 2>/dev/null || true
}

# ---------------------------------------------------------------------------
# Staged version-line change detection.
#
# A staged change to the version line shows up in `git diff --cached` as a
# +/- line whose content (after the one-char diff marker, plus any leading
# indentation) begins with `version` followed by optional whitespace and `=`.
# Anchoring on `^[+-][[:space:]]*version[[:space:]]*=` distinguishes the real
# `version = "..."` key from `target-version`, `python_version`, `minversion`,
# `requires-python`, `tag_format`, etc. (none of which begin with the token
# `version`), and from the `+++ `/`--- ` file headers (whose next char is
# `+`/`-`, not `v`). The leading `[[:space:]]*` catches an indented TOML key
# (a formatter that writes `    version = …` under its table) that a
# marker-flush anchor would silently let through. -U0 keeps the diff to changed
# lines.
# ---------------------------------------------------------------------------
_VERSION_LINE_RE='^[+-][[:space:]]*version[[:space:]]*='

_has_staged_version_change() {
  local path="$1"
  [ -f "$path" ] || return 1
  git diff --cached --no-color -U0 -- "$path" 2>/dev/null \
    | grep -Eq "$_VERSION_LINE_RE"
}

# ---------------------------------------------------------------------------
# Collect the scoped files whose staged diff changes the version line. The
# `files:` regex already filters $@ to pyproject.toml / .cz.toml, but we re-match
# defensively (basename form) so a direct invocation is well-behaved too.
# ---------------------------------------------------------------------------
CHANGED=""
for f in "$@"; do
  case "$f" in
    pyproject.toml|.cz.toml|*/pyproject.toml|*/.cz.toml)
      if _has_staged_version_change "$f"; then
        CHANGED="$CHANGED $f"
      fi
      ;;
  esac
done

# No staged version-line change -> nothing to guard.
if [ -z "${CHANGED# }" ]; then
  exit 0
fi

# ---------------------------------------------------------------------------
# Sanctioned-context allowlist (effectiveness order).
# ---------------------------------------------------------------------------

# PRIMARY 1 -- release-please Release-PR branch.
BRANCH=$(git rev-parse --abbrev-ref HEAD 2>/dev/null || echo "")
case "$BRANCH" in
  release-please--*)
    exit 0
    ;;
esac

# PRIMARY 2 -- audited env-sentinel bypass (the sanctioned one-off).
if [ "${KAICHI_ALLOW_VERSION_BUMP:-}" = "1" ]; then
  _write_audit_entry "$CHANGED"
  echo "version-bump-guard: KAICHI_ALLOW_VERSION_BUMP=1 -- version bump ALLOWED and audited to $(_vbg_audit_file_display) (${CHANGED# })." >&2
  exit 0
fi

# belt-and-suspenders (INERT locally) -- release-please bot author. release-please
# commits via the GitHub API and never triggers a local pre-commit hook, so this
# fires on nothing locally; it only no-ops a bot-authored commit if this guard is
# ever run server-side.
AUTHOR_IDENT=$(git var GIT_AUTHOR_IDENT 2>/dev/null || echo "")
case "$AUTHOR_IDENT" in
  *release-please*|*'[bot]'*)
    exit 0
    ;;
esac

# ---------------------------------------------------------------------------
# Otherwise -- BLOCK with a teaching message.
# ---------------------------------------------------------------------------
{
  echo "BLOCKED: version-bump-guard -- refusing to commit a hand-edited version string."
  echo ""
  echo "Changed version file(s): ${CHANGED# }"
  echo ""
  echo "The public version is release-managed. release-please computes and writes it"
  echo "(pyproject.toml [project].version, mirrored to .cz.toml [tool.commitizen].version)"
  echo "from Conventional Commits on a human-merged Release PR. Agents and humans must"
  echo "NEVER hand-bump the version."
  echo ""
  echo "If this is a legitimate one-off (the baseline cut, a Release-PR finalization,"
  echo "or a conflict resolution), use the sanctioned, audited bypass:"
  echo ""
  echo "    KAICHI_ALLOW_VERSION_BUMP=1 git commit ..."
  echo ""
  echo "...or finalize the bump on the release-please--* Release-PR branch (allowed by"
  echo "default). The bypass is logged to $(_vbg_audit_file_display)."
} >&2
exit 1
