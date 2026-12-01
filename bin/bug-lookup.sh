#!/usr/bin/env bash
# bug-lookup.sh — find the bug-log entry that matches an error, so a session reads the ONE
# entry it needs instead of the whole ledger.
#
#   bin/bug-lookup.sh CE0117                      # every entry mentioning CE0117, in full
#   bin/bug-lookup.sh BUG-102                     # that entry, in full
#   bin/bug-lookup.sh '<pasted error message>'    # ranked: top 3 — header, score, one excerpt line
#   bin/bug-lookup.sh --full 2 '<same message>'   # the 2nd ranked entry, in full
#   bin/bug-lookup.sh --exact "widget name"       # literal phrase match, case-insensitive
#   bin/bug-lookup.sh --index                     # one line per entry: id, title, status flags (ledger only)
#
# WHY. bug-logs/mxcli-bugs.md is far too large to read on every session (`wc -w` it for the
# current size; a number written here goes stale). Nobody needs all of it; they need the entry
# that matches the error in front of them. The routing row for the ledger points here.
#
# ONE WORD (a CE code, a BUG id, a keyword) or --exact: matching entries in full, headers only
# above 6 matches. SEVERAL WORDS (a pasted error): ranked. All arguments are joined ("$*"), so
# an unquoted multi-word query is ranked too (before ranking, only $1 was read). Each `## ` entry scores the distinct
# query terms it contains, weighted by IDF (rare terms count more); CE codes and BUG ids x3, a
# term in the header x1.5, an exact BUG id in the header +100. "No confident match" is printed
# when the best entry covers < MXTK_BUG_MINCOV (default 0.40) of the query's term weight, or
# when the query's CE code is in no entry. Measured on tests/wave2/fixtures/bug-lookup/.
# PROJECT DRAFTS. Run from inside a wired project, it also searches that project's own
# bug-logs/**.md: the drafts a session writes for a bug it hit, one `## ` entry each, which the
# ledger does not carry until someone merges them. Draft hits come AFTER the ledger's output,
# under a "Project drafts" line, each marked `(project draft: <file>:<line>)`. The ledger's
# output and ranking are the same with or without drafts (they are ranked in a separate pass,
# so they never move the ledger's IDF). A ranked draft is shown only when it covers 40% of the
# query's term weight; a ledger hit below that is shown under a banner, a draft is dropped.
# The project is found as every toolkit script finds it (project-bin/_common.sh, mxtk_walk_root
# from $PWD); MXTK_PROJECT_DIR=<dir> names it, MXTK_PROJECT_DIR= (empty) turns drafts off.
# --full N and --index are ledger-only.
# ARCHIVED ENTRIES. Fixed bugs move out of the ledger into bug-logs/archive-resolved-*.md and
# leave a one-line pointer behind. An agent on an OLDER mxcli still meets the old error, so the
# ranked path and the one-word path search the archives too (the pointers are dropped from the
# ranking, so an entry is never counted twice). An archived hit is tagged
# `(<status>; <archive file>:<line>)`, the status being the entry's own first words (RESOLVED, and the version), so the
# reader learns both that it is fixed (and on which version) and which entry to read.
# Exit: 0 entries printed (the "no confident match" banner too: it still lists the nearest 3;
# a draft hit alone counts), 1 nothing matches or no query, 2 no ledger or a bad --full rank.
# Bash 3.2 + POSIX awk (mawk, gawk, BWK awk); no gawk-isms.
set -eu
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
LOG="${MXTK_BUG_LOG:-$ROOT/bug-logs/mxcli-bugs.md}"
[ -f "$LOG" ] || { echo "bug-lookup: no ledger at $LOG" >&2; exit 2; }
usage() { sed -n '2,10p' "$0" | sed 's/^# \{0,1\}//'; exit 1; }

