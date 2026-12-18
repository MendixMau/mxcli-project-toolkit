#!/usr/bin/env bash
# past-stock.sh — is a project's copy of a toolkit file an UNEDITED older toolkit version?
#
# WHY. sync-project.sh refreshes what was copied into a project, and for bin/ and tests/e2e/
# it could only tell two cases apart: identical to the toolkit now, or different. "Different"
# covers both a hand-hardened exec.sh (must never be overwritten) and a copy nobody touched
# that is simply a few releases old (should just be refreshed). Both got the same warning and
# the same manual command, so in practice neither got refreshed: a project kept the engine
# it was born with until someone read the warning and typed --force. Field run 2026-10-07
# (existing project): 4 of 4 drifted bin/ scripts and the whole e2e engine reported as drift,
# none of it refreshed by the sync the session-start ritual tells everyone to run.
#
# HOW. The toolkit clone carries its own history. Every version of project-bin/<f> or
# project-tests/e2e/<f> it ever shipped is a blob in that history; a project copy whose
# content hashes to one of those blobs is provably an unedited toolkit version — the same
# test git itself uses. Hashing goes through `git hash-object --path=<rel>`, so the toolkit's
# own line-ending rules apply: a Windows checkout with core.autocrlf (CRLF on disk, LF in
# history) still matches.
#
# SAFE DIRECTION. Anything this cannot prove reports "not past stock", which keeps sync's old
# behaviour (report, never overwrite): a toolkit that is not a git checkout, a shallow clone
# missing the old version, a renamed file, a single changed byte.
#
# Same question bin/harvest-learnings.sh answers before it drafts anything (its STALE verdict);
# its field run 2026-09-14 across 10 projects found 84 of 115 differing scripts to be exactly
# that — an unedited past version — and 31 genuine local fixes.
#
# Usage:  . bin/lib/past-stock.sh
#         when="$(mxtk_past_stock <toolkit-root> <toolkit-relative-path> <file> [<older-path>...])" \
#           && echo "unedited, toolkit version of $when"
# <older-path>: where the file lived before a move (project-bin/X was bin/X before the
# project-bin split), searched after the current path.
# Prints the commit date (YYYY-MM-DD) of the toolkit version it matches; exit 0 on a match,
# 1 otherwise. Bash-3.2 compatible (stock macOS).

