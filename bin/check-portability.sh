#!/usr/bin/env bash
# check-portability.sh — fail the build when a script reintroduces a macOS-only assumption.
#
# WHY THIS EXISTS. Portability regresses the moment someone authors a new script on a Mac, which
# is every time. The fixes in this repo will rot within weeks without a guard, and the guard has
# to be cheap enough to run on every commit.
#
# WHY THIS IS NOT AN mxcli .star LINT RULE. It was specified as one. It cannot be one: the
# Starlark API exposed to `mxcli lint` is entirely Mendix-model-scoped — entities(), microflows(),
# activities_for(), refs_to() over .mxcli/catalog.db — with no filesystem access of any kind
# (verified 2026-08-18 against .ai-context/skills/write-lint-rules.md and both rules in
# lint-rules/). A rule that reads shell scripts has nothing to read them with. So this is a shell
# script, run from tests/run-tests.sh and installable as a pre-commit hook, and it needs no
# per-project copy mechanism to reach anyone.
#
#   bin/check-portability.sh            # check the toolkit's own scripts
#   bin/check-portability.sh <dir>...   # check somewhere else
#
# Exit 0 clean, 1 violations found.
#
# NOT on the denylist, and deliberately:
#   date -r <file>   BSD and GNU both accept it, verified by running both. Banning it would
#                    hand the reader a false positive to suppress forever, and a denylist that
#                    cries wolf gets switched off — which is how the lint gate died last time.
#   xargs -0         supported by BSD and GNU xargs alike.

set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# TARGET_ARGS is what find walks (an array: a path holding a space must stay one argument, #927);
# TARGETS is the same list joined, for messages only.
if [ "$#" -gt 0 ]; then TARGET_ARGS=("$@"); else TARGET_ARGS=("$ROOT/bin" "$ROOT/project-bin" "$ROOT/claude-hooks" "$ROOT/tests"); fi
TARGETS="${TARGET_ARGS[*]}"

VIOLATIONS=0
SCANNED=0

# Files allowed to name a macOS-only tool, because driving Studio Pro on macOS IS their job.
# A file is listed here by basename. Keep the list short and justify every addition.
is_exempt_macos_only() {
  case "$(basename "$1")" in
    save-sp.sh|restart-sp.sh|check-sp-health.sh|_common.sh|exec.sh|doctor.sh|check-portability.sh) return 0 ;;
    *) return 1 ;;
  esac
}
# Files allowed to contain the literal denied strings because they define or document the rule.
# _common.sh is here for the same reason portable.sh is: it now carries require_py for the
# project-side scripts, which cannot source portable.sh (no installer copies it into a project).
# The names python3/python/py appear there as the probe list and in the failure message.
# Tradeoff, accepted knowingly and identical to portable.sh's: a genuine hard-coded python3
# added to _common.sh later will not be flagged. Review that file by eye.
is_meta() {
  case "$(basename "$1")" in
    portable.sh|_common.sh|doctor.sh|check-portability.sh) return 0 ;;
    *) return 1 ;;
  esac
}

report() { printf '%s:%s: %s\n     %s\n' "$1" "$2" "$3" "$4"; VIOLATIONS=$((VIOLATIONS + 1)); }

# Strip comment lines and blank lines before matching, but keep original line numbers.
# Anchored on the line number: unanchored, any code line holding ":#" (a sed matching "N:## ")
# was dropped as a comment and never checked (#488).
code_lines() { grep -n '' "$1" | grep -v '^[0-9]*:[[:space:]]*#' ; }