index() {
  # awk strips the "N:## " prefix itself: a sed replacement \t is a literal t on BSD sed (#488).
  grep -n '^## ' "$LOG" | grep -v '^[0-9]*:## Provenance' \
    | awk '{ t=$0; sub(/^[0-9]+:## /, "", t); sub(/\t.*/, "", t); flags=""; if (t ~ /RESOLVED|NOT REPRODUCED|RETIRED|SUPERSEDED/) flags=" [closed]"; if (t ~ /NOT YET FILED|unfiled/) flags=flags " [unfiled]"; print t flags }'
}
FULL=""; EXACT=0
while [ "$#" -gt 0 ]; do
  case "$1" in
    --index) index; exit 0 ;;
    --exact) EXACT=1; shift ;;
    --full)  [ "$#" -ge 2 ] || usage; FULL="$2"; shift 2
             case "$FULL" in ''|*[!0-9]*|0) echo "bug-lookup: --full takes a rank (1, 2, 3)" >&2; exit 2 ;; esac ;;
    --) shift; break ;;
    *) break ;;
  esac
done
Q="$*"
[ -n "$Q" ] || usage

# The archives beside the ledger: bug-logs/archive-resolved-*.md (none in a fixture's own dir).
ARCHS=()
for _a in "$(dirname "$LOG")"/archive-resolved-*.md; do [ -f "$_a" ] && ARCHS+=("$_a"); done

# --- The project's own drafts: bug-logs/**.md beside the project, never the ledger itself ---
DRAFTS=()
if [ -n "${MXTK_PROJECT_DIR+x}" ]; then PD="$MXTK_PROJECT_DIR"
else PD="$( . "$ROOT/project-bin/_common.sh" >/dev/null 2>&1; mxtk_walk_root "$PWD" 2>/dev/null )" || PD=""; fi
if [ -n "$PD" ] && [ -d "$PD/bug-logs" ]; then
  while IFS= read -r _f; do [ "$_f" = "$LOG" ] || DRAFTS+=("$_f"); done \
    < <(find "$PD/bug-logs" -name '*.md' -type f | sort)
fi
# draft_word: the draft entries that contain "$Q" (literal, ASCII case-insensitive), in full up
# to 6 of them, headers only above. Prints nothing and returns 1 when none match.
draft_word() {
  [ "${#DRAFTS[@]}" -gt 0 ] || return 1
  BUGQ="$Q" LC_ALL=C awk -v PD="$PD/" '
  function flush(   i) { if (cur && index(tolower(body), q)) { n++; H[n] = hdr; W[n] = where; B[n] = body } cur = 0 }
  BEGIN { q = tolower(ENVIRON["BUGQ"]) }
  FNR == 1 { flush() }
  /^## / { flush(); if ($0 ~ /^## Provenance/) next
           cur = 1; hdr = $0; body = $0 "\n"; f = FILENAME
           if (index(f, PD) == 1) f = substr(f, length(PD) + 1)
           where = "(project draft: " f ":" FNR ")"; next }
  cur { body = body $0 "\n" }
  END { flush(); if (!n) exit 1
        if (n > 6) { print "bug-lookup: project drafts: " n " entries mention \"" ENVIRON["BUGQ"] "\" — headers only:"
                     for (i = 1; i <= n; i++) print "  " substr(H[i], 4) "  " W[i]; exit 0 }
        print "bug-lookup: project drafts (" n "):"
        for (i = 1; i <= n; i++) { print W[i]; printf "%s\n", B[i] } }' "${DRAFTS[@]}"
}

# --- Ranked path: several words, or --full ------------------------------------------------
case "$Q" in *[[:space:]]*) MULTI=1 ;; *) MULTI=0 ;; esac
if [ -n "$FULL" ] || { [ "$MULTI" = 1 ] && [ "$EXACT" = 0 ]; }; then
  TOP="${MXTK_BUG_TOP:-3}"; [ -n "$FULL" ] && [ "$FULL" -gt "$TOP" ] && TOP="$FULL"
  # The query goes in through ENVIRON, not -v: -v expands backslash escapes (a pasted Windows
  # path would change). LC_ALL=C: byte semantics, so every awk tokenises and truncates alike.
  RANK_AWK='
