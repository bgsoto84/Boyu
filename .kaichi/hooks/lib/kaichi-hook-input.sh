#!/bin/bash
# kaichi-hook-input.sh — canonical command-input parser library for kaichi
# PreToolUse hooks (ADR-054 §Decision 1).
#
# All kaichi hooks source this library to share a single implementation of
# JSON decoding, command tokenisation, path classification, bypass-sentinel
# handling, and audit logging. Every per-hook re-derivation of these
# primitives over the last four months has shipped with a bug; the library
# is the structural answer (ADR-054 Rationale §4).
#
# Source it from each hook with:
#
#     LIB_DIR="$(cd "$(dirname "$0")" && pwd)/lib"
#     # shellcheck source=lib/kaichi-hook-input.sh
#     . "$LIB_DIR/kaichi-hook-input.sh"
#
# Dependencies: pure bash + standard utilities (grep, sed, awk, head, date,
# mkdir, printf). jq is *preferred* for JSON decoding but optional; the
# library falls back to a pure-bash sed extractor for the three fields
# hooks need (`tool_name`, `tool_input.file_path`, `tool_input.command`).
# Python is INTENTIONALLY NOT in the decode chain — every PreToolUse hook
# spawns a fresh subshell, so an in-process interpreter cache is meaningless
# across invocations, and on Windows Git Bash a python spawn carries
# ~13s/call cold-start (whether or not the Microsoft Store stub is bypassed)
# which pushes per-hook wall-time over the test harness's 20s subprocess
# bound. See xosv96 cycle-2 closure for the full rationale.
#
# Cross-platform: tested on Linux, macOS, and Windows Git Bash (MSYS2).
# Audit-log atomicity on Windows/NTFS uses `flock` if available, otherwise
# falls back to per-process JSONL files merged by a background pass.
#
# Public functions:
#   _kaichi_workspace_root             — the single answer to "which workspace am
#                                        I in"; every durable-state site in this
#                                        library and in the hooks that surround it
#                                        delegates to this rather than deriving its
#                                        own answer (DD-113).
#   kaichi_read_payload                — read stdin to a variable; normalise CRLF.
#   kaichi_decode_file_path PAYLOAD    — extract tool_input.file_path (decoded).
#   kaichi_decode_command PAYLOAD      — extract tool_input.command (decoded).
#   kaichi_decode_tool_name PAYLOAD    — extract tool_name.
#   kaichi_tokenize_command COMMAND    — NUL-separated tokens with quote/heredoc masking.
#   kaichi_first_command_token COMMAND — first command token of each pipeline segment.
#   kaichi_mask_command_text COMMAND   — masked command text (heredoc bodies, single/double/double-quoted strings, $(...) and backticks replaced with placeholders) preserving structure for downstream regex scans.
#   kaichi_normalize_path PATH         — canonicalise separators to forward-slash.
#   kaichi_classify_protected_path PATH — emit "hard"/"soft"/"unprotected".
#   kaichi_classify_git_subcommand SUBCMD — emit "read"/"meta"/"write".
#   kaichi_classify_tool_dispatch TOOL_NAME — emit "file_path"/"command"/"discovery".
#   kaichi_check_bypass_sentinel HOOK TARGET — checks/consumes a bypass sentinel.
#                                        Returns 0 (consumed, stdout=basename), 1 (no
#                                        store), 2 (no match, incl. a pass lost to a
#                                        racer), or 3 (clock unavailable). Stdout is
#                                        byte-empty on every non-zero return. STDOUT HAS
#                                        TWO OWNERS — the capture-form call sites and,
#                                        under KAICHI_HARNESS=hermes, the block channel —
#                                        so never redirect its stderr into stdout.
#   kaichi_bypass_refusal_line CODE HOOK TARGET — pure formatter: the one line
#                                        distinguishing the check function's non-zero
#                                        return codes, for the caller to fold into the
#                                        message it hands kaichi_block_exit. ALWAYS CALL
#                                        INSIDE $( ) — a bare call shares the same
#                                        two-owners hazard as the check function's stdout.
#   kaichi_audit_append FILE JSON_ROW  — append JSONL row with concurrency guard + 100MiB rotation.
#   kaichi_audit_invocation_append HOOK TOOL CLASS TARGET [SENTINEL_ID] [EXIT_CODE] — canonical
#                                        hook-invocation row; carries "reason" from the consumed
#                                        sentinel only where SENTINEL_ID names one (DD-113 D6).
#   kaichi_audit_consumed_append SENTINEL_ID HOOK PATH — sentinel-consume audit; copies
#                                        reason/agent_handle from the consumed sentinel rather
#                                        than re-deriving them (DD-113 D6). Both appenders apply
#                                        a composition-time per-field byte budget to every
#                                        variable-length field (target, reason) before the row is
#                                        assembled, so what reaches `_kaichi_atomic_append` already
#                                        parses as JSON (DD-113 D9) — see `_kaichi_bound_field`.
#   kaichi_harness                     — active harness name (${KAICHI_HARNESS:-claude}).
#   kaichi_project_dir                 — neutral project-dir anchor (KAICHI_PROJECT_DIR→CLAUDE_PROJECT_DIR→$PWD).
#   kaichi_block_exit MESSAGE          — harness-parametric block: Claude stderr+exit2, Hermes stdout-JSON+exit0.
#   kaichi_emit_block REASON PATH MCP_SUGGESTION  — compose+route through kaichi_block_exit.
#   kaichi_emit_advisory REASON PATH   — stderr warn (no exit).
#   kaichi_emit_env_deprecation        — DEPRECATED warning for legacy
#                                        env-var bypasses (ADR-054). Fires
#                                        automatically on library load;
#                                        suppress with
#                                        KAICHI_HOOK_INPUT_SUPPRESS_DEPRECATION=1.
#
# Library version (for self-test handshake):
# shellcheck disable=SC2034  # read by the external self-test handshake, not by this library
KAICHI_HOOK_INPUT_LIB_VERSION="0.1.0"

# Idempotent guard. Hooks may source the library in nested calls
# (e.g., hook → helper script → hook). Re-sourcing is harmless but the guard
# documents the contract.
if [ -n "${_KAICHI_HOOK_INPUT_SOURCED:-}" ]; then
  return 0 2>/dev/null || true
fi
_KAICHI_HOOK_INPUT_SOURCED=1

# ---------------------------------------------------------------------------
# Classification regexes (single source of truth — ADR-045 + ADR-051)
# ---------------------------------------------------------------------------

# Hard-protected (block direct writes). Inbox is INTENTIONALLY OMITTED
# (closes nf9oid Issue 1 — see ADR-054 §Out of scope item that pulls the
# correction inside this refactor). Inbox files are written by the
# dispatcher and the agent's own runtime; treating them as hard-protected
# blocks legitimate executor close-out. ADR-034 reconciliation handles the
# longer-term inbox/audit story.
#
# Hard set: cards/ (incl. archive subdir), roadmap/, audit/, forge.yaml.
#
# `forge.yaml` is the repository declaration: an agent that writes `side: fork`
# into it self-grants a forge permission that then travels to every clone and
# every CI checkout. Its alternative is anchored (`.kaichi/`-rooted and `$`-
# terminated) like every other alternative here, so a `forge.yaml` elsewhere in
# the tree, a fixture workspace copy, or a `forge.yaml.bak` is NOT matched — a
# bare basename would block paths this protection does not cover and would fire
# the block-message suggestion on files that have no declaring route.
#
# The honest limit: this blocks the shapes the classifier can see — a
# Write/Edit/NotebookEdit tool call, and a Bash command carrying a redirect or
# one of the mutation utilities. It does NOT block an interpreter-mediated
# write (`python3 -c "open(…,'w')"`) or a `git apply` that materialises the
# file; the same route already passes on `.kaichi/cards/`, so it is a standing
# property of this mechanism rather than one introduced here. What defends a
# committed declaration is review of the commit that carries it.
KAICHI_HARD_RE='\.kaichi[/\\](cards|roadmap|audit)([/\\]|$)|\.kaichi[/\\]cards[/\\]archive([/\\]|$)|\.kaichi[/\\]forge\.yaml$'

# A directory nested inside the real workspace's own managed
# `cards/roadmap/audit` subtree can never be a legitimate workspace root in
# its own right: `.kaichi/audit/` is untracked (ADR-068) and a checkout
# cannot materialise it, so a `.kaichi/` that appears to live there is a
# STRAY artifact, not a workspace marker. Deliberately mirrors
# KAICHI_HARD_RE's own first alternative above -- the same subtree that
# blocks a direct write is the one whose presence here cannot be trusted as
# a workspace signal (card mqvs3f: `_kaichi_workspace_root_uncached` clause
# (b) self-reinforcement defect). Consumed only by the resolver's walk, not
# by the direct-write guard that KAICHI_HARD_RE itself serves.
KAICHI_STRAY_SUBTREE_RE='\.kaichi[/\\](cards|roadmap|audit)([/\\]|$)'

# Soft-protected (warn-not-block). Individual user-config files plus
# templates/examples directories.
KAICHI_SOFT_RE='\.kaichi[/\\](templates|examples)([/\\]|$)|\.kaichi[/\\](handle\.json|validation_config\.json|scaffold\.example\.yaml|claude-mcp-setup\.example\.json|template_config\.example\.json|validation_config\.example\.json)$'

# Git read-class subcommands (loud-failure-mode on CWD drift, no
# enforcement needed). Per ADR-053 corrigendum: `stash` belongs in read-class
# at the classification layer because the cwd-pin-check refactor in step 4
# needs it included for the same-subcommand-name-as-write reasoning.
# Step 4 will surface `stash <write-verb>` (apply, push, pop, drop, clear,
# create) via a refinement check; the bare classification stays read.
#
# Allowlist widening (2026-05-28): added `check-ignore`, `check-attr`,
# `check-mailmap`, `check-ref-format`, `cherry`, `range-diff`, `shortlog`,
# `verify-commit`, `verify-tag`, `merge-tree`. All are unambiguous read-only
# verbs (introspection, comparison, signature verification, three-way merge
# preview without touching the index). Their failure mode under CWD drift is
# wrong-data-return (loud), not silent-wrong-target — same shape as the
# existing read-class set. Earlier omission caused real-session false
# positives (operators ran `git check-ignore` to debug gitignore coverage
# or `git branch --merged` for cleanup and got blocked).
KAICHI_READ_CLASS_RE='^(log|diff|show|status|for-each-ref|rev-parse|merge-base|cat-file|ls-tree|ls-files|describe|name-rev|blame|grep|fsck|count-objects|var|rev-list|whatchanged|fetch|config|bisect|reflog|annotate|stash|check-ignore|check-attr|check-mailmap|check-ref-format|cherry|range-diff|shortlog|verify-commit|verify-tag|merge-tree)$'

# Git meta-class subcommands (help / version).
KAICHI_META_CLASS_RE='^(--help|--version|version|help)$'

# ---------------------------------------------------------------------------
# Internal helpers
# ---------------------------------------------------------------------------

# Default rotation threshold (bytes). Files larger than this are renamed to
# `<base>.archived.<ts>.jsonl` before the next append. Operators can override
# with `KAICHI_AUDIT_ROTATE_BYTES` for testing or tighter budgets.
KAICHI_AUDIT_ROTATE_BYTES_DEFAULT=104857600  # 100 MiB

# Best-effort rotation. Renames the audit file when its current size exceeds
# `KAICHI_AUDIT_ROTATE_BYTES` (default 100 MiB). The rename is performed under
# the same flock the append uses so we cannot interleave a rotation with a
# concurrent write on POSIX. On Windows without flock the rotate-and-append
# race is acceptable: at worst one extra row lands in the about-to-be-archived
# file, never lost.
# Never fails the caller — rotation failures are silent.
_kaichi_maybe_rotate() {
  local file="$1"
  local limit="${KAICHI_AUDIT_ROTATE_BYTES:-$KAICHI_AUDIT_ROTATE_BYTES_DEFAULT}"
  [ -f "$file" ] || return 0
  local size
  size=$(wc -c < "$file" 2>/dev/null | tr -d ' ')
  [ -n "$size" ] || return 0
  if [ "$size" -ge "$limit" ] 2>/dev/null; then
    local ts
    ts=$(date -u +"%Y%m%dT%H%M%SZ" 2>/dev/null) || ts=$(date +%s)
    local archived="${file%.jsonl}.archived.${ts}.jsonl"
    mv "$file" "$archived" 2>/dev/null || true
  fi
}