while IFS= read -r f; do
  [ -f "$f" ] || continue
  SCANNED=$((SCANNED + 1))

  # 1. CRLF. Checked first: it makes every other finding moot.
  if ! tr -d '\r' < "$f" | cmp -s - "$f"; then
    report "$f" 1 "CRLF line endings" "bash fails on line 1. Ensure .gitattributes has *.sh text eol=lf."
  fi

  # 2. A bare $NAME followed directly by a non-ASCII byte (an em-dash, an ellipsis). In a
  # single-byte locale bash reads that byte as part of the variable NAME (macOS bash 3.2 did
  # it under en_US.UTF-8 too), so set -u aborts with "NAME<byte>: unbound variable" (#467:
  # status.sh --brief died before printing NEXT). Checked before is_meta: no file is exempt
  # from this one. Matched byte-wise (LC_ALL=C) so the result does not depend on the locale
  # it is meant to guard against. Fix: brace it, ${NAME}—.
  while IFS= read -r hit; do
    [ -n "$hit" ] || continue
    case "$hit" in *portability-ok:*) continue ;; esac
    report "$f" "${hit%%:*}" "bare \$NAME followed by a non-ASCII character" \
      'Brace the name: ${NAME}. A single-byte locale (and bash 3.2) reads the first byte as part of the name; set -u then aborts.'
  done <<EOF
$(code_lines "$f" | LC_ALL=C grep -E '^[0-9]+:.*\$[A-Za-z_][A-Za-z0-9_]*[^[:print:][:cntrl:]]')
EOF

  # 3. A case pattern with no leading "(" inside a $( ... ) command substitution. bash 3.2
  # (macOS /bin/bash) reads the pattern's unmatched ")" as the end of the substitution, and
  # bash -n cannot see it because 3.2 parses the substitution only when it runs (#552
  # script-owners.sh, #763 marketplace-check.sh: every exec of a domain-model script stopped).
  # Multi-line, so it is a whole-file scan (bin/lib/case-in-subst.awk), not a per-line match.
  # No file is exempt. Fix: the POSIX form, case "$x" in (pat) ... ;; esac.
  while IFS= read -r ln; do
    [ -n "$ln" ] || continue
    case "$(sed -n "${ln}p" "$f")" in (*portability-ok:*) continue ;; esac
    report "$f" "$ln" "case pattern without a leading ( inside \$(...) — breaks the substitution on bash 3.2" \
      'Write the pattern in the POSIX form with a leading paren: case "$x" in (pat) ... ;; esac.'
  done <<EOF