function toks(s, out,   n, i, a, t, m) {        # s -> out[token]=1 ; returns count
  s = tolower(s); n = 0
  while (index(s, "bug-") && match(s, /(bug-[a-z]+[0-9]+|bug-[0-9]+|bug-draft-[a-z0-9-]+)/)) {
    t = substr(s, RSTART, RLENGTH); sub(/[-]+$/, "", t)
    if (!(t in out)) { out[t] = 1; n++ }
    s = substr(s, 1, RSTART-1) " " substr(s, RSTART+RLENGTH)
  }
  m = split(s, a, /[^a-z0-9_]+/)
  for (i = 1; i <= m; i++) { t = a[i]
    if (length(t) < 3 || (t in STOP) || t ~ /^[0-9]+$/) continue
    if (!(t in out)) { out[t] = 1; n++ } }
  return n
}
BEGIN {
  ns = split("the and for are was were with this that not from into its has have had but can " \
             "cannot could should would will been being which when where what who how than then " \
             "there their they them you your our out any all one two per via value error errors " \
             "warning failed fail error_ at", sw, " ")
  for (i = 1; i <= ns; i++) STOP[sw[i]] = 1
  nq = toks(ENVIRON["BUGQ"], QT)
}
/^## / { if ($0 ~ /^## Provenance/) { cur = 0; next }
         N++; cur = N; HDR[N] = substr($0, 4); START[N] = NR; SRC[N] = FILENAME; LNO[N] = FNR
         ISARCH[N] = (DRAFT == 2) ? 1 : 0; NC[N] = (!DRAFT && FILENAME ~ /archive-resolved-[^\/]*\.md$/) ? 1 : 0
         delete H; toks(HDR[N], H); for (t in H) HT[N SUBSEP t] = 1 }