# Append a single JSONL row to a file. Atomicity strategy:
#   - POSIX: append-mode write of <= 3500 BYTES (measured under LC_ALL=C) is
#     atomic for O_APPEND under PIPE_BUF (4096) -- 3500 is THIS APPENDER'S
#     OWN headroom figure, not a platform constant. The bound that normally
#     keeps a row under this cap lives at COMPOSITION time, in the per-field
#     byte budgets `kaichi_audit_invocation_append` / `kaichi_audit_consumed_append`
#     apply via `_kaichi_bound_field` (DD-113 D9); the 3500 here is a
#     BACKSTOP that DROPS an over-budget row with a stderr note instead of
#     emitting a cut-off fragment. This appender used to truncate-and-write
#     ("...[TRUNCATED]") at this cap -- that was the defect measured against
#     a live log: cutting an already-composed, already-escaped JSON object
#     is invalid JSON at ANY byte offset, so the cut position was never the
#     cause and no cut position fixes it. A dropped row is visible on
#     stderr; an unparseable one silently lies about existing.
#   - Windows/Git Bash: O_APPEND is not atomic; use flock if available;
#     otherwise write to a per-process file. The health_check merge pass
#     consolidates per-process files into the canonical log.
# Never fails the caller — audit failure should not block the hook. No-create
# rule (DD-113 Phase 6): creates its directory only inside an ALREADY-EXISTING
# `.kaichi/` tree; otherwise drops the row and announces the decline on stderr
# rather than materialising a `.kaichi/` nobody asked for.
_kaichi_atomic_append() {
  local file="$1"
  local row="$2"
  local maxbytes=3500
  local LC_ALL=C
  local row_len
  row_len=${#row}
  if [ "$row_len" -gt "$maxbytes" ]; then
    # Backstop, not the bound (DD-113 D9). A caller going through the two
    # budgeted appenders should never land here; a row that does is either a
    # raw kaichi_audit_append() caller composing its own row, or a defect in
    # the field budgets themselves -- either way, dropping keeps every row
    # this library emits valid JSON, which truncating it never did.
    echo "NOTE: kaichi audit row dropped -- ${row_len} bytes exceeds the ${maxbytes}-byte atomic-append backstop (PIPE_BUF headroom, measured under LC_ALL=C); not truncated-and-written, because cutting a composed JSON object at any byte yields invalid JSON" >&2
    return 0
  fi

  local dir
  dir=$(dirname "$file")
  if ! _kaichi_ensure_state_dir "$dir"; then
    echo "NOTE: kaichi audit row dropped — no existing .kaichi/ tree to create $dir under" >&2
    return 0
  fi

  # Try flock first (Git Bash usually ships it; coreutils on Linux/macOS).
  if command -v flock >/dev/null 2>&1; then
    {
      flock -w 2 9 || true
      _kaichi_maybe_rotate "$file"
      printf '%s\n' "$row" >> "$file"
    } 9>"${file}.lock" 2>/dev/null
    return 0
  fi

  # No flock — on POSIX, plain append is atomic enough for <4KB rows.
  # On Windows without flock, write to a per-process file as a safety net.
  case "$(uname -s 2>/dev/null)" in
    MINGW*|MSYS*|CYGWIN*)
      # Per-pid sidecar; merged into canonical by `health_check`.
      local pid_file="${file%.jsonl}.${$}.jsonl"
      _kaichi_maybe_rotate "$pid_file"
      printf '%s\n' "$row" >> "$pid_file" 2>/dev/null || true
      ;;
    *)
      _kaichi_maybe_rotate "$file"
      printf '%s\n' "$row" >> "$file" 2>/dev/null || true
      ;;
  esac
}

# Escape a string for safe inclusion in a JSON string literal. Pure bash,
# no jq dependency.
_kaichi_json_escape() {
  local s="$1"
  s="${s//\\/\\\\}"
  s="${s//\"/\\\"}"
  s="${s//$'\t'/\\t}"
  s="${s//$'\n'/\\n}"
  s="${s//$'\r'/\\r}"
  printf '%s' "$s"
}

# ---------------------------------------------------------------------------
# Composition-time field bound (DD-113 D9)
# ---------------------------------------------------------------------------
#
# `_kaichi_atomic_append`'s 3500-byte cap exists so a POSIX O_APPEND write
# stays atomic under PIPE_BUF -- see that function's own comment. Truncating
# an ALREADY-COMPOSED, already-escaped JSON object at that cap is what
# produced the unparseable rows this design measured: cutting a complete
# JSON object at any byte yields invalid JSON (no closing quote, no closing
# brace), and where the cut lands changes nothing about that. The bound
# belongs where the fields still exist to be cut cleanly -- at composition,
# before the row is assembled -- so what reaches the appender already
# parses.
#
# Every variable-length field a row carries (`target`, `reason`) is budgeted
# on its ESCAPED form, in BYTES, measured and sliced under `LC_ALL=C`:
#   - ESCAPED, not raw: `_kaichi_json_escape` can DOUBLE a field's length (a
#     multi-line command's newlines each become two bytes, `\n`), so a
#     raw-form budget would not bound what actually lands in the row.
#   - BYTES, not characters: under any UTF-8 locale, bash's `${#s}` and
#     `${s:0:N}` count *characters*. `_kaichi_atomic_append`'s 3500 is a
#     PIPE_BUF-derived BYTE figure; 3500 four-byte codepoints are 14,000
#     bytes -- 3.4x PIPE_BUF -- so a character-counted budget can compose a
#     non-atomic append that TEARS under a concurrent writer on a host
#     without `flock`. A torn row is unparseable and written by two
#     processes, so "every row parses" (asserted against single-writer
#     output) cannot see it; the byte unit is the only guard against it.
#     `local LC_ALL=C` inside a function scopes byte-counting to that
#     function's own `${#s}`/`${s:0:N}` calls without touching the
#     process's ambient locale (measured: see the functions below).
KAICHI_AUDIT_FIELD_BUDGET_BYTES_DEFAULT=1400