$(awk -f "$ROOT/bin/lib/case-in-subst.awk" "$f")
EOF

  is_meta "$f" && continue

  while IFS= read -r hit; do
    ln="${hit%%:*}"; txt="${hit#*:}"

    # Per-line opt-out: `# portability-ok: <reason>` trailing the offending line.
    #
    # is_meta exempts a WHOLE FILE, which is far too blunt for a script that legitimately
    # names an interpreter in one place and must still be checked everywhere else. The case
    # that forced this: project-bin/lint-gate.sh carries an inline require_py FALLBACK, for
    # projects whose _common.sh predates require_py and which sync will not overwrite. That
    # fallback has to probe python3/python/py by name — there is no other way to find an
    # interpreter — so the checker flagged the fix for the very defect it was checking for.
    # Whole-file exemption would then have blinded the checker to the rest of lint-gate.sh.
    #
    # The reason text is not parsed; requiring it is the point. An opt-out somebody had to
    # justify in writing is one a reviewer can argue with.
    case "$txt" in *portability-ok:*) continue ;; esac

    case "$txt" in
      *python3*|*' python '*)
        report "$f" "$ln" "hard-coded Python name" \
          'Source bin/lib/portable.sh, call require_py, and use "$PY". A name on PATH is not an interpreter on Windows.' ;;
    esac

    case "$txt" in
      *'stat -f'*)
        # The GNU form may sit on the adjacent line in EITHER direction: next line for a
        # BSD-first chain (backslash continuation), previous line for a GNU-first chain —
        # and GNU-first is the RECOMMENDED order, because on GNU `stat -f` doesn't fail, it
        # prints filesystem-info garbage, so a BSD-first fallback never fires (the
        # graph-sweep bug). Looking only forward flagged the very fix that repaired that
        # bug and turned master's CI red on 2026-08-31.
        nxt="$(sed -n "$((ln + 1))p" "$f" 2>/dev/null)"
        prv="$(sed -n "$((ln - 1))p" "$f" 2>/dev/null)"
        case "$prv$txt$nxt" in
          *'stat -c'*) : ;;  # BSD form with a GNU fallback within reach is fine
          *) report "$f" "$ln" "BSD-only stat -f with no GNU fallback" \
               'Use portable_file_size / portable_file_mtime_iso from bin/lib/portable.sh, or add || stat -c.' ;;
        esac ;;
    esac

    case "$txt" in
      *"sed -i ''"*)
        report "$f" "$ln" "BSD-only sed -i ''" \
          'GNU sed reads the next argument as the script. Write to a temp file and mv it.' ;;
    esac

    case "$txt" in
      *'readlink -f'*)
        report "$f" "$ln" "readlink -f is GNU-only (absent on macOS)" \
          'Use cd "$(dirname "$x")" && pwd.' ;;
    esac

    # bash 3.2's $(...) scanner does not recognise a heredoc opened inside it: it scans
    # the body as shell text while hunting for the matching ')', so a stray apostrophe or
    # quote in the body breaks the parse on macOS's default bash — invisible to bash -n on
    # any machine that only has bash 5 (real incident: bin/wire-company-brain.sh, a
    # "company's" in the block text). Strip the two lookalikes first: a `<<<` here-string
    # (no heredoc body, just overlaps `<<`) and `$((...))` arithmetic (its `<<` is a
    # bit-shift) — both false-triggered the raw pattern in testing.
    case "$txt" in
      *'$('*'<<'*)
        _pc="$(printf '%s' "$txt" | sed -e 's/<<<//g' -e 's/\$(([^)]*))//g')"
        if grep -Eq -- '\$\([^)]*<<[^<]' <<<"$_pc"; then
          report "$f" "$ln" "heredoc opened inside \$(...) — unparseable on bash 3.2" \
            "Read the heredoc into a variable first (IFS= read -r -d '' var <<EOF ... EOF), then use \"\$var\" inside \$(...)."
        fi ;;
    esac

    case "$txt" in
      *'mapfile '*|*'readarray '*)
        report "$f" "$ln" "mapfile/readarray need bash 4 (macOS ships 3.2)" \
          'Use: arr=(); while IFS= read -r x; do arr+=("$x"); done < <(cmd)' ;;
    esac

    # awk -v processes escape sequences in the VALUE (gawk warns and rewrites, mawk keeps the
    # backslash): a regex passed as -v re="^\\|..." became "^|..." under gawk — the GitHub
    # runner's awk — and matched every line (sync-project 2e rewrote a whole CLAUDE.local.md
    # with copies of one row, CI-only, 2026-09-12). Bracket expressions carry no backslash.
    case "$txt" in
      *awk*)
        # A backslash inside a $(...) substitution is the shell's, not the value's (e.g.
        # -v ok="$(... | tr '\n' ' ')"): strip substitutions before looking.
        if grep -Eq -- '-v [A-Za-z_][A-Za-z_0-9]*="[^"]*\\' <<<"$(printf '%s' "$txt" | sed 's/\$([^)]*)//g')"; then
          report "$f" "$ln" "backslash inside an awk -v value (gawk rewrites escapes, mawk does not)" \
            'Pass patterns without backslashes: [|] for a literal pipe, [.] for a dot, or read the regex from ENVIRON["re"].'
        fi ;;
    esac

    # \t inside a sed/grep bracket expression is not a tab. BSD/macOS sed reads [ \t] as
    # "space, backslash or t" (GNU sed alone expands it), and grep reads it that way on
    # every platform, so a trim stripped a trailing "t": Mod.ENUM_Product became
    # Mod.ENUM_Produc in context-pack.sh (#468). awk expands \t in a regex everywhere, so
    # only a bracket that FOLLOWS sed/grep on the line counts; a bracket inside a $'...'
    # string holds a real tab and is skipped.
    case "$txt" in
      *sed*'\t'*|*grep*'\t'*)
        if grep -Eq -- '(^|[^[:alnum:]_])(sed|grep)([[:space:]]|$)[^|]*\[[^]]*\\t' <<<"$txt" \
           && ! grep -Eq -- "\\\$'[^']*\\[[^]]*\\\\t" <<<"$txt"; then
          report "$f" "$ln" "\\t inside a sed/grep bracket expression (BSD: backslash or t, not tab)" \
            'Use [[:blank:]] (space or tab) or [[:space:]], or a real tab via $'"'"'\t'"'"'.'
        # The same \t outside a bracket, in a sed pattern or replacement (#488): BSD sed reads
        # it as a literal t, so bug-lookup.sh's s/^([0-9]+):## /\1\t/ fed awk -F'\t' no tab
        # and --index printed nothing on macOS. A $'...' string or a $(printf '\t') is a real
        # tab and is dropped first; an escaped \\t is a printed backslash, not a sed escape. The
        # span ends at | ; or &, so a later awk -F'\t' on the line is not blamed on the sed.
        # Known false negatives: a double-quoted "\\t" (the shell hands sed \t), a sed script
        # continued onto the next line with a backslash, and a \t after a ; or & inside the sed
        # script itself.
        elif grep -Eq -- '(^|[^[:alnum:]_])sed([[:space:]]|$)[^|;&]*(^|[^\\])\\t' \
               <<<"$(printf '%s' "$txt" | sed -e "s/\\\$'[^']*'//g" -e "s/\\\$(printf '[^']*')//g")"; then
          report "$f" "$ln" "\\t in a sed pattern or replacement (BSD sed: a literal t, not tab)" \
            'Put a real tab in the script: TAB=$'"'"'\t'"'"' and "s/a/${TAB}/", or do the edit in awk, which expands \t everywhere.'
        fi ;;
    esac

    case "$txt" in
      *'grep -P'*|*'grep -qP'*|*'grep -oP'*)
        report "$f" "$ln" "grep -P is GNU-only" \
          'BSD grep has no -P and errors out — silently, if stderr is discarded. Use perl -CSD or POSIX ERE.' ;;
    esac

    is_exempt_macos_only "$f" && continue
    case "$txt" in
      *osascript*|*'open -a'*|*/Applications/*|*pgrep*)
        report "$f" "$ln" "macOS-only command or path" \
          'Guard it behind a uname check and say plainly what happens on other platforms.' ;;
    esac
  done <<EOF
$(code_lines "$f")
EOF
done <<EOF
$(find "${TARGET_ARGS[@]}" -name '*.sh' -type f 2>/dev/null | sort)
EOF

# A checker that inspected nothing must not report a pass. Found 2026-08-18 by a parallel
# session: bin/lint-gate.sh pointed at a nonexistent project, mxcli exited 0, and the gate
# reported a clean PASS over an empty set. This script had the identical hole — a bad path or
# an empty directory printed "clean" and exited 0. Same shape as the [].every() trace bug.
if [ "$SCANNED" -eq 0 ]; then
  printf 'check-portability: inspected ZERO files under: %s\n' "$TARGETS" >&2
  printf '  This is NOT a pass. Check the path, or that the directories still contain *.sh.\n' >&2
  exit 2
fi

if [ "$VIOLATIONS" -gt 0 ]; then
  printf '\ncheck-portability: %s violation(s).\n' "$VIOLATIONS"
  printf 'Each one is a script that runs here and fails on a colleague'"'"'s machine.\n'
  exit 1
fi
printf 'check-portability: clean — %s file(s) inspected under %s\n' "$SCANNED" "$TARGETS"