cur && ISARCH[cur] && !(cur in ST) && $0 ~ /^>/ && $0 ~ /RESOLVED|FIXED|Fixed|REPRODUCED/ { ST[cur] = $0 }
cur {
  delete L; toks($0, L)
  for (t in L) if (t in QT) {
      if (!((cur SUBSEP t) in ET)) { ET[cur SUBSEP t] = 1; DF[t]++ }
      if ($0 !~ /^## / && $0 ~ /[a-zA-Z]/ && !((cur SUBSEP t) in EX)) EX[cur SUBSEP t] = $0 }
}
END {
  for (t in QT) if (t ~ /^ce[0-9]+$/ && !(t in DF)) UNK = UNK " " toupper(t)
  for (t in QT) if (DF[t] > 0) { IDF[t] = log((N + 1) / DF[t]); if (t ~ /^(ce[0-9]+|bug-)/) IDF[t] *= 3; TOT += IDF[t] }
  for (e = 1; e <= N; e++) { s = 0; best = ""; bw = -1
    for (t in QT) if ((e SUBSEP t) in ET) { w = IDF[t]; if ((e SUBSEP t) in HT) w *= 1.5
      if (t ~ /^bug-/ && ((e SUBSEP t) in HT)) w += 100
      s += w
      # excerpt: the rarest matched term; ties by term text, so every awk picks the same line
      if (((e SUBSEP t) in EX) && (IDF[t] > bw || (IDF[t] == bw && t < best))) { bw = IDF[t]; best = t } }
    SC[e] = NC[e] ? 0 : s; BT[e] = best }
  for (k = 1; k <= TOP; k++) { m = 0; mi = 0
    for (e = 1; e <= N; e++) if (!(e in USED) && SC[e] > m) { m = SC[e]; mi = e }
    if (!mi) break; USED[mi] = 1; R[k] = mi }
  if (!(1 in R)) { if (!DRAFT) print "bug-lookup: no ledger entry shares a term with the query — likely not a known tool quirk."; exit 1 }
  if (FULL > 0) { if (FULL in R) { print "@" LNO[R[FULL]] " " SRC[R[FULL]]; exit 0 }
                  print "bug-lookup: fewer than " FULL " entries share a term with the query."; exit 1 }
  cov = (TOT > 0) ? SC[R[1]] / (TOT * 1.5) : 0; if (cov > 1) cov = 1
  if (ENVIRON["BUGCOVF"] != "") { print cov > ENVIRON["BUGCOVF"]; close(ENVIRON["BUGCOVF"]) }
  if (DRAFT && ((UNK != "" && DRAFT == 1) || cov < MINCOV)) exit 1
  if (UNK != "" && DRAFT != 2) printf "bug-lookup: no ledger entry mentions%s — likely not a known tool quirk. Nearest by wording:\n", UNK
  else if (cov < MINCOV && DRAFT != 2) printf "bug-lookup: no confident match (best covers %.0f%% of query weight) — likely not a known tool quirk. Nearest:\n", cov * 100
  for (k = 1; k <= TOP && (k in R); k++) { e = R[k]
    if (DRAFT && TOT > 0 && SC[e] / (TOT * 1.5) < MINCOV) break
    x = EX[e SUBSEP BT[e]]; gsub(/^[ \t>*`-]+/, "", x)
    if (length(x) > 160) { x = substr(x, 1, 157); sub(/[\300-\377][\200-\277]*$/, "", x); x = x "..." }
    if (DRAFT == 1) { f = SRC[e]; if (index(f, PD) == 1) f = substr(f, length(PD) + 1)
                 printf "%d. [%.1f] %s  (project draft: %s:%d)\n     %s\n", k, SC[e], HDR[e], f, LNO[e], x }
    else if (ISARCH[e]) { f = SRC[e]; sub(/.*\//, "", f); st = ST[e]; gsub(/^[ \t>*`-]+/, "", st); gsub(/\*\*/, "", st); sub(/ (—|--?) .*/, "", st); sub(/[.:] .*/, "", st)
                 if (length(st) > 200) { st = substr(st, 1, 197); sub(/[\300-\377][\200-\277]*$/, "", st); st = st "..." }
                 if (st == "") st = "RESOLVED"
                 hd = HDR[e]; if (length(hd) > 60) { hd = substr(hd, 1, 57); sub(/[\300-\377][\200-\277]*$/, "", hd); hd = hd "..." }
                 printf "%d. [%.1f] %s  (archived, %s; %s:%d)\n", k, SC[e], hd, st, f, LNO[e] }
    else printf "%d. [%.1f] %s\n     %s\n", k, SC[e], HDR[e], x }
  if (!DRAFT) print "(--full N with the same query prints entry N in full)"
}'
  # rank <full-rank> <draft 0|1> <file>...: the ledger (draft 0) or the project drafts (draft 1)
  rank() { BUGQ="$Q" LC_ALL=C awk -v TOP="$TOP" -v MINCOV="${MXTK_BUG_MINCOV:-0.40}" -v FULL="$1" -v DRAFT="$2" -v PD="$PD/" "$RANK_AWK" "${@:3}"; }
  C1="$(mktemp "${TMPDIR:-/tmp}/buglk.XXXXXX")"; C2="$(mktemp "${TMPDIR:-/tmp}/buglk.XXXXXX")"; trap 'rm -f "$C1" "$C2"' EXIT
  RC=0; OUT="$(BUGCOVF="$C1" rank "${FULL:-0}" 0 "$LOG" ${ARCHS[@]+"${ARCHS[@]}"})" || RC=$?
  DOUT=""
  if [ -z "$FULL" ] && [ "${#DRAFTS[@]}" -gt 0 ]; then DOUT="$(rank 0 1 "${DRAFTS[@]}")" || DOUT=""; fi
  # The archives are ranked in their own pass, never in the ledger's pool (they would move its
  # IDF and let long-fixed entries outrank open ones). Their hits follow the ledger's, and only
  # when they cover at least as much of the query as the ledger's best, or the ledger has none.
  AOUT=""
  if [ -z "$FULL" ] && [ "${#ARCHS[@]}" -gt 0 ]; then
    AOUT="$(TOP=2 BUGCOVF="$C2" rank 0 2 "${ARCHS[@]}")" || AOUT=""
  fi
  # An archive goes first only when it is clearly the better answer: the ledger has no confident
  # match (best coverage under MXTK_BUG_MINCOV), or the archive covers 0.15 more of the query.
  AFIRST=0; if [ -n "$AOUT" ] && awk -v a="$(cat "$C2" 2>/dev/null)" -v l="$(cat "$C1" 2>/dev/null)" -v m="${MXTK_BUG_MINCOV:-0.40}" 'BEGIN { exit !(l + 0 < m || a + 0 >= l + 0.15) }'; then AFIRST=1; fi
  [ "$AFIRST" = 0 ] || printf '%s\n' "$AOUT"
  if [ "$RC" -ne 0 ]; then
    [ -n "$AOUT" ] || printf '%s\n' "$OUT"
    [ -n "$DOUT" ] || [ -n "$AOUT" ] || exit 1
  else
    case "$OUT" in
      @*) _r="${OUT#@}"; awk -v S="${_r%% *}" 'NR >= S { if (NR > S && /^## /) exit; print }' "${_r#* }" ;;
      *)  printf '%s\n' "$OUT" ;;
    esac
  fi
  [ -z "$AOUT" ] || [ "$AFIRST" = 1 ] || printf '%s\n' "$AOUT" | sed -n 1p | sed 's/^[0-9]*\. /also, archived: /'
  [ -z "$DOUT" ] || printf 'Project drafts (not in the ledger):\n%s\n' "$DOUT"
  exit 0