# _kaichi_backoff_boundary SLICED_ESCAPED_BYTES
#
# SLICED_ESCAPED_BYTES is an escaped JSON-string value already cut to the
# field budget (a raw byte slice, which can land mid-sequence). Prints, on
# stdout, the number of bytes of SLICED_ESCAPED_BYTES to KEEP so the result
# splits neither:
#   - a two-character JSON escape pair (`\\`, `\"`, `\n`, `\t`, `\r` -- the
#     vocabulary `_kaichi_json_escape` emits): an odd number of trailing
#     backslash bytes means the last one started a pair whose second byte
#     was cut away, so back off by one.
#   - a UTF-8 multi-byte sequence: walk back over trailing continuation
#     bytes (0x80-0xBF) to the lead byte and check whether the lead byte's
#     declared sequence length fits in what remains; if it does not, the
#     whole sequence was cut short and is dropped.
# Only ever SHORTENS the input -- the budget is a ceiling, backing off is
# the only direction available. Caller must already have `LC_ALL=C` in
# effect; bash's dynamic scoping carries a caller's `local LC_ALL=C` into
# this function without a fresh assignment.
_kaichi_backoff_boundary() {
  local sliced="$1"
  local n="${#sliced}"

  # Escape-pair check.
  local i=$(( n - 1 )) trailing=0
  # shellcheck disable=SC1003  # comparing to a literal single backslash character, not escaping a quote
  while [ "$i" -ge 0 ] && [ "${sliced:i:1}" = '\' ]; do
    trailing=$(( trailing + 1 ))
    i=$(( i - 1 ))
  done
  if [ $(( trailing % 2 )) -eq 1 ]; then
    n=$(( n - 1 ))
  fi

  # UTF-8 boundary check over the (possibly escape-shortened) tail.
  local j=$(( n - 1 )) cont=0 found=0
  while [ "$j" -ge 0 ]; do
    local b
    b=$(printf '%d' "'${sliced:j:1}")
    if [ "$b" -ge 128 ] && [ "$b" -le 191 ]; then
      cont=$(( cont + 1 ))
      j=$(( j - 1 ))
      continue
    fi
    local want=1
    if   [ "$b" -ge 240 ]; then want=4
    elif [ "$b" -ge 224 ]; then want=3
    elif [ "$b" -ge 192 ]; then want=2
    fi
    if [ $(( cont + 1 )) -lt "$want" ]; then
      n="$j"
    fi
    found=1
    break
  done
  if [ "$found" -eq 0 ] && [ "$n" -gt 0 ]; then
    # The whole examined tail was continuation bytes with no lead byte in
    # view -- cannot happen at the field budgets this library ships, but a
    # degenerate small budget drops everything rather than guess.
    n=0
  fi

  printf '%s' "$n"
}

# _kaichi_bound_field RAW_VALUE
#
# Applies the D9 composition-time bound to one variable-length audit-row
# field. Escapes RAW_VALUE for JSON, then -- only if the escaped form
# exceeds the per-field byte budget
# (`${KAICHI_AUDIT_FIELD_BUDGET_BYTES:-$KAICHI_AUDIT_FIELD_BUDGET_BYTES_DEFAULT}`,
# overridable via env for tests) -- cuts it at that budget and backs the cut
# off to a safe boundary via `_kaichi_backoff_boundary`.
#
# CALL ONLY INSIDE $( ). Prints on stdout a single leading flag byte, `0` or
# `1` (`1` iff a cut occurred), immediately followed by the (possibly-cut)
# ESCAPED value -- NOT a side-channel global: a caller capturing this
# function's output via `$( )` runs it in a SUBSHELL, so any variable it set
# would be discarded the instant the subshell exits (the same "a subshell
# cannot hand variables back to its caller" hazard `kaichi_check_bypass_sentinel`'s
# own docstring names -- this function returns everything the caller needs
# through the one channel a subshell actually preserves). The flag survives
# `$( )`'s trailing-newline-stripping because it is a fixed leading BYTE, not
# a trailing line, so it never collides with an empty value: split with
# `flag="${out:0:1}"; value="${out:1}"` -- safe under any locale because the
# flag is a single ASCII byte, always exactly one character at any index
# base. The escaped value itself is dropped straight between the surrounding
# quotes in a printf format string; do NOT escape it again.
_kaichi_bound_field() {
  local raw="$1"
  local budget="${KAICHI_AUDIT_FIELD_BUDGET_BYTES:-$KAICHI_AUDIT_FIELD_BUDGET_BYTES_DEFAULT}"
  local LC_ALL=C
  local escaped
  escaped="$(_kaichi_json_escape "$raw")"
  local len="${#escaped}"
  if [ "$len" -le "$budget" ]; then
    printf '0%s' "$escaped"
    return 0
  fi
  local sliced="${escaped:0:budget}"
  local keep
  keep="$(_kaichi_backoff_boundary "$sliced")"
  printf '1%s' "${sliced:0:keep}"
}

# ISO-8601 UTC timestamp with millisecond precision where supported.
_kaichi_timestamp() {
  date -u +"%Y-%m-%dT%H:%M:%S.%3NZ" 2>/dev/null \
    || date -u +"%Y-%m-%dT%H:%M:%SZ" 2>/dev/null \
    || date +"%Y-%m-%dT%H:%M:%S"
}

# _kaichi_workspace_root — the single answer to "which workspace am I in".
#
# Prints an absolute path on stdout. Never fails, never writes stderr, never
# returns non-zero: callers compose paths from it unconditionally.
#
# This is the shell half of a rule kaichi holds in two languages. The Python
# half is kaichi.utils.detect_workspace_root() / _resolve_worktree_parent().
# THE TWO ARE CHECKED AGAINST EACH OTHER by the agreement matrix; if you change
# the rule here, change it there and update the matrix — a divergence between
# them is the defect this function was written to close, and it is invisible
# to every other test in the suite.
#
# THE RULE, in one sentence: the nearest enclosing directory holding `.kaichi/`,
# except that when THAT directory is a linked worktree the answer is the
# workspace that owns it, AND except that a `.kaichi/` found nested inside a
# managed `cards/roadmap/audit` subtree is a STRAY artifact, never a
# workspace marker, so the walk refuses it and keeps climbing. (Not "a
# linked worktree anywhere on the way up" — see clause 2 of the invariant
# below; the stray exclusion is clause 3, card mqvs3f.)
#
# Precedence:
#   1. $KAICHI_WORKSPACE, if non-empty              (explicit override, UNVALIDATED —
#                                                    it is the caller's assertion)
#   2. walk up from $PWD; at each directory D, in THIS ORDER:
#        (a) D/.git is a FILE AND D/.kaichi is a directory ->
#              C="$(git -C "$D" rev-parse --path-format=absolute --git-common-dir)"
#              C absolute, basename C = ".git", dirname C is a dir,
#              AND dirname C (cdir) holds a `.kaichi/`
#              AND cdir is NOT nested inside a managed
#                  `.kaichi/(cards|roadmap|audit)` subtree (KAICHI_STRAY_SUBTREE_RE,
#                  below; ADR-122 item 1 / card 3ejtbo)
#                            -> cdir         LINKED WORKTREE -> the workspace that
#                                           owns it.
#                                           (a) is tested BEFORE (b) because a
#                                           worktree checks out a `.kaichi/` — that
#                                           is the defect this function closes — and
#                                           is never its own workspace.
#              cdir holds a `.kaichi/` but cdir IS nested in that subtree ->
#                  a STRAY artifact, same class as clause (b)'s own check on D
#                  (the redirect TARGET, not how it was reached): emit an
#                  advisory naming it and fall through to (b) WITHOUT
#                  returning -- (b) re-examines D itself and may still accept
#                  D as a last resort if D is not itself stray (DD-113
#                  already defends this fallback for the redirect-refused
#                  case).
#              otherwise     -> fall through to (b)
#                                           SUBMODULE: C is <super>/.git/modules/<n>,
#                                           so dirname C is inside .git and is never a
#                                           workspace. Mirrors _resolve_worktree_parent's
#                                           `common_dir.name != ".git"` guard.
#                                           WORKTREE OF A NON-WORKSPACE: a vendored
#                                           clone's worktree, or a worktree of a repo
#                                           nested in the workspace. Its owner has no
#                                           `.kaichi/`, the enclosing workspace does,
#                                           and RETURNING the owner here would skip
#                                           the walk that finds it — measured, that
#                                           is PRD-045's defect in a layout that
#                                           works today. Also the arm for any git
#                                           failure.
#                                           D/.kaichi ABSENT: the walk had not
#                                           stopped at D, so (a) must not answer for
#                                           it — measured, a worktree whose owner is
#                                           a store-less workspace otherwise displaces
#                                           an ANCESTOR's reachable store.
#        (b) D/.kaichi is a directory AND D itself is NOT nested inside a
#            managed `.kaichi/(cards|roadmap|audit)` subtree (KAICHI_STRAY_SUBTREE_RE,
#            below) -> D                                THE WORKSPACE
#            D/.kaichi is a directory AND D IS nested inside that subtree ->
#              a STRAY artifact, not a workspace marker (card mqvs3f): emit an
#              advisory naming it via `kaichi_emit_advisory` and fall through to
#              "keep walking" below WITHOUT returning — clause (b) must not
#              accept it, or every subsequent call from a CWD at or under the
#              stray re-adopts and extends it (the exact self-reinforcement
#              this clause closes; see the function's own history for the
#              measured repro). Per ADR-066 this clause only detects and
#              refuses — it never deletes, moves, or merges the stray's
#              contents.
#        else keep walking
#   3. $PWD
#
# D/.git being a DIRECTORY needs no arm: (b) is already testing D. A main working
# tree therefore resolves with ZERO subprocesses; the stray-subtree test added to
# clause (b) is a pure bash `[[ =~ ]]` match against a string already in hand, so
# it does not add one either.
#
# THE INVARIANT, THREE CLAUSES — assert these, not a list of layouts:
#   1. EVERY path out of this function returns a directory carrying `.kaichi/`,
#      with two exceptions: step 1 returns $KAICHI_WORKSPACE unvalidated (the
#      CALLER's assertion, not this function's), and step 3's $PWD last resort,
#      which reaches no store and refuses.
#   2. WITHIN THE WALK, an arm fires only where D itself carries `.kaichi/`, so
#      the only answer an arm can displace is D's own -- EXCEPT clause (a),
#      which displaces D's own answer with cdir, the redirect target. Clause
#      3 below applies to whichever path an arm is about to adopt (D for (b),
#      cdir for (a)), not only to D itself.
#   3. Clause 2 is TRUE BUT INSUFFICIENT on its own: a candidate carrying
#      `.kaichi/` does not mean that `.kaichi/` is a legitimate workspace
#      marker rather than a STRAY artifact sitting inside another workspace's
#      own managed `cards/roadmap/audit` subtree. Clauses (a) and (b)
#      therefore each refuse to accept such a candidate (cdir for (a), D for
#      (b)) — refusing is not the same failure mode as clause 1's `$PWD` last
#      resort, because refusing here means "keep walking" (clause (a)'s
#      refusal falls through to clause (b), which may still accept D itself
#      as a last resort), not "give up". A rule asserting only clauses 1 and
#      2 is this function's PRIOR defect: it let an arm re-adopt and
#      indefinitely extend a stray once one existed on disk, by any means,
#      regardless of how it first got there.
# Clause 1 alone is NOT ENOUGH, and that is the whole reason clause 2 exists: an
# arm can return a directory that IS a workspace and still not be the one the
# walk was heading for. Four rules considered for this resolver narrowed reach;
# three violated clause 1 and the fourth satisfied it and violated clause 2. If
# you add an arm, it inherits all three.
#
# WHY THAT IS THE SAFETY ARGUMENT, and why the shorter ones it replaced were not:
# "delete clause (a) and this is today's rule" is true of the rule WITHOUT (a)
# and proves nothing about the rule WITH it unless (a) can never pre-empt (b);
# and "every return is a workspace" does not bound what a return DISPLACES.
# Under both clauses: every return from the walk is a workspace, and the only
# answer (a) displaces is D's own — a linked-worktree root carrying `.kaichi/`,
# which cannot hold the store, because `.kaichi/audit/` is untracked (ADR-068)
# and a checkout cannot materialise it. A rule that instead returned the first
# `.git`-bearing directory outright would break a submodule and a nested clone,
# both measured.
#
# Walks with ${d%/*}; forks nothing per level.
#
# MEMOIZED PER RESOLUTION INPUT, not for the life of the process. The cache key
# is "$KAICHI_WORKSPACE|$PWD" -- the two inputs step 1 and the walk actually read
# -- and a miss re-resolves. The redemption path resolves FIVE times (the check,
# both appenders, and each appender's _kaichi_handle) at one key, so a worktree
# pays one `git rev-parse` per redemption rather than five: the saving the
# process-lifetime form was reaching for, without its preconditions.
#
# A process-lifetime variable sitting above the whole precedence chain is what
# this rejects, and the reason is not hypothetical. It would need two
# preconditions -- no `cd` between resolutions, and $KAICHI_WORKSPACE stable
# across them -- and this repository's own harness already violates the second:
# tests/hooks/test_kaichi_hook_input.sh sources the library once and then runs
# every case in that one process, each under its own `mktemp -d` with its own
# KAICHI_WORKSPACE, deleting the previous one. A cache that cannot see step 1
# move hands the second case the first case's deleted directory, `[ -d ]` fails,
# and the bypass-sentinel cases return 1 where they assert 0. Keying on the
# inputs makes that harness a supported caller instead of a documented hazard.
#
# NOT mirrored from the Python half, deliberately: its `pyproject.toml` /
# `package.json` markers. Those are not cwd-invariant within a workspace, and
# the two halves run from DIFFERENT working directories (mint in the MCP server
# at the workspace root; redemption in a hook wherever the agent stands), so
# adopting them would resolve a sub-package agent away from the store the
# server minted into. See the agreement matrix's expected-divergence rows —
# all four are the same divergence: the mint side anchors at a marker inside
# the workspace that the server did not mint into.
#
# TWO-LANGUAGE DRIFT MITIGATION: kaichi.utils.detect_workspace_root() is the
# Python half of this same rule (see the top of this docstring). This pointer
# runs shell -> Python only; kaichi/utils.py is UNCHANGED by the design that
# introduced this function (the mint side is the reference the shell is
# checked against, not a party to the fix) and carries no reciprocal pointer
# back to this function.
_KAICHI_WORKSPACE_ROOT_CACHE_KEY=""
_KAICHI_WORKSPACE_ROOT_CACHE_VALUE=""
_KAICHI_WORKSPACE_ROOT_CACHE_SET=0

# Uncached resolution. Never call directly from a hook — always call
# _kaichi_workspace_root, which memoizes this. Broken out only so the cache
# wrapper stays trivially readable.
_kaichi_workspace_root_uncached() {
  if [ -n "${KAICHI_WORKSPACE:-}" ]; then
    printf '%s' "$KAICHI_WORKSPACE"
    return 0
  fi

  local d="$PWD"
  while :; do
    if [ -d "$d/.kaichi" ]; then
      if [ -f "$d/.git" ]; then
        local c=""
        c="$(git -C "$d" rev-parse --path-format=absolute --git-common-dir 2>/dev/null)" || c=""
        if [ -n "$c" ]; then
          case "$c" in
            /*)
              local cbase cdir
              cbase="${c##*/}"
              if [ "$cbase" = ".git" ]; then
                cdir="${c%/*}"
                [ -z "$cdir" ] && cdir="/"
                if [ -d "$cdir" ] && [ -d "$cdir/.kaichi" ]; then
                  # Clause (a)'s redirect target must not itself be a STRAY
                  # artifact nested inside another workspace's own managed
                  # cards/roadmap/audit subtree (ADR-122 item 1 / card
                  # 3ejtbo) -- the same KAICHI_STRAY_SUBTREE_RE check clause
                  # (b) already applies to D, applied here to cdir, the path
                  # being adopted via redirect. The stray shape is a property
                  # of the path, independent of how it was reached (walked or
                  # redirected-to). Emit an advisory and fall through to
                  # clause (b) WITHOUT returning -- (b) re-examines D itself
                  # and may still accept D as a last resort if D is not
                  # itself stray (DD-113 already defends this fallback).
                  if [[ "$cdir" =~ $KAICHI_STRAY_SUBTREE_RE ]]; then
                    kaichi_emit_advisory \
                      "stray .kaichi/ detected at '$cdir/.kaichi' -- worktree redirect target nested inside a managed cards/roadmap/audit subtree, not adopted as workspace root, falling through to re-examine the worktree itself" \
                      "$cdir/.kaichi"
                  else
                    printf '%s' "$cdir"
                    return 0
                  fi
                fi
              fi
              ;;
          esac
        fi
      fi
      # Clause (b): D itself carries .kaichi/ and clause (a) did not redirect.
      # But D must not itself be a STRAY artifact nested inside the real
      # workspace's own managed cards/roadmap/audit subtree (card mqvs3f) --
      # accepting it here is exactly the self-reinforcement defect this
      # clause must refuse: once accepted, every later call from a CWD at
      # or under the stray would re-adopt and extend it indefinitely. Emit
      # an advisory naming it and fall through to "keep walking" below
      # WITHOUT returning. Per ADR-066 this only detects and refuses --
      # never deletes, moves, or merges the stray's contents.
      if [[ "$d" =~ $KAICHI_STRAY_SUBTREE_RE ]]; then
        kaichi_emit_advisory \
          "stray .kaichi/ detected at '$d/.kaichi' -- nested inside a managed cards/roadmap/audit subtree, not adopted as workspace root, continuing to search upward" \
          "$d/.kaichi"
      else
        printf '%s' "$d"
        return 0
      fi
    fi
    if [ "$d" = "/" ]; then
      break
    fi
    d="${d%/*}"
    [ -z "$d" ] && d="/"
  done

  # Step 3: last resort. Reaches no store; callers refuse on this.
  printf '%s' "$PWD"
}

# The memoized public entry point. See the docstring above this block.
_kaichi_workspace_root() {
  local cache_key="${KAICHI_WORKSPACE:-}|$PWD"
  if [ "$_KAICHI_WORKSPACE_ROOT_CACHE_SET" = "1" ] && \
     [ "$cache_key" = "$_KAICHI_WORKSPACE_ROOT_CACHE_KEY" ]; then
    printf '%s' "$_KAICHI_WORKSPACE_ROOT_CACHE_VALUE"
    return 0
  fi
  local result
  result="$(_kaichi_workspace_root_uncached)"
  _KAICHI_WORKSPACE_ROOT_CACHE_KEY="$cache_key"
  _KAICHI_WORKSPACE_ROOT_CACHE_VALUE="$result"
  _KAICHI_WORKSPACE_ROOT_CACHE_SET=1
  printf '%s' "$result"
}