mxtk_past_stock() {
  _ps_tk="$1"; _ps_rel="$2"; _ps_file="$3"; shift 3
  [ -f "$_ps_file" ] || return 1
  command -v git >/dev/null 2>&1 || return 1
  git -C "$_ps_tk" rev-parse --git-dir >/dev/null 2>&1 || return 1
  # Absolute path: -C moves git's working directory, a relative file name would then miss.
  case "$_ps_file" in
    /*) _ps_abs="$_ps_file" ;;
    *)  _ps_abs="$(cd "$(dirname "$_ps_file")" && pwd)/$(basename "$_ps_file")" ;;
  esac
  _ps_h="$(git -C "$_ps_tk" hash-object --path="$_ps_rel" -- "$_ps_abs" 2>/dev/null)" || return 1
  [ -n "$_ps_h" ] || return 1
  # --raw lines are ":<mode> <mode> <old-blob> <new-blob> <status>\t<path>". A version shipped
  # by a commit is that commit's NEW blob; the OLD blob is matched too so the oldest version
  # still present in a clone whose history starts mid-file is not missed.
  for _ps_path in "$_ps_rel" "$@"; do
    _ps_when="$(git -C "$_ps_tk" log --no-abbrev --raw --format='@%cs' -- "$_ps_path" 2>/dev/null \
      | awk -v h="$_ps_h" '
          /^@/ { d = substr($0, 2); next }
          /^:/ { if ($4 == h || $3 == h) { print d; exit } }')"
    [ -n "$_ps_when" ] && { printf '%s\n' "$_ps_when"; return 0; }
  done
  return 1
}

# mxtk_past_stock_rendered <toolkit-root> <toolkit-relative-path> <file> <project-name>
# Same question for a file that was RENDERED at install time: agent stubs are copied with
# {{PROJECT}} replaced by the project's directory name (init-agents.sh, sync-project.sh), so
# their hash never equals a toolkit blob. Each shipped version is rendered the same way and
# compared byte for byte instead. Carriage returns are ignored on both sides, so a stub
# written from a CRLF (Windows autocrlf) checkout still matches its LF blob.
# Issue #914: sync used to call any stub with an open slot "untouched" and overwrite it,
# taking a hand-set model:/effort: line or a half-filled stub with it on every run.
# A project directory renamed (or a scaffold copied) since install renders {{PROJECT}} as the
# OLD name, so each version is also tried with the name read back from the file at the
# version's first {{PROJECT}} line — still a full byte compare, so a wrong guess just misses.
# Prints the commit date of the matching version; exit 0 on a match, 1 otherwise (including
# no git, a shallow clone missing that version, or a single changed byte).
mxtk_past_stock_rendered() {
  _pr_tk="$1"; _pr_rel="$2"; _pr_file="$3"; _pr_name="$4"
  [ -f "$_pr_file" ] || return 1
  command -v git >/dev/null 2>&1 || return 1
  git -C "$_pr_tk" rev-parse --git-dir >/dev/null 2>&1 || return 1
  _pr_want="$(mktemp "${TMPDIR:-/tmp}/pastrend.XXXXXX")" || return 1
  _pr_cand="$(mktemp "${TMPDIR:-/tmp}/pastrend.XXXXXX")" || { rm -f "$_pr_want"; return 1; }
  _pr_raw="$(mktemp "${TMPDIR:-/tmp}/pastrend.XXXXXX")" || { rm -f "$_pr_want" "$_pr_cand"; return 1; }
  tr -d '\r' < "$_pr_file" > "$_pr_want"
  _pr_hit=""
  # Every blob the path ever had (new side and old side of each --raw line), newest first,
  # each once. All-zero ids are the "no file" side of an add or delete.
  _pr_list="$(git -C "$_pr_tk" log --no-abbrev --raw --format='@%cs' -- "$_pr_rel" 2>/dev/null \
    | awk '/^@/ { d = substr($0, 2); next }
           /^:/ { for (i = 4; i >= 3; i--) if ($i !~ /^0+$/ && !seen[$i]++) print $i, d }')"
  while read -r _pr_blob _pr_when; do
    [ -n "$_pr_blob" ] || continue
    git -C "$_pr_tk" cat-file blob "$_pr_blob" 2>/dev/null | tr -d '\r' > "$_pr_raw"
    sed "s/{{PROJECT}}/$_pr_name/g" "$_pr_raw" > "$_pr_cand"
    if cmp -s "$_pr_cand" "$_pr_want"; then _pr_hit="$_pr_when"; break; fi
    # The name the file was rendered with: same line, minus the text around {{PROJECT}}.
    _pr_n="$(awk 'index($0, "{{PROJECT}}") { print NR; exit }' "$_pr_raw")"
    [ -n "$_pr_n" ] || continue
    _pr_tl="$(sed -n "${_pr_n}p" "$_pr_raw")"; _pr_dl="$(sed -n "${_pr_n}p" "$_pr_want")"
    _pr_pre="${_pr_tl%%"{{PROJECT}}"*}"; _pr_rest="${_pr_tl#*"{{PROJECT}}"}"
    _pr_seg="${_pr_rest%%"{{PROJECT}}"*}"
    case "$_pr_dl" in "$_pr_pre"*) ;; *) continue ;; esac
    _pr_alt="${_pr_dl#"$_pr_pre"}"
    if [ -n "$_pr_seg" ]; then _pr_alt="${_pr_alt%%"$_pr_seg"*}"; fi
    [ -n "$_pr_alt" ] && [ "$_pr_alt" != "$_pr_name" ] || continue
    _pr_esc="$(printf '%s' "$_pr_alt" | sed 's/[&/\\]/\\&/g')"
    sed "s/{{PROJECT}}/$_pr_esc/g" "$_pr_raw" > "$_pr_cand"
    if cmp -s "$_pr_cand" "$_pr_want"; then _pr_hit="$_pr_when"; break; fi
  done <<EOT
$_pr_list
EOT
  rm -f "$_pr_want" "$_pr_cand" "$_pr_raw"
  [ -n "$_pr_hit" ] || return 1
  printf '%s\n' "$_pr_hit"
}