fi

# --- One word, or --exact: literal case-insensitive match, entries in full ----------------
# Entry boundaries: line numbers of every `## ` header, in the ledger and then each archive.
# MATCH lines are "file<TAB>start<TAB>end<TAB>archived(0|1)".
MATCH=()
scan_file() { # $1 = file, $2 = 1 when it is an archive
  local f="$1" total h a b i n hdrs=()
  total=$(wc -l < "$f")
  while IFS= read -r h; do hdrs+=("$h"); done < <(grep -n '^## ' "$f" | cut -d: -f1)
  n=${#hdrs[@]}
  for ((i=0;i<n;i++)); do
    a=${hdrs[$i]}; b=$total; [ $((i+1)) -lt "$n" ] && b=$((hdrs[i+1]-1))
    if sed -n "${a},${b}p" "$f" | grep -qiF -- "$Q"; then MATCH+=("$f	$a	$b	$2"); fi   # tab-separated
  done
}
scan_file "$LOG" 0
for _a in ${ARCHS[@]+"${ARCHS[@]}"}; do scan_file "$_a" 1; done
if [ "${#MATCH[@]}" -eq 0 ]; then echo "bug-lookup: nothing in the ledger mentions '$Q' — it may be a modelling mistake, not a tool quirk. Try a shorter keyword or the CE code."; draft_word && exit 0; exit 1; fi
tag() { # $1 = file, $2 = archived, $3 = line: the archive hint printed with an entry
  [ "$2" = 1 ] || return 0
  printf '(RESOLVED, archived: bug-logs/%s:%s; the entry below carries its own status line)\n' "${1##*/}" "$3"
}
if [ "${#MATCH[@]}" -gt 6 ]; then
  echo "bug-lookup: ${#MATCH[@]} entries mention '$Q' — headers only; narrow the query to read one:"
  for m in "${MATCH[@]}"; do IFS='	' read -r f a _b ar <<EOF
$m
EOF
    printf '  %s' "$(sed -n "${a}p" "$f" | sed 's/^## //')"
    [ "$ar" = 1 ] && printf '  (RESOLVED, archived: bug-logs/%s:%s)' "${f##*/}" "$a"; echo; done
  draft_word || true; exit 0
fi
for m in "${MATCH[@]}"; do IFS='	' read -r f a b ar <<EOF
$m
EOF
  tag "$f" "$ar" "$a"; sed -n "${a},${b}p" "$f"; echo; done
draft_word || true