# _kaichi_ensure_state_dir DIR
#
# The no-create rule (DD-113 Phase 6) applies ONLY to a DIR that sits under a
# `.kaichi/` path component AND was reached with no explicit workspace
# assertion: such a DIR is created only when that `.kaichi/` ALREADY EXISTS,
# so a hook firing outside any workspace (the walk-up-then-$PWD fallback
# above) never leaves a stray `.kaichi/` behind it nobody asked for. Two
# exemptions, both cases where something DID ask for it:
#   - DIR has no `.kaichi/` component at all (an absolute AGENT_LOG_DIR
#     pointed at an unrelated test/scratch directory, say) — there is no
#     `.kaichi/` to protect, so ordinary `mkdir -p` semantics apply.
#   - $KAICHI_WORKSPACE is set. It is precedence step 1's explicit, UNVALIDATED
#     caller assertion (see _kaichi_workspace_root's docstring) — a caller
#     that names a root as the workspace has already vouched for state living
#     there, so creating it on demand is honouring the assertion, not
#     materialising a `.kaichi/` "nobody asked for". This is what lets a test
#     harness point KAICHI_WORKSPACE at a fresh scratch directory and have the
#     audit machinery create its own tree there, exactly as it always could.
#
# Returns 0 if DIR exists or was created; 1 (creating nothing) if it sits
# under a `.kaichi/` that does not exist yet with no explicit assertion in
# play, or if `mkdir -p` itself fails. Prints nothing either way — callers
# announce a decline on stderr themselves, with the context they have and
# this function does not.
_kaichi_ensure_state_dir() {
  local dir="$1"
  [ -d "$dir" ] && return 0
  local kroot
  case "$dir" in
    */.kaichi/*) kroot="${dir%%/.kaichi/*}/.kaichi" ;;
    */.kaichi)   kroot="$dir" ;;
    .kaichi/*)   kroot=".kaichi" ;;
    .kaichi)     kroot=".kaichi" ;;
    *)           kroot="" ;;
  esac
  if [ -z "$kroot" ] || [ -n "${KAICHI_WORKSPACE:-}" ] || [ -d "$kroot" ]; then
    mkdir -p "$dir" 2>/dev/null
    return $?
  fi
  return 1
}

# Read operator handle from .kaichi/handle.json (best-effort). Delegates the
# workspace anchor to _kaichi_workspace_root (DD-113 Phase 3) so a linked
# worktree reads the PARENT's handle.json rather than its own (nonexistent)
# copy.
#
# Reuses _kaichi_decode_json_field — the same decoder hooks use to parse the
# Claude Code tool payload — instead of an ad-hoc `grep -oE` regex. The
# library's stated mission is "one source of truth for JSON-string decoding";
# the previous inline regex violated that locally (handle.json is operator-
# authored and stable so the risk was low, but mixing decoders is exactly the
# fracture pattern the library was created to eliminate). See SCAFREL1 v9hacf
# review 1 L3.
#
# Key order mirrors kaichi.handle.load_handle_config: "git_handle" (current),
# then legacy "user", then "unknown". Never reads a "handle" key — nothing on
# the Python side ever writes one; a config carrying only that key is not a
# handle this function recognises.
_kaichi_handle() {
  local handle_file
  handle_file="$(_kaichi_workspace_root)/.kaichi/handle.json"
  local handle=""
  if [ -f "$handle_file" ]; then
    local payload
    payload=$(cat "$handle_file" 2>/dev/null) || payload=""
    if [ -n "$payload" ]; then
      handle=$(_kaichi_decode_json_field "$payload" '.git_handle' 'git_handle')
      if [ -z "$handle" ]; then
        handle=$(_kaichi_decode_json_field "$payload" '.user' 'user')
      fi
    fi
  fi
  [ -z "$handle" ] && handle="unknown"
  printf '%s' "$handle"
}

# Decode a single JSON-string field. Strategy order:
#   1. Pure-bash parameter expansion (zero forks) — handles unescaped values.
#   2. grep+sed fallback for escaped values (`\"`, `\\`) — one fork pair.
#   3. jq if available and the simpler paths failed (defensive only).
#
# Python is intentionally NOT in the chain (xosv96 cycle-2 B1 defect):
# every PreToolUse hook spawns a fresh subshell with no in-process cache,
# so the previous `_KAICHI_PYTHON_CACHED` was meaningless. On Windows Git
# Bash without jq, each python spawn carries ~13s cold-start, which pushes
# per-hook wall-time over the test harness's 20s subprocess bound. The
# tool_name / file_path / command fields are flat JSON strings with a
# bounded escape vocabulary (`\"`, `\\`, `\n`, `\t`, `\r`); pure-bash
# parameter expansion handles the common case in millisecond-scale wall
# time (no subprocess fork), and the grep+sed fallback covers escapes.
#
# On Windows Git Bash MSYS, every subprocess fork costs ~1.8s of base
# overhead. The bash-param path eliminates those forks entirely for the
# common case (no embedded `\"` in `tool_name`, no embedded `\\` in a
# simple `file_path` like `.kaichi/cards/foo.md`). The Edit / Write / Bash
# tool inputs that reach the hook follow this pattern in practice — see
# the test corpus for the shapes the hook actually sees.
#
# Field is given as a jq-path expression like `.tool_input.file_path` and
# the dotted name (`file_path`) for the bash-param/sed forms.
_kaichi_decode_json_field() {
  local payload="$1"
  local jq_path="$2"
  local sed_field="$3"   # e.g. "file_path" — used for the bash-param/sed form
  local value=""
  local strategy=""

  # Phase 1 — pure-bash parameter expansion (zero forks). Find `"<field>"`,
  # skip to the value's opening quote, then take everything up to the next
  # unescaped quote. If the value contains an escaped quote (`\"`), the
  # naive `%%\"*` cut would truncate early; we detect that case and fall
  # through to Phase 2.
  local needle="\"$sed_field\""
  local after="${payload#*"$needle"}"
  if [ "$after" != "$payload" ]; then
    # Skip past colon + optional whitespace + opening quote.
    after="${after#*:}"
    # Strip leading whitespace (spaces and tabs). Bash extglob-free form:
    # take the longest prefix matching ONLY space/tab and remove it.
    local _ws="${after%%[!$' \t']*}"
    after="${after#"$_ws"}"
    if [ "${after#\"}" != "$after" ]; then
      after="${after#\"}"
      # Naive cut to next quote.
      local candidate="${after%%\"*}"
      # Check whether the candidate ends with a backslash (meaning the quote
      # we cut on was escaped). If so, fall through to Phase 2.
      case "$candidate" in
        *\\)
          : # escape present; defer to Phase 2
          ;;
        *)
          # No escape — but the value itself might contain `\n` / `\\` /
          # `\t` / `\r` that we still need to decode. Detect any backslash
          # and run the decode pass; otherwise return as-is.
          case "$candidate" in
            *\\*)
              value=$(printf '%s' "$candidate" | sed -e 's/\\\\/\x01/g' -e 's/\\"/"/g' -e 's/\\n/\n/g' -e 's/\\t/\t/g' -e 's/\\r/\r/g' -e 's|\x01|\\|g')
              ;;
            *)
              value="$candidate"
              ;;
          esac
          strategy="param"
          ;;
      esac
    fi
  fi

  # Phase 2 — grep+sed for escape-bearing values. One fork pair.
  if [ -z "$value" ] && [ "$strategy" != "param" ]; then
    value=$(printf '%s' "$payload" \
      | grep -oE "\"$sed_field\"[[:space:]]*:[[:space:]]*\"(\\\\.|[^\"\\\\])*\"" \
      | head -1 \
      | sed -E "s/^\"$sed_field\"[[:space:]]*:[[:space:]]*\"//;s/\"$//")
    if [ -n "$value" ]; then
      value=$(printf '%s' "$value" | sed -e 's/\\\\/\x01/g' -e 's/\\"/"/g' -e 's/\\n/\n/g' -e 's/\\t/\t/g' -e 's/\\r/\r/g' -e 's|\x01|\\|g')
      strategy="sed"
    fi
  fi

  # Phase 3 — jq as a defensive last resort (only if simpler paths missed).
  if [ -z "$value" ] && command -v jq >/dev/null 2>&1; then
    value=$(printf '%s' "$payload" | jq -r "$jq_path // empty" 2>/dev/null)
    [ -n "$value" ] && strategy="jq"
  fi

  if [ -n "${KAICHI_HOOK_INPUT_TRACE:-}" ] && [ -n "$strategy" ]; then
    echo "kaichi-hook-input: decoded $sed_field via $strategy" >&2
  fi

  printf '%s' "$value"
}

# ---------------------------------------------------------------------------
# Public functions
# ---------------------------------------------------------------------------

# Read all of stdin into a variable; normalise CRLF → LF; reject empty.
# Usage:  PAYLOAD=$(kaichi_read_payload) || exit 1
kaichi_read_payload() {
  local payload
  payload=$(cat)
  if [ -z "$payload" ]; then
    echo "kaichi-hook-input: empty stdin payload" >&2
    return 1
  fi
  # CRLF → LF (multi-line JSON payloads with embedded \r\n line endings
  # break grep/sed parsers on POSIX runners that don't expect them).
  payload="${payload//$'\r'/}"
  printf '%s' "$payload"
}

# Decode tool_input.file_path from a JSON payload.
kaichi_decode_file_path() {
  _kaichi_decode_json_field "$1" '.tool_input.file_path' 'file_path'
}

# Decode tool_input.command from a JSON payload.
kaichi_decode_command() {
  _kaichi_decode_json_field "$1" '.tool_input.command' 'command'
}

# Decode tool_name from a JSON payload.
kaichi_decode_tool_name() {
  _kaichi_decode_json_field "$1" '.tool_name' 'tool_name'
}

# Tokenise a bash command string with quote- and heredoc-awareness.
# Output: NUL-separated token list suitable for `while IFS= read -r -d ''`.
# Single-quoted, double-quoted, $(...), backtick, and heredoc body regions
# are masked to placeholders before splitting on shell metacharacters.
# This is the right primitive for "did the user write a `git foo` token?" —
# substrings inside heredocs and quoted strings are masked out.
kaichi_tokenize_command() {
  local cmd="$1"

  # Mask heredoc bodies first. Pattern: `<<-?'?WORD'?` introduces a heredoc;
  # body ends at a line whose only content is `WORD` (optionally preceded by
  # a tab when `<<-` is used). We scan line-by-line.
  local masked=""
  local in_heredoc=0
  local heredoc_marker=""
  local heredoc_dash=0
  local line
  while IFS= read -r line || [ -n "$line" ]; do
    if [ "$in_heredoc" = "1" ]; then
      # Look for terminator. If `<<-`, leading tabs are stripped.
      local probe="$line"
      if [ "$heredoc_dash" = "1" ]; then
        probe="${line#"${line%%[!	]*}"}"   # strip leading tabs
      fi
      if [ "$probe" = "$heredoc_marker" ]; then
        in_heredoc=0
        masked+="$line"$'\n'
      else
        masked+="HEREDOC_BODY"$'\n'
      fi
    else
      # Detect heredoc start. Matches `<< [-]? ['"]? WORD ['"]?` and captures
      # the WORD. The marker may be unquoted (`<<EOF`), single-quoted
      # (`<<'EOF'`), or double-quoted (`<<"EOF"`); single-quoted markers
      # additionally disable expansion inside the body but for our masking
      # purposes the quote form is irrelevant — we only need to recognise it.
      # The `<<-` variant strips leading tabs from the terminator line.
      # We do not need to be perfect — false positives just mask
      # more aggressively, which is the safe direction.
      local hd_match
      hd_match=$(printf '%s' "$line" \
        | grep -oE '<<-?[[:space:]]*("[A-Za-z_][A-Za-z0-9_]*"|'"'"'[A-Za-z_][A-Za-z0-9_]*'"'"'|[A-Za-z_][A-Za-z0-9_]*)' \
        | tail -1)
      if [ -n "$hd_match" ]; then
        in_heredoc=1
        # Extract dash flag and marker.
        if printf '%s' "$hd_match" | grep -q '^<<-'; then
          heredoc_dash=1
        else
          heredoc_dash=0
        fi
        # Strip leading `<<-?` and any quote wrappers around the marker word.
        heredoc_marker=$(printf '%s' "$hd_match" \
          | sed -E "s/^<<-?[[:space:]]*//;s/^['\"]//;s/['\"]\$//")
      fi
      masked+="$line"$'\n'
    fi
  done <<< "$cmd"

  # Mask balanced quoted regions and command substitutions iteratively.
  # Single-pass sed with t-jump loops walks until no more replacements apply.
  masked=$(printf '%s' "$masked" | sed -E '
    :a
    s/"[^"]*"/QUOTEDARG/g
    t a
    :b
    s/'\''[^'\'']*'\''/QUOTEDARG/g
    t b
    :c
    s/\$\([^()]*\)/CMDSUB/g
    t c
    :d
    s/`[^`]*`/CMDSUB/g
    t d
  ')

  # Now tokenise on shell metacharacters: whitespace, ;, &, |, (, ), <, >, newline.
  # We emit each token followed by a NUL byte so the caller can use read -d ''.
  printf '%s' "$masked" \
    | tr ';&|()<>\n' ' ' \
    | tr -s ' ' \
    | awk '{for (i=1;i<=NF;i++) printf "%s\0", $i}'
}

# Emit the first command-token of each pipeline segment (segments split on
# `;`, `&&`, `||`, `|`, newline). One token per line. Quote/heredoc masking
# is applied so `echo "git pull" | grep ...` correctly emits `echo` and `grep`
# (not `git`).
kaichi_first_command_token() {
  local cmd="$1"

  # Apply the same masking pass as the tokeniser, but preserve segment
  # separators. We mask quoted regions and heredoc bodies; we DO NOT collapse
  # all separators to spaces.
  local masked
  masked=$(printf '%s' "$cmd" | sed -E '
    :a
    s/"[^"]*"/QUOTEDARG/g
    t a
    :b
    s/'\''[^'\'']*'\''/QUOTEDARG/g
    t b
    :c
    s/\$\([^()]*\)/CMDSUB/g
    t c
    :d
    s/`[^`]*`/CMDSUB/g
    t d
  ')

  # Split on segment separators. awk gets RS for `\n;` and we additionally
  # break on `&&`, `||`, `|` via a pre-substitution.
  printf '%s' "$masked" \
    | sed -E 's/(&&|\|\|)/\n/g; s/[|;]/\n/g' \
    | awk '
        {
          # Strip leading whitespace and any VAR=value prefixes (assignments)
          # so the FIRST real command token is what we emit.
          sub(/^[[:space:]]+/, "")
          while (match($0, /^[A-Za-z_][A-Za-z0-9_]*=/) > 0) {
            sub(/^[A-Za-z_][A-Za-z0-9_]*=("[^"]*"|'\''[^'\'']*'\''|[^[:space:]]+)[[:space:]]*/, "")
          }
          if (NF >= 1) {
            print $1
          }
        }
      '
}

# Emit the command-string with heredoc bodies, single/double-quoted regions,
# `$(...)` regions, and backtick regions replaced by neutral placeholders.
# Structure (line breaks, segment separators, whitespace) is preserved so the
# caller can run position-aware regex scans against the masked text without
# false positives from prose inside heredoc bodies (the `gnvoxa` failure mode)
# or quoted strings.
#
# This is the right primitive for hooks like `cwd-pin-check.sh` that scan the
# whole command for `git <subcmd>` matches and need to ignore matches inside
# string literals. The NUL-stream emitted by `kaichi_tokenize_command` is
# lossy for position-aware logic (e.g. left-walk `cd ... && git ...`); use
# this function when you need the masked text with structure intact.
kaichi_mask_command_text() {
  local cmd="$1"

  # Phase 1 — heredoc-body masking via a single in-process awk pass.
  # An earlier implementation used a bash per-line loop that called grep/sed
  # subprocesses for every line; on multi-line scaffold SKILL blocks this
  # pushed the masking step to 1.5+ seconds per hook invocation, which then
  # accumulated to 30s timeouts in the corpus-mutation pytest suite. The awk
  # implementation performs the same state-machine work in one process for
  # millisecond-scale runtime.
  #
  # Heredoc syntax recognised:
  #   <<WORD   <<-WORD   <<'WORD'   <<-'WORD'   <<"WORD"   <<-"WORD"
  # The trailing ``-`` form strips leading tabs from the terminator line.
  # Marker word is ``[A-Za-z_][A-Za-z0-9_]*``. Marker quotes are stripped
  # before terminator comparison. The opener must be followed by whitespace,
  # `;`, `|`, `&`, `)`, or end-of-line to count (rejects false positives
  # like a literal `<<EOFsomething`).
  local masked
  masked=$(printf '%s' "$cmd" | awk '
    BEGIN { in_hd = 0; marker = ""; dash = 0 }
    {
      if (in_hd) {
        probe = $0
        if (dash) { sub(/^\t+/, "", probe) }
        if (probe == marker) {
          in_hd = 0
          print $0
        } else {
          print "HEREDOC_BODY"
        }
        next
      }
      line = $0
      L = length(line)
      last_idx = 0
      last_marker = ""
      last_dash = 0
      last_open_q = 0
      last_close_q = 0
      i = 1
      while (i <= L - 1) {
        if (substr(line, i, 2) == "<<") {
          j = i + 2
          this_dash = 0
          if (substr(line, j, 1) == "-") { this_dash = 1; j++ }
          while (j <= L && (substr(line, j, 1) == " " || substr(line, j, 1) == "\t")) { j++ }
          qch = ""
          open_q = 0
          close_q = 0
          if (j <= L) {
            c1 = substr(line, j, 1)
            if (c1 == "\"" || c1 == "'\''") { qch = c1; open_q = j; j++ }
          }
          start = j
          while (j <= L) {
            ch = substr(line, j, 1)
            if (ch ~ /[A-Za-z0-9_]/) { j++ } else { break }
          }
          if (j > start) {
            mname = substr(line, start, j - start)
            if (qch != "" && substr(line, j, 1) == qch) { close_q = j; j++ }
            tail_ch = substr(line, j, 1)
            if (j > L || tail_ch ~ /[[:space:];|&)]/ || tail_ch == "") {
              last_idx = i
              last_marker = mname
              last_dash = this_dash
              last_open_q = open_q
              last_close_q = close_q
            }
          }
          i = j
        } else {
          i++
        }
      }
      if (last_idx > 0) {
        in_hd = 1
        marker = last_marker
        dash = last_dash
        # B1 fix: neutralise the quote characters around the heredoc marker on
        # the opener line so Phase 2 sed cannot pair them with quotes in any
        # outer context (e.g., `gh pr create --body "$(cat <<"EOF"`). Replacing
        # them with an underscore preserves line length / positions for the
        # downstream cd-pin left-walk scan. Only neutralises double-quotes;
        # single-quoted markers are masked away by Phase 2 as QUOTEDARG which
        # is already correct.
        if (last_close_q > 0 && substr(line, last_open_q, 1) == "\"") {
          line = substr(line, 1, last_open_q - 1) "_" substr(line, last_open_q + 1, last_close_q - last_open_q - 1) "_" substr(line, last_close_q + 1)
        }
      }
      print line
    }
  ')

  # Phase 2 — mask balanced quoted regions and command substitutions in
  # the same awk-output stream by post-processing with sed. We could fold
  # this into the heredoc awk pass for one fewer subprocess, but the sed
  # t-jump loops are concise and the marginal speedup isn't worth the awk
  # logic-density. The two-process pipeline still runs ~10x faster than
  # the previous bash-loop implementation.
  #
  # Multi-line quoted-region handling (2026-05-28): default sed reads
  # one line per cycle, so a `"...multi-line...string..."` (real bash
  # syntax) is never matched and its body leaks through unmaskered. The
  # validate-no-direct path-extractor then catches `.kaichi/...` literals
  # embedded in commit-message prose, producing a false-positive block.
  # Fix: use `sed -z` (whole-input record) when GNU sed is detected so
  # `[^"]*` can match across newlines. BSD sed (macOS default) lacks
  # `-z` and stays on the line-bound path — the punctuation-strip in
  # validate-no-direct is the defense-in-depth for that environment.
  # Detection is cached at library-source time (one feature-probe per
  # process, no per-invocation overhead).
  if [ -z "${_KAICHI_SED_Z_SUPPORTED:-}" ]; then
    if printf '' | sed -z '' >/dev/null 2>&1; then
      _KAICHI_SED_Z_SUPPORTED=1
    else
      _KAICHI_SED_Z_SUPPORTED=0
    fi
  fi
  if [ "$_KAICHI_SED_Z_SUPPORTED" = "1" ]; then
    printf '%s' "$masked" | sed -zE '
      :a
      s/"[^"]*"/QUOTEDARG/g
      t a
      :b
      s/'\''[^'\'']*'\''/QUOTEDARG/g
      t b
      :c
      s/\$\([^()]*\)/CMDSUB/g
      t c
      :d
      s/`[^`]*`/CMDSUB/g
      t d
    '
  else
    printf '%s' "$masked" | sed -E '
      :a
      s/"[^"]*"/QUOTEDARG/g
      t a
      :b
      s/'\''[^'\'']*'\''/QUOTEDARG/g
      t b
      :c
      s/\$\([^()]*\)/CMDSUB/g
      t c
      :d
      s/`[^`]*`/CMDSUB/g
      t d
    '
  fi
}

# Normalise a filesystem path: backslashes → forward slashes; Windows
# colon-drive form → lowercased Git-Bash MSYS mount form; collapse repeated
# separators; strip trailing slash (except for root). The classification
# regexes are written to match either separator, but normalising up front
# means the audit log has stable, comparable strings.
#
# Pure-bash implementation — no subprocess forks. On Git Bash MSYS each fork
# costs ~300-500ms (sometimes >1s under contention from parallel agents);
# the previous `printf | sed` pipe cost ~0.8s/call. This implementation runs
# in <20ms by using parameter expansion only. The slash-collapse loop is
# bounded by path length so a pathological "/////" input cannot spin.
# SCAFREL1:7A1 (whu6i3).
#
# Drive-letter → MSYS mount conversion (ADR-053 "Cross-platform path
# normalisation"): a hook that compares an absolute `file_path` against
# `git worktree list --porcelain` output faces two legitimate
# representations of the SAME path within a single invocation on Windows —
# `git` (under Git Bash) always emits MSYS mount form (`/c/Users/...`),
# while a `Write`/`Edit` tool_input.file_path from a Windows-native Claude
# Code process is typically colon-drive form (`C:/Users/...` or
# `C:\Users\...`). Without this conversion the two representations of the
# identical path never string-compare equal. Only a LEADING `<letter>:/`
# is converted (after the backslash pass above already turned any
# `<letter>:\` into `<letter>:/`) — this is deliberately narrower than a
# whole-string search so a colon appearing later in the path (rare, but
# possible in a URL-shaped argument) is left untouched.
kaichi_normalize_path() {
  local path="$1"
  # Convert backslashes (single and double) to forward slashes.
  path="${path//\\\\//}"
  path="${path//\\//}"
  # Leading Windows drive letter -> lowercased MSYS mount form.
  case "$path" in
    [A-Za-z]:/*)
      local _drive="${path:0:1}"
      # ${_drive,,} (bash-4.0+ case-modification expansion) is not used here:
      # stock macOS /bin/bash is 3.2.57 and every hook sources this library
      # via a bare `bash`/`#!/bin/bash` token off PATH, so a bash-4-only
      # construct would fail to parse (not just misbehave) on a default
      # macOS machine. `tr` is portable POSIX and only runs once per call.
      _drive=$(printf '%s' "$_drive" | tr '[:upper:]' '[:lower:]')
      path="/${_drive}${path:2}"
      ;;
  esac
  # Collapse multiple slashes — pure bash, no fork. Each pass halves
  # consecutive-slash runs; for any sane filesystem path one or two
  # passes terminate.
  while [ "${path/\/\//}" != "$path" ]; do
    path="${path//\/\//\/}"
  done
  # Strip trailing slash (unless the whole path is "/").
  if [ ${#path} -gt 1 ]; then
    path="${path%/}"
  fi
  printf '%s' "$path"
}

# Classify a path. Emits "hard", "soft", or "unprotected".
#
# Pure-bash regex match via the `[[ =~ ]]` operator — no `printf | grep`
# fork. The classification regexes (`KAICHI_HARD_RE`, `KAICHI_SOFT_RE`)
# are POSIX-ERE compatible with bash's regex engine; the original
# `grep -qiE` form was case-insensitive but the path family the
# classifier accepts (`.kaichi/cards/`, `.kaichi/roadmap/`, etc.) is
# entirely lowercase ASCII in practice so case-folding is unnecessary.
# If a case-insensitive match is later required, lowercase the input
# with `$(printf '%s' "$path" | tr '[:upper:]' '[:lower:]')` (the same
# portable `tr` pattern used by the drive-letter branch above, NOT the
# bash-4.0+ `${path,,}` case-modification expansion — that construct
# fails to parse on stock macOS bash 3.2, exactly the regression fixed
# in commit aa91cfafd 30 lines above) before the comparison rather than
# re-introducing the fork.
# SCAFREL1:7A1 (whu6i3) — pre-fix cost was ~0.74s/call on Git Bash MSYS.
kaichi_classify_protected_path() {
  local path="$1"
  if [[ "$path" =~ $KAICHI_HARD_RE ]]; then
    echo "hard"
  elif [[ "$path" =~ $KAICHI_SOFT_RE ]]; then
    echo "soft"
  else
    echo "unprotected"
  fi
}

# Classify a git subcommand. Emits "read", "meta", or "write".
#
# Pure-bash regex match (no `printf | grep` fork). See
# `kaichi_classify_protected_path` for the same fork-elimination
# rationale. SCAFREL1:7A1 (whu6i3).
kaichi_classify_git_subcommand() {
  local subcmd="$1"
  if [[ "$subcmd" =~ $KAICHI_READ_CLASS_RE ]]; then
    echo "read"
  elif [[ "$subcmd" =~ $KAICHI_META_CLASS_RE ]]; then
    echo "meta"
  else
    echo "write"
  fi
}

# Classify a Claude Code tool name by *dispatch branch* — the shape of its
# tool_input payload as far as the validate-* PreToolUse hooks are concerned.
# Single source of truth for "which branch does this hook take?" across the
# whole hook family (ADR-054 §Decision 1 + SCAFREL1/45r1u4 review).
#
# Returns exactly one of:
#   file_path  — payload carries tool_input.file_path; classify by path.
#                Tools: Write, Edit, MultiEdit, NotebookEdit. MultiEdit's
#                payload carries a single file_path plus an `edits` array —
#                the file_path decode is identical to Write/Edit's, so it
#                joins the same branch (ADR-053 Card B, SCAFREL2 n2ahtc).
#   command    — payload carries tool_input.command; classify by command text.
#                Tools: Bash, PowerShell. PowerShell is intentionally HERE and
#                NOT in file_path: the PowerShell tool payload is a command
#                string, not a file_path. Routing it through file_path is the
#                xosv96 B1 defect surface — kaichi_decode_file_path returns
#                empty for PowerShell and the hook silently passes (`o3z0mx`
#                regression). The shared classifier is the structural fix:
#                future hooks inherit this decision automatically instead of
#                each re-discovering the PowerShell-routes-as-command rule.
#   discovery  — read-only / discovery tools that never need protection.
#                Tools: Read, Grep, Glob, ToolSearch.
#
# Unknown tool names default to `discovery` (conservative-allow). MCP tool
# names (`mcp__*`) also default to `discovery` — MCP server tools mutate
# kaichi state through the validated MCP code path, not by writing to disk
# directly, so they never need PreToolUse protection.
kaichi_classify_tool_dispatch() {
  local tool_name="$1"
  case "$tool_name" in
    Write|Edit|MultiEdit|NotebookEdit)
      echo "file_path"
      ;;
    Bash|PowerShell)
      echo "command"
      ;;
    Read|Grep|Glob|ToolSearch)
      echo "discovery"
      ;;
    mcp__*)
      echo "discovery"
      ;;
    *)
      # Conservative default: unknown tools cannot be classified, so treat
      # them as discovery (silently pass). Better to under-block than to
      # over-block legitimate new tools.
      echo "discovery"
      ;;
  esac
}

# kaichi_check_bypass_sentinel HOOK TARGET
#
# CONTRACT: writes to stdout IF AND ONLY IF it returns 0, and what it writes
# is the consumed sentinel's basename with no trailing newline.
#
# STDOUT HAS TWO OWNERS, and both of them break on a stray byte:
#   1. Call sites read stdout in place of the exit status
#      (`SENTINEL_ID=$(...)`; tested via `$?` or `[ -n "$SENTINEL_ID" ]`), so
#      a byte printed on a failure path is an ALLOW — it fails the guard OPEN.
#   2. Under KAICHI_HARNESS=hermes, the hook's stdout is the BLOCK CHANNEL:
#      kaichi_block_exit writes {"action":"block","message":...} there and
#      exits 0. A stray byte makes that payload unparseable, and a harness
#      that cannot parse a block does not block — open again, by a second
#      route.
# Never call this with stderr redirected into stdout (no `2>&1`, no `2>` at
# all, on the call). A tripwire rejects it.
#
# RETURN CODES carry the refusal condition across a $( ) boundary, which a
# shell variable cannot (a subshell hands nothing back to its caller):
#   0  consumed          stdout = consumed sentinel basename
#   1  no store          stdout empty
#   2  no match, INCLUDING a pass lost to a racer   stdout empty
#   3  clock unavailable (`date +%s` failed)        stdout empty
# Every exit path maps to exactly one code. Codes 1 and 3 were one code
# before this change, which is how a refusal could name a store that
# existed. An unrecognised code gets the fail-closed generic refusal from
# kaichi_bypass_refusal_line, never the friendlier of two sentences
# (ADR-098's disposition rule transferred by analogy).
# These are FUNCTION returns, unrelated to the hook process's own
# exit-2-means-block convention.
#
# Delegates workspace resolution to _kaichi_workspace_root (DD-113 Phase 3) —
# a pass minted in the parent of a linked worktree is redeemable from inside
# that worktree because both sides resolve to the same root.
#
# Scans `.kaichi/audit/bypasses/*.json` for a sentinel whose JSON body
# matches (`"hook": "$1"`, `"target": "$2"`) AND is within its TTL window.
# On hit, attempts atomic-rename to `.consumed-<ts_ns>.json` — exactly one
# of N concurrent hooks wins the rename; the loser sees the source missing
# and continues scanning (falls out of the loop to the no-match code, 2).
#
# On successful consume, the caller is expected to call
# `kaichi_audit_consumed_append` with the consumed-sentinel basename to
# record the bypass. Diagnostics go to stderr, and the guard's own composed
# refusal gets the distinguishing line as a VALUE from
# kaichi_bypass_refusal_line (below) — never from this function's stdout.
#
# Design (ADR-054 §"MCP sentinel write-and-consume protocol"; DD-113 §D5/D5a):
#   - JSON parsing uses grep+sed (jq-free). The sentinel format is
#     written by the MCP tool with stable key order so the simple
#     regex matchers are sufficient. If jq is on PATH it is preferred
#     (more robust on exotic inputs).
#   - TTL is checked against `created_iso` + `ttl_seconds`. If `date -d`
#     is unavailable (BSD/macOS without coreutils), the function falls
#     back to extracting the ts_ns embedded in the sentinel filename.
#   - The atomic rename IS the lock — POSIX rename is atomic; NTFS
#     rename is rename-or-fail. No flock needed for race resolution.
kaichi_check_bypass_sentinel() {
  local hook="$1" target="$2"
  # Declare-and-assign in one step (SC2155) is kept here deliberately: the
  # workspace_layout_corpus.py xtrace probe scrapes this exact "local
  # workspace=<resolved value>" trace line as its fork-count region opener,
  # and _kaichi_workspace_root never fails in a way this call site checks
  # for, so there is no return value being masked in practice.
  # shellcheck disable=SC2155
  local workspace="$(_kaichi_workspace_root)"
  local bypasses_dir="$workspace/.kaichi/audit/bypasses"
  [ -d "$bypasses_dir" ] || return 1

  local now_s
  now_s=$(date +%s 2>/dev/null) || return 3

  # Read each *.json sentinel (skip *.consumed-*.json and *.tmp).
  local sentinel
  for sentinel in "$bypasses_dir"/*.json; do
    [ -f "$sentinel" ] || continue
    case "$sentinel" in
      *.consumed-*.json) continue ;;
      *.json.tmp)        continue ;;
    esac

    # Read body once.
    local body
    body=$(cat "$sentinel" 2>/dev/null) || continue
    [ -n "$body" ] || continue

    # Extract sentinel hook + target. jq if available, else grep+sed.
    local sentinel_hook sentinel_target
    if command -v jq >/dev/null 2>&1; then
      sentinel_hook=$(printf '%s' "$body" | jq -r '.hook // empty' 2>/dev/null)
      sentinel_target=$(printf '%s' "$body" | jq -r '.target // empty' 2>/dev/null)
    else
      sentinel_hook=$(printf '%s' "$body" \
        | grep -oE '"hook"[[:space:]]*:[[:space:]]*"[^"]*"' \
        | head -1 | sed 's/.*: *"//;s/"$//')
      sentinel_target=$(printf '%s' "$body" \
        | grep -oE '"target"[[:space:]]*:[[:space:]]*"[^"]*"' \
        | head -1 | sed 's/.*: *"//;s/"$//')
    fi
    [ "$sentinel_hook" = "$hook" ] || continue
    [ "$sentinel_target" = "$target" ] || continue

    # TTL gate. Extract created_iso + ttl_seconds; fall back to filename
    # ts_ns if `date -d` can't parse ISO-8601 (BSD/macOS plain `date`).
    local ttl_s
    if command -v jq >/dev/null 2>&1; then
      ttl_s=$(printf '%s' "$body" | jq -r '.ttl_seconds // 300' 2>/dev/null)
    else
      ttl_s=$(printf '%s' "$body" \
        | grep -oE '"ttl_seconds"[[:space:]]*:[[:space:]]*[0-9]+' \
        | head -1 | sed 's/.*: *//')
    fi
    [ -n "$ttl_s" ] || ttl_s=300

    local created_s=""
    local created_iso
    if command -v jq >/dev/null 2>&1; then
      created_iso=$(printf '%s' "$body" | jq -r '.created_iso // empty' 2>/dev/null)
    else
      created_iso=$(printf '%s' "$body" \
        | grep -oE '"created_iso"[[:space:]]*:[[:space:]]*"[^"]*"' \
        | head -1 | sed 's/.*: *"//;s/"$//')
    fi
    if [ -n "$created_iso" ]; then
      # GNU date parses ISO-8601 via -d. BSD/macOS date (-j -f, strptime) does
      # not accept Python isoformat() output as-is: %z rejects the ':' in the
      # '+00:00' offset and there is no strptime token for fractional seconds.
      # Normalize first — strip fractional seconds, 'Z' -> '+0000', drop the
      # offset colon — otherwise a valid sentinel is mis-read as unparsable,
      # falls back to the filename timestamp, and can be wrongly expired
      # (observed as the macOS hook-selftest failure, card 4y5bc5).
      local iso_norm
      iso_norm=$(printf '%s' "$created_iso" \
        | sed -e 's/\.[0-9]*//' -e 's/Z$/+0000/' \
              -e 's/\([+-][0-9][0-9]\):\([0-9][0-9]\)$/\1\2/')
      created_s=$(date -d "$created_iso" +%s 2>/dev/null) \
        || created_s=$(date -j -f '%Y-%m-%dT%H:%M:%S%z' "$iso_norm" +%s 2>/dev/null) \
        || created_s=""
    fi
    if [ -z "$created_s" ]; then
      # Fall back to filename ts_ns. Pattern: <sha>-<ts_ns>-<pid>.json
      local base ts_ns
      base=$(basename "$sentinel" .json)
      ts_ns=$(printf '%s' "$base" | awk -F'-' '{print $(NF-1)}')
      if [ -n "$ts_ns" ] && [ "${ts_ns}" -eq "${ts_ns}" ] 2>/dev/null; then
        # ts_ns is nanoseconds since epoch; reduce to seconds.
        created_s=$(( ts_ns / 1000000000 ))
      fi
    fi
    [ -n "$created_s" ] || continue

    local age=$(( now_s - created_s ))
    if [ "$age" -gt "$ttl_s" ]; then
      # Expired; let GC handle. Don't consume.
      continue
    fi

    # Atomic consume: claim via mkdir, then rename to .consumed-<ts_ns>.json.
    #
    # `mv` alone is NOT exactly-one-wins on Windows: Git Bash (cygwin) opens
    # files with FILE_SHARE_DELETE, so two racers that both reached this point
    # can BOTH rename the one sentinel — the loser's rename goes through its
    # already-open handle and succeeds after the winner's (observed on
    # windows-latest: two hooks consumed a single-use sentinel, card 1qf6om).
    # mkdir IS atomic-or-fail on every platform, so the claim dir is the race
    # resolver; the rename after it is uncontended. The claim dir is removed
    # on both outcomes; a crash between mkdir and mv leaves the sentinel
    # unclaimed-but-locked until its TTL expires and GC sweeps it.
    local consume_ts
    consume_ts=$(date +%s%N 2>/dev/null) || consume_ts="$now_s"
    local consumed="${sentinel%.json}.consumed-${consume_ts}.json"
    local claim="${sentinel}.claim"
    if ! mkdir "$claim" 2>/dev/null; then
      # Lost the claim race; try next sentinel.
      continue
    fi
    if mv "$sentinel" "$consumed" 2>/dev/null; then
      rmdir "$claim" 2>/dev/null || true
      # We won. Emit the consumed-basename on stdout for the hook's
      # audit row (used if the hook wants to record sentinel_id).
      printf '%s' "$(basename "$consumed")"
      return 0
    fi
    rmdir "$claim" 2>/dev/null || true
    # Source vanished between the glob and our claim; try next sentinel.
  done

  # No unexpired, unclaimed match — including a matching pass this loop lost
  # to a concurrent racer (the `continue` above). Code 2, never 1: the store
  # DOES exist (line 1151 already returned 1 if it did not), so a refusal
  # naming "no store" here would name a condition that did not fail.
  return 2
}

# kaichi_bypass_refusal_line CODE HOOK TARGET
#
# Pure formatter. Prints ONE line on stdout for the caller to fold into the
# message it hands kaichi_block_exit. Scans no store, consumes no sentinel,
# has no side effect; call it only after kaichi_check_bypass_sentinel has
# returned non-zero.
#   code 1: "No bypass store found at <root>/.kaichi/audit/bypasses"
#   code 2: "No unexpired pass for hook=<hook> target=\"<target>\""
#   code 3: "Bypass check could not determine the current time"
#   other:  "Bypass check failed for an unrecognised reason (code <n>)"
# <target> is printed exactly as given, so a mint call supplying the
# identical string redeems it verbatim (R5) — this function never
# transforms it.
#
# STDOUT HAS THE SAME TWO OWNERS kaichi_check_bypass_sentinel's docstring
# names above — the capture-form call sites and, under KAICHI_HARNESS=hermes,
# the block channel kaichi_block_exit writes to. ALWAYS CALL INSIDE $( ). A
# bare call puts this line on the hook's own stdout, corrupting the Hermes
# block payload exactly as a stray byte from the check function would — the
# formatter is the function an executor will be writing fresh call sites
# for, and its natural bare-call shape is exactly that hazard. A tripwire
# rejects any call not inside a command substitution.
kaichi_bypass_refusal_line() {
  local code="$1" hook="$2" target="$3"
  case "$code" in
    1)
      printf 'No bypass store found at %s/.kaichi/audit/bypasses' "$(_kaichi_workspace_root)"
      ;;
    2)
      printf 'No unexpired pass for hook=%s target="%s"' "$hook" "$target"
      ;;
    3)
      printf 'Bypass check could not determine the current time'
      ;;
    *)
      printf 'Bypass check failed for an unrecognised reason (code %s)' "$code"
      ;;
  esac
}

# Append one JSONL row to the named audit file with concurrency protection.
#
# Low-level entry point: callers compose the JSON row and pass it in. The
# library handles atomicity (flock or per-pid fallback), 3500-byte truncation,
# and 100MiB rotation. Failures never propagate to the caller (audit is
# observational; a write failure must not turn into a hook block).
#
# For the canonical hook-invocation schema, prefer
# `kaichi_audit_invocation_append` — it composes the row from named fields.
kaichi_audit_append() {
  local file="$1"
  local row="$2"
  [ -z "$file" ] && return 0
  [ -z "$row" ] && return 0
  _kaichi_atomic_append "$file" "$row"
}

# Append a canonical hook-invocation row to
# `.kaichi/audit/hook_invocations.jsonl`.
#
# Schema (ADR-054 §"Hook invocation audit log"):
#   {
#     "ts":                   ISO-8601 UTC,
#     "hook":                 hook script name,
#     "tool":                 tool_name from the payload (Write/Edit/Bash/...),
#     "classification":       one of block|pass|bypass|advisory|error,
#     "target":               path-or-fingerprint the hook keyed on,
#     "bypass_sentinel_id":   filename of consumed sentinel (if classification=bypass),
#     "exit_code":            exit code about to be emitted by the hook,
#     "handle":               the CURRENT invoker's handle, via _kaichi_handle() --
#                             always present, unaffected by DD-113 D6 below.
#     "reason":               the CONSUMED SENTINEL's stated reason (DD-113 D6) --
#                             present ONLY where $5/bypass_sentinel_id names a
#                             readable sentinel. A plain pass/block/advisory row
#                             has no sentinel and carries no "reason" key at all
#                             (additive field; absence is the common case, not
#                             an error).
#     "truncated":            true, ONLY if "target" or "reason" was cut to its
#                             composition-time byte budget (DD-113 D9); absent
#                             otherwise.
#   }
#
# `target` and (when present) `reason` are each bounded via
# `_kaichi_bound_field` before the row is assembled, so what reaches
# `_kaichi_atomic_append` already parses as JSON.
#
# Args (positional, all required except $5/$6 which may be empty):
#   $1 hook_name           e.g. "validate-no-direct-card-edit"
#   $2 tool_name           e.g. "Write"
#   $3 classification      block|pass|bypass|advisory|error
#   $4 target              path-or-fingerprint
#   $5 bypass_sentinel_id  optional; "" when classification != bypass
#   $6 exit_code           integer; "" implies 0
#
# This is the recommended call shape for hooks. The hook decides
# classification immediately before its `exit` call and writes the row in the
# same shell, so even crashed/killed hooks leave a record of intent if they
# reach the call point.
#
# Consume-pairing pattern (5ydhvn L1 fold):
#   sentinel_id=$(kaichi_check_bypass_sentinel "$hook" "$target") && {
#     kaichi_audit_consumed_append "$sentinel_id" "$hook" "$target"
#     kaichi_audit_invocation_append "$hook" "$tool" "bypass" "$target" "$sentinel_id" 0
#     exit 0
#   }
#
# Delegates workspace resolution to _kaichi_workspace_root (DD-113 Phase 3) —
# a hook firing in a linked worktree writes this row to the PARENT's log.
kaichi_audit_invocation_append() {
  local hook_name="$1"
  local tool_name="$2"
  local classification="$3"
  local target="$4"
  local sentinel_id="${5:-}"
  local exit_code="${6:-0}"

  local row_truncated=0

  local target_out target_bounded
  target_out="$(_kaichi_bound_field "$target")"
  [ "${target_out:0:1}" = "1" ] && row_truncated=1
  target_bounded="${target_out:1}"

  # DD-113 D6: reason is carried from the consumed sentinel, ONLY where one
  # exists -- a plain pass/block/advisory row has no sentinel and gets no
  # "reason" key at all (additive; absence is the common case).
  local reason_field=""
  if [ -n "$sentinel_id" ]; then
    local workspace sentinel_path body sentinel_reason=""
    workspace="$(_kaichi_workspace_root)"
    sentinel_path="$workspace/.kaichi/audit/bypasses/$sentinel_id"
    if [ -f "$sentinel_path" ]; then
      body=$(cat "$sentinel_path" 2>/dev/null) || body=""
      [ -n "$body" ] && sentinel_reason=$(_kaichi_decode_json_field "$body" '.reason' 'reason')
    fi
    if [ -n "$sentinel_reason" ]; then
      local reason_out reason_bounded
      reason_out="$(_kaichi_bound_field "$sentinel_reason")"
      [ "${reason_out:0:1}" = "1" ] && row_truncated=1
      reason_bounded="${reason_out:1}"
      reason_field=",\"reason\":\"$reason_bounded\""
    fi
  fi

  local truncated_suffix=""
  [ "$row_truncated" = "1" ] && truncated_suffix=',"truncated":true'

  local row
  row=$(printf '{"ts":"%s","hook":"%s","tool":"%s","classification":"%s","target":"%s","bypass_sentinel_id":"%s","exit_code":%s,"handle":"%s"%s%s}' \
    "$(_kaichi_json_escape "$(_kaichi_timestamp)")" \
    "$(_kaichi_json_escape "$hook_name")" \
    "$(_kaichi_json_escape "$tool_name")" \
    "$(_kaichi_json_escape "$classification")" \
    "$target_bounded" \
    "$(_kaichi_json_escape "$sentinel_id")" \
    "${exit_code:-0}" \
    "$(_kaichi_json_escape "$(_kaichi_handle)")" \
    "$reason_field" \
    "$truncated_suffix")

  local audit_path
  audit_path="$(_kaichi_workspace_root)/.kaichi/audit/hook_invocations.jsonl"
  _kaichi_atomic_append "$audit_path" "$row"
}

# Append a sentinel-consumed audit row.
#
# Called by the hook that wins the sentinel-consume rename race, immediately
# before exiting 0. The companion call to `kaichi_audit_invocation_append`
# with classification=bypass records the bypass in the canonical
# hook-invocations log as well; the consumed log is the focused per-sentinel
# trail. Delegates workspace resolution to _kaichi_workspace_root (DD-113
# Phase 3) so a redemption from a linked worktree lands its row in the
# PARENT's log rather than the worktree's own (untracked, discarded) copy.
#
# Attribution is COPIED from the consumed sentinel, never re-derived
# (DD-113 D6). `kaichi_check_bypass_sentinel` has already renamed the
# winning sentinel to `<name>.consumed-<ts>.json` before handing this
# function that basename, so it sits at a known path --
# `<workspace>/.kaichi/audit/bypasses/<sentinel_id>` -- and its `reason` and
# `agent_handle` are the ones the MCP mint side (`allow_hook_bypass_once`)
# already resolved correctly. The previous implementation instead
# re-derived the handle from the OPERATOR's current `_kaichi_handle()` --
# not the sentinel's -- under a JSON key nothing on the Python side ever
# wrote, which is why every parsed row read `"handle":"unknown"` regardless
# of who actually asked.
#
# Where `sentinel_id` is empty or the sentinel file cannot be read, `reason`
# and `agent_handle` are written as the JSON literal `null` -- absent, not
# the string `"unknown"` -- so a reader can tell "kaichi could not attribute
# this row" from "the sentinel recorded an anonymous actor" (a value the
# mint side can legitimately write and this function must not collide with).
#
# `target` and (if the sentinel yielded one) `reason` are each bounded via
# `_kaichi_bound_field`'s composition-time byte budget (DD-113 D9); a row
# with a bounded field carries `"truncated":true`.
kaichi_audit_consumed_append() {
  local sentinel_id="$1"
  local hook_name="$2"
  local path_or_fp="$3"

  local workspace
  workspace="$(_kaichi_workspace_root)"

  local sentinel_reason="" sentinel_agent_handle=""
  if [ -n "$sentinel_id" ]; then
    local sentinel_path="$workspace/.kaichi/audit/bypasses/$sentinel_id"
    if [ -f "$sentinel_path" ]; then
      local body
      body=$(cat "$sentinel_path" 2>/dev/null) || body=""
      if [ -n "$body" ]; then
        sentinel_reason=$(_kaichi_decode_json_field "$body" '.reason' 'reason')
        sentinel_agent_handle=$(_kaichi_decode_json_field "$body" '.agent_handle' 'agent_handle')
      fi
    fi
  fi

  local row_truncated=0

  local target_out target_bounded
  target_out="$(_kaichi_bound_field "$path_or_fp")"
  [ "${target_out:0:1}" = "1" ] && row_truncated=1
  target_bounded="${target_out:1}"

  local reason_json
  if [ -n "$sentinel_reason" ]; then
    local reason_out reason_bounded
    reason_out="$(_kaichi_bound_field "$sentinel_reason")"
    [ "${reason_out:0:1}" = "1" ] && row_truncated=1
    reason_bounded="${reason_out:1}"
    reason_json="\"$reason_bounded\""
  else
    reason_json="null"
  fi

  local agent_handle_json
  if [ -n "$sentinel_agent_handle" ]; then
    agent_handle_json="\"$(_kaichi_json_escape "$sentinel_agent_handle")\""
  else
    agent_handle_json="null"
  fi

  local truncated_suffix=""
  [ "$row_truncated" = "1" ] && truncated_suffix=',"truncated":true'

  local row
  row=$(printf '{"timestamp":"%s","sentinel_id":"%s","hook_name":"%s","target":"%s","reason":%s,"agent_handle":%s%s}' \
    "$(_kaichi_json_escape "$(_kaichi_timestamp)")" \
    "$(_kaichi_json_escape "$sentinel_id")" \
    "$(_kaichi_json_escape "$hook_name")" \
    "$target_bounded" \
    "$reason_json" \
    "$agent_handle_json" \
    "$truncated_suffix")

  local audit_path
  audit_path="$workspace/.kaichi/audit/bypasses_consumed.jsonl"
  _kaichi_atomic_append "$audit_path" "$row"
}

# ---------------------------------------------------------------------------
# Harness selection + block-output envelope (HERMPAR1 step 8A)
# ---------------------------------------------------------------------------
# kaichi's guard scripts run under two harnesses that signal a "block" through
# incompatible channels:
#   - Claude Code reads a hook's decision from stderr text + a non-zero exit
#     (exit 2 = block).
#   - Hermes reads the decision from a JSON object on *stdout*
#     ({"action":"block","message":...}); a non-zero exit alone does NOT block a
#     Hermes tool call. The native block key is `message` (not `reason`).
# `kaichi_block_exit` is the single choke point every block site funnels
# through, so the harness-shape decision lives in exactly one place and the
# Claude path stays byte-identical to its pre-refactor form.

# Return the active harness name. Defaults to "claude" so every existing
# (Claude) deployment behaves exactly as before with no env set. The Hermes
# project plugin exports KAICHI_HARNESS=hermes.
kaichi_harness() {
  printf '%s' "${KAICHI_HARNESS:-claude}"
}

# Resolve the project-directory anchor in a harness-neutral way. Hermes exports
# KAICHI_PROJECT_DIR=<repo root>; Claude exports CLAUDE_PROJECT_DIR; a bare shell
# falls back to $PWD. Additive — Claude's CLAUDE_PROJECT_DIR read is preserved as
# the second link in the chain, so existing behaviour is unchanged.
kaichi_project_dir() {
  printf '%s' "${KAICHI_PROJECT_DIR:-${CLAUDE_PROJECT_DIR:-$PWD}}"
}

# Emit a fully-composed block message in the running harness's dialect, then
# exit. Claude: the message on stderr + exit 2 (byte-identical to the historical
# per-site echo+exit 2). Hermes: {"action":"block","message":"<message>"} on
# stdout + exit 0 — on Hermes the stdout JSON is the load-bearing block signal,
# not the exit code. The caller must have already recorded the block
# classification (kaichi_audit_mark_block) BEFORE calling: on Hermes the process
# exits 0, so the audit EXIT-trap records classification:block with exit_code:0,
# and "was this blocked?" is answered by the classification field, never the
# exit code.
# Usage: kaichi_block_exit "<fully-composed message>"
kaichi_block_exit() {
  local message="$1"
  case "$(kaichi_harness)" in
    hermes)
      printf '{"action":"block","message":"%s"}\n' "$(_kaichi_json_escape "$message")"
      exit 0
      ;;
    *)
      printf '%s\n' "$message" >&2
      exit 2
      ;;
  esac
}

# Emit a canonical block message and exit. The hook caller decides whether to
# call this — the library just formats consistently and routes through the
# harness-parametric choke point (kaichi_block_exit) so Claude and Hermes each
# get the right dialect. Message wording is unchanged from the historical form
# except for the optional bypass-refusal line (DD-113 D5a).
# Usage: kaichi_emit_block REASON PATH MCP_SUGGESTION [REFUSAL_LINE]
# REFUSAL_LINE is the caller's kaichi_bypass_refusal_line output (called
# INSIDE a $( ) capture at the call site) — this function only folds the
# already-composed value in; it never calls the formatter itself.
kaichi_emit_block() {
  local reason="$1"
  local path="$2"
  local mcp_suggestion="${3:-}"
  local refusal_line="${4:-}"
  # Compose the (unchanged) message text, then hand it to the choke point.
  # Capturing the historical echo sequence guarantees the Claude stderr bytes
  # are identical: command substitution strips the trailing newline, and
  # kaichi_block_exit re-adds exactly one.
  local message
  message=$(
    echo "BLOCKED: $reason"
    if [ -n "$path" ]; then
      echo "  Path: $path"
    fi
    if [ -n "$refusal_line" ]; then
      echo "  $refusal_line"
    fi
    if [ -n "$mcp_suggestion" ]; then
      echo "  Use $mcp_suggestion instead."
    fi
    echo "  To allow a one-off legitimate edit, call the corresponding"
    echo "  mcp__kaichi__allow_*_once tool before retrying. (See ADR-054.)"
  )
  kaichi_block_exit "$message"
}

# Emit a stderr advisory (no exit). Soft-protected path warning.
kaichi_emit_advisory() {
  local reason="$1"
  local path="$2"
  echo "NOTE: $reason" >&2
  if [ -n "$path" ]; then
    echo "  Path: $path" >&2
  fi
}

# Emit a one-shot DEPRECATED stderr warning for any legacy env-var bypass
# that the operator has set in the environment. ADR-054 supersedes the
# env-var family with the `mcp__kaichi__allow_hook_bypass_once` MCP tool, and
# none of these variables changes any guard's verdict any more (the three
# residue branches that read KAICHI_ALLOW_CWD_PIN_BYPASS, KAICHI_CWD_PIN_HOOK_MODE
# and KAICHI_FORGE_GUARD_MODE were removed BYPRCH1/tw6fl1, and the other two
# names below were already dead before that) — this function still *reads*
# each one, solely to warn an operator who sets one that it does nothing.
#
# Silent removal would just produce silent block-failures — the next
# hook invocation that the env-var would have bypassed now rejects with
# no clue why the previously-working escape stopped working. The warning
# names the deprecated variable, the canonical MCP-tool replacement, and
# the ADR.
#
# Idempotent: a single hook invocation may source the library once and
# decode multiple branches; the warning fires only once per environment
# variable per hook process via a `_KAICHI_DEPRECATED_<VAR>_EMITTED` sentinel
# (one variable per sentinel so multiple deprecated vars set together each
# get their own line).
#
# Called automatically at library-load time; no explicit invocation needed.
kaichi_emit_env_deprecation() {
  local var msg replacement
  # Five names as of BYPRCH1/tw6fl1 (added KAICHI_FORGE_GUARD_MODE — the third
  # removed residue branch — to the two already carried below).
  for var in KAICHI_ALLOW_DIRECT_EDIT KAICHI_ALLOW_CWD_PIN_BYPASS KAICHI_CWD_PIN_HOOK_MODE KAICHI_ALLOW_WORKTREE_BYPASS KAICHI_FORGE_GUARD_MODE; do
    # Skip unset variables (the empty-string default keeps `set -u` safe).
    local val
    eval "val=\"\${$var:-}\""
    [ -n "$val" ] || continue

    # Per-process idempotency: emit at most once per (process, var).
    local sentinel="_KAICHI_DEPRECATED_${var}_EMITTED"
    eval "local already=\"\${$sentinel:-}\""
    [ -z "$already" ] || continue
    eval "$sentinel=1"

    case "$var" in
      KAICHI_ALLOW_DIRECT_EDIT)
        replacement='mcp__kaichi__allow_hook_bypass_once(hook_name="validate-no-direct-kaichi-state-edit", target=..., reason=...)'
        ;;
      KAICHI_ALLOW_CWD_PIN_BYPASS)
        replacement='mcp__kaichi__allow_hook_bypass_once(hook_name="cwd-pin-check", target=..., reason=...)'
        ;;
      KAICHI_CWD_PIN_HOOK_MODE)
        replacement='mcp__kaichi__allow_hook_bypass_once(hook_name="cwd-pin-check", target=..., reason=...)'
        ;;
      KAICHI_ALLOW_WORKTREE_BYPASS)
        replacement='mcp__kaichi__allow_hook_bypass_once(hook_name=..., target=..., reason=...)'
        ;;
      KAICHI_FORGE_GUARD_MODE)
        replacement='mcp__kaichi__allow_hook_bypass_once(hook_name="forge-action-guard", target=..., reason=...)'
        ;;
      *)
        replacement='mcp__kaichi__allow_hook_bypass_once(hook_name=..., target=..., reason=...)'
        ;;
    esac

    msg="DEPRECATED: env-var bypass $var is no longer honoured. Use $replacement instead."
    echo "$msg" >&2
    echo "  See ADR-054 §Decision 3 for the migration rationale." >&2
  done
}

# Fire the deprecation emit automatically on library load. This places the
# warning at the start of every hook invocation that sources the library,
# which is the right time — before the hook makes any decision the operator
# might have expected the env-var to influence. Disable via
# KAICHI_HOOK_INPUT_SUPPRESS_DEPRECATION=1 for self-test contexts that
# intentionally set the env-vars to exercise legacy code paths.
if [ -z "${KAICHI_HOOK_INPUT_SUPPRESS_DEPRECATION:-}" ]; then
  kaichi_emit_env_deprecation
fi

# ---------------------------------------------------------------------------
# Hook-invocation audit auto-wiring (SCAFREL1/bgv98b)
# ---------------------------------------------------------------------------
# `kaichi_audit_init HOOK_NAME TOOL_NAME` registers an EXIT trap that emits
# exactly one canonical hook-invocation row when the hook process terminates
# — regardless of which `exit` statement is taken, including the implicit
# `exit 2` inside `kaichi_emit_block` and any early-return read/discovery
# branch. The hook updates classification state through helpers below; the
# trap reads the final state and the propagated `$?` for the exit_code.
#
# Design: every hook in scope must call `kaichi_audit_init` immediately
# after sourcing this library. Pre-existing hooks already have many `exit`
# points; routing every path through a manually-placed audit call is a
# maintenance liability (the drift-guard test in
# tests/hooks/test_audit_invocation_wiring.py exists because we've already
# shipped one hook that forgot the wiring). A trap is the structural
# solution.
#
# State variables (all `_KAICHI_AUDIT_*` are owned by this subsystem):
#   _KAICHI_AUDIT_INIT          1 if init ran (suppresses double-emit).
#   _KAICHI_AUDIT_HOOK          hook name passed to init.
#   _KAICHI_AUDIT_TOOL          tool name passed to init (mutable via _set_tool).
#   _KAICHI_AUDIT_CLASS         classification (default "pass"; updated to
#                               "block"/"bypass"/"advisory"/"error" by helpers).
#   _KAICHI_AUDIT_TARGET        path-or-fingerprint (default "").
#   _KAICHI_AUDIT_SENTINEL_ID   sentinel filename (set on bypass).
#   _KAICHI_AUDIT_FIRED         1 after the trap has emitted (idempotent).

# Initialise the audit auto-wiring. Call once per hook, right after sourcing
# the library. Safe to call again — second call is a no-op.
kaichi_audit_init() {
  if [ "${_KAICHI_AUDIT_INIT:-0}" = "1" ]; then
    return 0
  fi
  _KAICHI_AUDIT_INIT=1
  _KAICHI_AUDIT_HOOK="${1:-unknown-hook}"
  _KAICHI_AUDIT_TOOL="${2:-}"
  _KAICHI_AUDIT_CLASS="pass"
  _KAICHI_AUDIT_TARGET=""
  _KAICHI_AUDIT_SENTINEL_ID=""
  _KAICHI_AUDIT_FIRED=0
  # shellcheck disable=SC2064
  trap "_kaichi_audit_trap_emit \$?" EXIT
}

# Update the tool_name after init (hooks decode the payload AFTER calling
# init, so init's tool argument is usually the empty string and this setter
# fills it in once the decode lands).
kaichi_audit_set_tool() {
  _KAICHI_AUDIT_TOOL="${1:-$_KAICHI_AUDIT_TOOL}"
}

# Update the target (path or fingerprint the hook keyed on). Idempotent.
kaichi_audit_set_target() {
  _KAICHI_AUDIT_TARGET="${1:-$_KAICHI_AUDIT_TARGET}"
}

# Mark the invocation as a block. Hooks call this immediately before invoking
# `kaichi_emit_block` (or any other path that exits non-zero with intent).
kaichi_audit_mark_block() {
  _KAICHI_AUDIT_CLASS="block"
  if [ -n "${1:-}" ]; then
    _KAICHI_AUDIT_TARGET="$1"
  fi
}

# Mark the invocation as a bypass. Hooks call this when they consume a
# bypass sentinel or accept a legacy env-var override.
kaichi_audit_mark_bypass() {
  _KAICHI_AUDIT_CLASS="bypass"
  if [ -n "${1:-}" ]; then
    _KAICHI_AUDIT_SENTINEL_ID="$1"
  fi
  if [ -n "${2:-}" ]; then
    _KAICHI_AUDIT_TARGET="$2"
  fi
}

# Mark the invocation as an advisory (soft-protected warn, advisory-mode
# allow). Distinct from "pass" because it indicates the hook had something
# to say even though it exited 0.
kaichi_audit_mark_advisory() {
  _KAICHI_AUDIT_CLASS="advisory"
  if [ -n "${1:-}" ]; then
    _KAICHI_AUDIT_TARGET="$1"
  fi
}

# Internal trap handler. Emits the canonical row once with the propagated
# exit code, then re-exits with the same code so the trap is transparent.
_kaichi_audit_trap_emit() {
  local rc="${1:-0}"
  if [ "${_KAICHI_AUDIT_FIRED:-0}" = "1" ]; then
    return 0
  fi
  _KAICHI_AUDIT_FIRED=1
  # If the hook never updated the classification but exited non-zero, treat
  # the exit as an error (something killed the script before it reached a
  # classification decision). Exit 0 with default state = pass.
  local cls="${_KAICHI_AUDIT_CLASS:-pass}"
  if [ "$cls" = "pass" ] && [ "$rc" != "0" ]; then
    cls="error"
  fi
  kaichi_audit_invocation_append \
    "${_KAICHI_AUDIT_HOOK:-unknown-hook}" \
    "${_KAICHI_AUDIT_TOOL:-}" \
    "$cls" \
    "${_KAICHI_AUDIT_TARGET:-}" \
    "${_KAICHI_AUDIT_SENTINEL_ID:-}" \
    "$rc"
}
