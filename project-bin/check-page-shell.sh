#!/usr/bin/env bash
# check-page-shell.sh — fail a page script whose SHELL contradicts the wireframe it was
# built from, BEFORE it is exec'd against the .mpr.
#
# WHY THIS EXISTS. A page's shell — the column it sits in, the layout chrome around it,
# whether it has a title at all — is stated unambiguously in every wireframe and is
# invisible to every other instrument. `mxcli check --references` sees an opaque string.
# mxbuild compiles a model, and a layout choice is a valid model. `design-audit.js`
# computes a wireframe-vs-page delta and deliberately declines to score it (design-audit.js
# ~line 606: "scoring on that turns every page red for no defect") — correct about raw
# CLASS delta, which is why this script scores the shell instead, where the wireframe is
# explicit and chrome is not a confound.
#
# MEASURED, ToeicBuddy field run 2026-08-25/26 (process/first-build-page-fidelity-2026-08-27.md):
#
#   * 14 of 14 wireframes declare `main{max-width:900px}`. 0 of 10 pages capped their
#     width. Content rendered at 1360px: three buttons stretched to ~440px each around
#     25-char captions; Speaking prompts at ~160 characters per line; a Reading page
#     rendering at two different measures at once. Repaired wholesale at script 67 —
#     fifty-five scripts after the pages were built. From that script's own header:
#     "Nothing chose that; it is simply what a container does when nothing caps it, and
#     no script ever capped it."
#
#   * Every wireframe draws `<nav class="tabs">`, a top bar. 0 of 10 pages used
#     Atlas_TopBar; all 10 got Atlas_Default, whose collapsed sidebar clipped labels
#     ("All task" for "All tasks"). Repaired wholesale at script 20.
#
#   * First-build fidelity across those 10 pages measured 32% median against a target of
#     80%. The UI pre-flight had been followed — script 12's header cites
#     ui-preflight-pages.md Step 3 and design-spacing.md by name. The discipline ran; it
#     terminated in a prose block nothing scored.
#
# THE PROPERTY THAT MAKES THIS WORTH A PRE-EXEC GATE: a shell defect is uniform across
# every page built from the same template, so no page stands out as a diff and per-page
# review does not surface it. All ten were wrong the same way. That is also what makes it
# cheap: one check, one file, one grep, ten pages saved.
#
#   bin/check-page-shell.sh <script.mdl>...      # the drafted page scripts
#   bin/check-page-shell.sh                      # every .mdl under mdlsource/ naming a page
#
# Exit 0 clean, 1 violations found, 2 inspected nothing (NOT a pass).
#
# Also run by bin/exec.sh on every applied UI exec that creates a page, as an ADVISORY check
# (#858): its verdict lands in the BUILD-LOG row as `shell: ok | N violation(s) | NOT RUN (why)`
# plus `no-wireframe:<Page>` per unwireframed page, and never blocks the exec. Run it here, before
# the exec, to catch a shell defect while it is still one script.
#
# Per-line opt-out, same idiom as check-design-portability.sh: a trailing
# `-- page-shell-ok: <reason>` on the CREATE PAGE line. The reason is not optional; a bare
# opt-out is indistinguishable from a suppression.
#
# CHECKS DELIBERATELY NOT HERE, and this is the admission bar for adding a fourth — every
# check above cites a measured, uniform, unambiguous defect:
#   heading-text match     A wireframe h2 "Listening - Parts 1 to 4" against a page H1
#                          "Listening" is a real divergence and a bad gate: wording
#                          legitimately differs, and a binary verdict on it cries wolf.
#                          It belongs in the scored fidelity report, not here.
#   bound content          Wireframe sample copy becomes an attribute binding. A page that
#                          correctly binds it contains none of the literal text.
#   class-by-class delta   Exactly what design-audit.js declined to score, for good reason.
#   spacing rhythm         design-spacing.md §2 is judgement over a rendered page; this
#                          script never renders anything.

set -uo pipefail

# An array, never a joined string: a path holding a space split into non-files and was skipped (#927).
TARGETS=()
if [ "$#" -gt 0 ]; then
  TARGETS=("$@")
else
  while IFS= read -r _t; do [ -n "$_t" ] && TARGETS+=("$_t"); done <<PAGE_SHELL_TARGETS
$(find mdlsource -name '*.mdl' 2>/dev/null | sort)
PAGE_SHELL_TARGETS
fi

WF_DIR="${WF_DIR:-design/wireframes}"

VIOLATIONS=0
SCANNED=0
PAGES=0

report() { printf '%s: %s\n     %s\n' "$1" "$2" "$3"; VIOLATIONS=$((VIOLATIONS + 1)); }

if [ ! -d "$WF_DIR" ]; then
  printf 'check-page-shell: no wireframe directory at %s\n' "$WF_DIR"
  printf '  ui-preflight-pages.md Step 1 says a page without a wireframe is a STOP, not a\n'
  printf '  pass. This script inspected nothing and is not evidence of anything.\n'
  exit 2
fi

# --- Resolving a page's wireframe ------------------------------------------------------
# The default is `design/wireframes/<PageName>.html`, and for one whole project shape that
# is simply wrong: wireframes drawn from a LEGACY system are named after the source's own
# screens (`moc-project-detail.html`, `notification-templates.html`) while the target pages
# are named in Mendix convention (`MOCProject_Detail`, `NotificationTemplate_Overview`).
#
# Measured on a MOC/PSSR app replacement, 2026-09-09: 15 wireframes, 8 built pages, and
# this check reported "no wireframe" for EVERY page and exited 2 — so it had never passed
# once, on a project that had already shipped a phase of pages carrying the exact
# inline-H1 defect it exists to catch. A check that cannot resolve its own input across a
# whole class of project is a check that gets switched off, which is the failure this
# script's header warns about for a different reason.
#
# So: an optional two-column TAB-separated map, `design/wireframes/PAGE-MAP.tsv` —
#
#     MOCProject_Detail<TAB>moc-project-detail.html
#
# Blank lines and #-comments ignored. Absent map, behaviour is unchanged. A page the map
# does NOT name is still a miss and is reported naming the map, so the map cannot hide a
# page by omission. And a map row pointing at a wireframe that does not exist is reported
# too: a stale row is how a wireframe rename turns into a page nobody checks.
WF_MAP="${WF_MAP:-$WF_DIR/PAGE-MAP.tsv}"

# --- A screen in the clickable prototype ------------------------------------------------
# A map row may also name a route into the assembled prototype (assemble-prototype.js):
#
#     Order_Overview<TAB>../prototype.html#/order-list
#
# The file half resolves against $WF_DIR like every other row, then against the project root,
# so `design/prototype.html#/order-list` works too. The one section is extracted by
# prototype-route.js, the same reader page-fidelity.js uses, into a scratch file that the
# checks below grep exactly as they grep a per-screen wireframe. One parser, not two: a second
# reader of the section format would drift the first time the format changes, and a shell
# check reading one byte too many grades a different screen without saying so.
# An unknown route is an input error (exit 2), and the message names the routes that exist.
_hd="${0%/*}"; [ "$_hd" != "$0" ] || _hd=.   # dirname without a process
HERE="$(cd "$_hd" && pwd)"
ROUTE_TMP=""
cleanup_routes() { [ -n "$ROUTE_TMP" ] && rm -rf "$ROUTE_TMP"; }
trap cleanup_routes EXIT

# route_file <ref>: sets WF_RESOLVED to a readable file for a map target. Plain paths come back
# unchanged (existence is the caller's check); a route that cannot be read exits 2.
route_file() {
  WF_RESOLVED="$1"
  case "$1" in *'#/'*) ;; *) return 0 ;; esac
  rel="${1%%#/*}"; rroute="${1#*#/}"
  if [ -f "$WF_DIR/$rel" ]; then rfile="$WF_DIR/$rel"; else rfile="$rel"; fi
  if [ ! -f "$rfile" ]; then WF_RESOLVED="$rfile"; return 0; fi
  command -v node >/dev/null 2>&1 || {
    printf 'check-page-shell: %s names a prototype route, and reading one needs node, which is not on PATH\n' "$1"; exit 2; }
  [ -n "$ROUTE_TMP" ] || ROUTE_TMP="$(mktemp -d "${TMPDIR:-/tmp}/page-shell.XXXXXX")"
  out="$ROUTE_TMP/$(printf '%s' "$rroute" | tr '/' '_').html"
  if ! node "$HERE/prototype-route.js" "$rfile#/$rroute" > "$out" 2> "$ROUTE_TMP/err"; then
    printf 'check-page-shell: '; sed 's/^prototype-route: //' "$ROUTE_TMP/err"; exit 2
  fi
  WF_RESOLVED="$out"
}

# --- Process budget (#858) ------------------------------------------------------------
# exec.sh runs this on every UI exec that creates a page, and a process start costs ~100 ms
# under Git Bash on Windows. Measured before this rewrite: ~20 starts for one page, ~13 more per
# page (a sed, a grep|head chain per check, an awk per map lookup). So everything per page is a
# bash builtin (parameter expansion, [[ =~ ]], while-read) except the body scan below, one awk
# per page. The file and each wireframe are read once into the shell.
#
# grep reads LINE by line and [[ =~ ]] matches the whole string, so every bracket class that grep
# applied to a line excludes the newline here ($_NL), and [[:space:]] becomes $_WS (space, tab,
# CR, FF, VT: grep's [[:space:]] minus the newline it never saw). grep -i becomes explicit [Xx]
# classes (nocasematch does not reach =~ on every bash 3.2). Bash 3.2-safe: indexed arrays only,
# no mapfile. Output was diffed byte for byte against the grep/sed version on the page-fidelity
# fixtures and synthetic pages when this was rewritten.
_NL=$'\n'; _TAB=$'\t'; _WS=$' \t\r\f\v'
_trim() { _T="$1"; _T="${_T#"${_T%%[![:space:]]*}"}"; _T="${_T%"${_T##*[![:space:]]}"}"; }
# _ci <word>: sets _CI to a case-insensitive ERE for a [A-Za-z0-9_] word (grep -i, by hand).
_LC=abcdefghijklmnopqrstuvwxyz; _UC=ABCDEFGHIJKLMNOPQRSTUVWXYZ
_ci() {
  local w="$1" c i lo up; _CI=""
  for ((i = 0; i < ${#w}; i++)); do
    c="${w:i:1}"
    case "$c" in
      [abcdefghijklmnopqrstuvwxyz]) lo="${_LC%%"$c"*}"; up="${_UC:${#lo}:1}"; _CI="$_CI[$up$c]" ;;
      [ABCDEFGHIJKLMNOPQRSTUVWXYZ]) up="${_UC%%"$c"*}"; lo="${_LC:${#up}:1}"; _CI="$_CI[$c$lo]" ;;
      *) _CI="$_CI$c" ;;
    esac
  done
}
_R_CREATE='[Cc][Rr][Ee][Aa][Tt][Ee]'; _R_PAGE='[Pp][Aa][Gg][Ee]'
_R_ORMR='[Oo][Rr][[:space:]]+([Mm][Oo][Dd][Ii][Ff][Yy]|[Rr][Ee][Pp][Ll][Aa][Cc][Ee])'
_R_INE='[Ii][Ff][[:space:]]+[Nn][Oo][Tt][[:space:]]+[Ee][Xx][Ii][Ss][Tt][Ss]'
RE_DECL="$_R_CREATE([[:space:]]+$_R_ORMR)?[[:space:]]+$_R_PAGE[[:space:]]"
RE_CMT='^[[:space:]]*(--|\*)'
RE_NAME='.*[Pp][Aa][Gg][Ee][[:space:]]+([Ii][Ff][[:space:]]+[Nn][Oo][Tt][[:space:]]+[Ee][Xx][Ii][Ss][Tt][Ss][[:space:]]+)?"?[A-Za-z0-9_]+"?\."?([A-Za-z0-9_]+)"?.*'
RE_PH="$_R_PAGE[[:space:]]+$_R_INE"
RE_LAYOUT='Layout:['"$_WS"']*"?[A-Za-z0-9_]+"?\."?[A-Za-z0-9_]+"?'
RE_COL='main[{][^}'"$_NL"']*max-width:[0-9]+px'
RE_CLASS='Class:[^)'"$_NL"']*(page-column|page-body|kt-page|container|max-w|measure)'
RE_NAV='<nav[^>'"$_NL"']*class="[^"'"$_NL"']*tabs'
RE_H='<[Hh][12][^>'"$_NL"']*>'
RE_HASH='^[[:space:]]*#'

# PAGE-MAP rows, read once (this was one awk per page). The rules of that awk: a #-comment line
# or a line with no tab is skipped, both fields are trimmed, and the FIRST row naming the page
# decides; an empty second field then falls through to the default, as it did.
MAP_N=0
if [ -f "$WF_MAP" ]; then
  while IFS= read -r _ml || [ -n "$_ml" ]; do
    case "$_ml" in *"$_TAB"*) ;; *) continue ;; esac
    [[ "$_ml" =~ $RE_HASH ]] && continue
    _trim "${_ml%%"$_TAB"*}"; _mp="$_T"; _ml="${_ml#*"$_TAB"}"
    _trim "${_ml%%"$_TAB"*}"
    MAP_N=$((MAP_N + 1)); MAP_P[$MAP_N]="$_mp"; MAP_W[$MAP_N]="$_T"
  done < "$WF_MAP"
fi

# wf_for <page>: sets `wf` (not printed: route_file must be able to exit the script, and a
# command substitution would only exit its own subshell).
wf_for() {
  if [ -f "$WF_MAP" ]; then
    mapped=""; _mi=1
    while [ "$_mi" -le "$MAP_N" ]; do
      if [ "${MAP_P[$_mi]}" = "$1" ]; then mapped="${MAP_W[$_mi]}"; break; fi
      _mi=$((_mi + 1))
    done
    if [ -n "$mapped" ]; then
      case "$mapped" in
        *'#/'*) route_file "$mapped"; wf="$WF_RESOLVED" ;;
        *)      wf="$WF_DIR/$mapped" ;;
      esac
      return
    fi
  fi
  wf="$WF_DIR/$1.html"
}

if [ -f "$WF_MAP" ]; then
  MAP_ROWS=0
  while IFS="$_TAB" read -r mpage mwf _rest; do
    case "$mpage" in ''|\#*) continue ;; esac
    [ -n "${mwf:-}" ] || continue
    MAP_ROWS=$((MAP_ROWS + 1))
    _trim "$mwf"; mwf="$_T"
    case "$mwf" in
      *'#/'*) route_file "$mwf"; mcheck="$WF_RESOLVED" ;;
      *)      mcheck="$WF_DIR/$mwf" ;;
    esac
    if [ ! -f "$mcheck" ]; then
      report "$WF_MAP" "$mpage" "maps to $mwf, which does not exist in $WF_DIR" \
        'A stale map row is how a wireframe rename turns into a page nobody checks. Fix the row or delete it.'
    fi
  done < "$WF_MAP"
  printf 'check-page-shell: PAGE-MAP.tsv in use - %s row(s)\n\n' "$MAP_ROWS"
fi

for f in ${TARGETS[@]+"${TARGETS[@]}"}; do
  [ -f "$f" ] || continue
  SCANNED=$((SCANNED + 1))
  # The file, read once: its lines (FL, for the placeholder look-up) and its page declarations as
  # `<line no>:<line>`, the shape `grep -n` gave (comment lines excluded, as before).
  FL_N=0; DECLS=""
  while IFS= read -r _fl || [ -n "$_fl" ]; do
    FL_N=$((FL_N + 1)); FL[$FL_N]="$_fl"
    if [[ "$_fl" =~ $RE_DECL ]] && ! [[ "$_fl" =~ $RE_CMT ]]; then DECLS="$DECLS$FL_N:$_fl$_NL"; fi
  done < "$f"

  # One line per page declaration: `<line no>:CREATE [OR MODIFY|OR REPLACE] PAGE "Mod"."Page"`
  # Both quoted and bare module.page forms appear in the wild; match either.
  while IFS= read -r decl; do
    [ -n "$decl" ] || continue
    ln="${decl%%:*}"; txt="${decl#*:}"

    case "$txt" in *page-shell-ok:*) continue ;; esac

    # `-n ... p`: print only on a match, so an unreadable declaration yields "" and is
    # reported as such. Without `-n`, `create page if not exists "M"."P"` (a placeholder that
    # mxcli accepts) did not match, sed printed the whole line, and that line went on as the
    # "page name" into a false "has no wireframe" STOP (#517, field-found 2026-10-18).
    page=""; [[ "$txt" =~ $RE_NAME ]] && page="${BASH_REMATCH[2]}"
    if [ -z "$page" ]; then
      report "$f:$ln" "page declaration not read: could not parse a Module.Page name from this line" \
        'Write the declaration as `create [or modify|or replace] page [if not exists] "Module"."Page"` on one line, or mark it `-- page-shell-ok: <reason>`.'
      continue
    fi
    # A placeholder (`if not exists`) that the same file declares again for real is not the
    # page that ships: the later create/modify/replace is, and that one is checked.
    if [[ "$txt" =~ $RE_PH ]]; then
      _ci "$page"
      _re_real="^[[:space:]]*$_R_CREATE([[:space:]]+$_R_ORMR)?[[:space:]]+$_R_PAGE[[:space:]]+\"?[A-Za-z0-9_]+\"?[.]\"?$_CI\"?([^A-Za-z0-9_]|\$)"
      _real=0; _k=1
      while [ "$_k" -le "$FL_N" ]; do
        if ! [[ "${FL[$_k]}" =~ $_R_INE ]] && [[ "${FL[$_k]}" =~ $_re_real ]]; then _real=1; break; fi
        _k=$((_k + 1))
      done
      [ "$_real" = 1 ] && continue
    fi

    wf_for "$page"
    if [ ! -f "$wf" ]; then
      if [ -f "$WF_MAP" ]; then
        report "$f:$ln" "page $page has no wireframe: not at $WF_DIR/$page.html and not named in $WF_MAP" \
        'ui-preflight-pages.md Step 1: no wireframe is a STOP. Add a <PageName> TAB <wireframe.html> row to PAGE-MAP.tsv, or draw it (design-artifacts.md); do not build the page against a guess.'
      else
        report "$f:$ln" "page $page has no wireframe at $wf" \
        'ui-preflight-pages.md Step 1: no wireframe is a STOP. Draw it (design-artifacts.md), or map it in design/wireframes/PAGE-MAP.tsv when your wireframes are named after the SOURCE screens rather than the target pages; do not build the page against a guess.'
      fi
      continue
    fi
    PAGES=$((PAGES + 1))

    # The page body: from this declaration to the brace that MATCHES the body's opening
    # one, counted by depth.
    #
    # It used to be "to the closing brace at column 0", and that reads the whole rest of the
    # file for a page whose body is on ONE line — `{ HEADER hdr { DYNAMICTEXT h1 (...) } }`
    # has no column-0 close, so the scan ran on to the NEXT page's. Measured on a MOC/PSSR
    # app replacement, 2026-09-09: a nav-shell script declaring five such stubs reported
    # "page MOCProject_Overview declares 5 H1 titles; its wireframe draws one", and the
    # notification script reported 2 for a page that has exactly 1. Every number was the
    # count for the whole FILE.
    #
    # That is the worse kind of false positive: it fires on correct code, it names a real
    # rule, and the fix it asks for (delete four H1s) would have broken four pages. A check
    # that cannot bound its own input tells you nothing about the input.
    # Quoted strings are skipped, across lines: an UNBALANCED brace inside a string literal
    # used to move the depth. Measured on the card-disbursement requirements-driven build,
    # 2026-09-26: a payload preview `Content: '{{ … }'` (a JSON template, `{{` being the
    # escaped literal brace) left the depth at +1 per preview, the scan ran on through the
    # next pages, and a page with one H1 was reported as declaring 3.
    body="$(awk -v start="$ln" '
      # The page body: from the declaration to the brace that MATCHES the body opening
      # one, counted per CHARACTER, with parens tracked so a brace inside the
      # declaration cannot be mistaken for the body.
      #
      # It used to be "to the closing brace at column 0", and that reads the rest of the
      # file for a page whose body is on ONE line: `{ HEADER hdr { DYNAMICTEXT h1 (...) } }`
      # has no column-0 close, so the scan ran on into the NEXT page. Measured on a
      # MOC/PSSR app replacement, 2026-09-09 — a nav-shell script declaring five such
      # stubs reported "page MOCProject_Overview declares 5 H1 titles; its wireframe draws
      # one", and every number was the count for the whole FILE. That is the worse kind of
      # false positive: it fires on correct code, it names a real rule, and the fix it asks
      # for (delete four H1s) would have broken four pages.
      #
      # Two line-based repairs were tried first and each broke the other case, which is why
      # this counts characters. A per-line "started on any brace" reading exits on a
      # BALANCED one-line construct — a multi-line declaration carrying
      # `Params: { $X: Mod.Entity }` closes on its own line — and reported a page with a
      # correct RenderMode: H1 as having none. A per-line "started only when depth > 0"
      # reading never starts on a one-line body, where the braces balance within the line.
      # Only the paren state separates the two, so the paren state is tracked.
      #
      # A single-quoted MDL string is skipped whole: it may span lines, and a doubled quote
      # inside it is an escaped quote, which two toggles handle (octal 047 = the quote). A `--` note ends the line only OUTSIDE
      # a string (stripping it first would cut a string holding `--` and desync the quotes),
      # and a block comment is skipped too, so an apostrophe in its prose opens no string.
      NR < start { next }
      { print $0 }
      done { exit }
      {
        line = $0
        n = length(line)
        for (i = 1; i <= n; i++) {
          c = substr(line, i, 1)
          if (inblk) { if (c == "*" && substr(line, i + 1, 1) == "/") { inblk = 0; i++ }; continue }
          if (c == "\047") { inq = !inq; continue }
          if (inq) continue
          if (c == "/" && substr(line, i + 1, 1) == "*") { inblk = 1; i++; continue }
          if (c == "-" && substr(line, i + 1, 1) == "-") break   # a trailing -- note must not move the depth
          if (!started) {
            if (c == "(") pd++
            else if (c == ")") { if (pd > 0) pd-- }
            else if (c == "{" && pd == 0) { started = 1; bd = 1 }
          } else {
            if (c == "{") bd++
            else if (c == "}") { bd--; if (bd <= 0) { done = 1; break } }
          }
        }
      }
      done { exit }
    ' "$f")"

    # A popup owns neither the app column nor a page title — the popup chrome supplies
    # both, and restating the title in the body is its own documented defect
    # (learned-page-patterns.md, "Popup Pages — Never Duplicate the Chrome Title").
    # Checks 1 and 3 do not apply; check 2 never did.
    layout=""; [[ "$body" =~ $RE_LAYOUT ]] && layout="${BASH_REMATCH[0]}"
    case "$layout" in *[Pp]opup*) continue ;; esac

    # --- 1. The page column ---------------------------------------------------------------
    # The wireframe's own `main{max-width:Npx}` is the design's page column, not a
    # per-screen choice. A Mendix container fills its layout region unless something caps
    # it, and nothing in a default page tree does.
    WFC=""; IFS= read -r -d '' WFC < "$wf" || true   # the wireframe, read once per page, no process
    col=""
    if [[ "$WFC" =~ $RE_COL ]]; then _m="${BASH_REMATCH[0]}"; [[ "$_m" =~ [0-9]+px ]] && col="${BASH_REMATCH[0]}"; fi
    if [ -n "$col" ]; then
      if ! [[ "$body" =~ $RE_CLASS ]]; then
        report "$f:$ln" "page $page is built full-bleed; its wireframe draws a $col column" \
          "Wrap the page body in the project's page-column container (ds.css supplies 'margin: 0 auto'; the wireframe narrows it to $col). Uncapped, this renders at the full layout region — measured at 1360px on a 900px design."
      fi
    fi

    # --- 2. The layout shell --------------------------------------------------------------
    # A wireframe that draws a horizontal nav is specifying a top-bar shell. Atlas_Default
    # and Atlas_SideBar are responsive sidebars; collapsed, they need per-item icons or
    # they clip label text (learned-sidebar-collapse-icons.md).
    if [[ "$WFC" =~ $RE_NAV ]]; then
      case "$layout" in
        *TopBar*|*Top_Bar*) ;;
        '')  report "$f:$ln" "page $page declares no Layout; its wireframe draws a top-bar shell" \
               'Set Layout to the project top-bar layout (Atlas_Core.Atlas_TopBar unless the project has its own). Confirm the name with `mxcli -c "SHOW LAYOUTS"` before writing it.' ;;
        *)   report "$f:$ln" "page $page uses ${layout#Layout:} but its wireframe draws a top-bar shell" \
               'Set Layout to the project top-bar layout. A responsive sidebar collapses to an icon-only rail; with no icons configured it clips labels ("All task" for "All tasks").' ;;
      esac
    fi

    # --- 3. The page scaffold -------------------------------------------------------------
    # design-spacing.md §3: every full page opens with a header block carrying exactly one
    # page title. Measured escape (module-review.md, 2026-08-22): a page passed its LOOK
    # review with no page title at all, because the rubric only interrogated the content region.
    #
    # The title LEVEL is the wireframe's to state, not this script's: ToeicBuddy titles
    # pages with <h1>, the topbar portal with <h2> (its topbar design), and hardcoding H1 here flagged
    # every correct topbar-portal page as defective (field run 2026-08-27). The first h1/h2 in the
    # wireframe is the design's page-title level; H1 is only the fallback when the wireframe
    # draws neither.
    lvl=""; if [[ "$WFC" =~ $RE_H ]]; then _m="${BASH_REMATCH[0]}"; lvl="H${_m:2:1}"; fi
    [ -n "$lvl" ] || lvl="H1"
    # -i, for the same reason the declaration grep above is -i: MDL is case-insensitive, so
    # `rendermode: H2` and `RenderMode: H2` are one statement. Matching the property name
    # case-sensitively reported "page has no RenderMode: H2 title block" against a page whose
    # very next line was `dynamictext txtTitle (content: 'Dashboards', rendermode: H2)`
    # (field-found on a dashboard-publishing migration, 2026-08-31). That is the identical
    # defect the CREATE/PAGE note below records having already been fixed once in this file —
    # a false POSITIVE this time rather than a silent skip, which is the louder half of the
    # same bug and just as fast a way to get a guard switched off.
    # Was grep -ciE "RenderMode:[[:space:]]*$lvl\b": matching lines, counted. \b after the digit
    # means "a non-word character or the end of the line".
    _re_rm="[Rr][Ee][Nn][Dd][Ee][Rr][Mm][Oo][Dd][Ee]:[[:space:]]*[Hh]${lvl:1:1}([^[:alnum:]_]|\$)"
    n=0
    if [ -n "$body" ]; then
      while IFS= read -r _bl; do [[ "$_bl" =~ $_re_rm ]] && n=$((n + 1)); done <<<"$body"
    fi
    if [ "$n" -eq 0 ]; then
      report "$f:$ln" "page $page has no RenderMode: $lvl title block (its wireframe titles with <${lvl}>)" \
        "design-spacing.md §3: a full page opens with crumb + one page title at the wireframe's level (+ subtitle/actions where the wireframe has them). A full page with no title is a defect, not a layout choice."
    elif [ "$n" -gt 1 ]; then
      report "$f:$ln" "page $page declares $n $lvl titles; its wireframe draws one" \
        "design-spacing.md §3: exactly one page title per full page. A second $lvl is usually a section heading that should be one level down."
    fi

    # `--` is an MDL comment; a leading `*` is a `/* ... */` block-comment continuation line
    # (this project's own doc-comment style, e.g. "* BUILD-LOG 08-07 ... CREATE OR MODIFY
    # PAGE re-specifies the whole page"). Script 12's own header narrates "CREATE OR MODIFY
    # PAGE" in prose four times; matching those invents pages that do not exist and reports
    # a missing wireframe for each. A finding that cries wolf gets the script switched off.
    #
    # MDL itself is case-insensitive (`create or replace page` and `CREATE OR MODIFY PAGE`
    # are the same statement) — matching CREATE/PAGE case-sensitively silently skipped every
    # lowercase declaration in this project's own build scripts (done-09-productnumbers-
    # pages.mdl among them), reporting "no page declaration found" instead of scanning them.
  done <<EOF
$DECLS
EOF
done

printf '\n'
if [ "$SCANNED" -eq 0 ]; then
  printf 'check-page-shell: no .mdl files inspected — this is NOT a pass.\n'
  exit 2
fi
if [ "$PAGES" -eq 0 ]; then
  printf 'check-page-shell: %s file(s) read, no page declaration with a wireframe found — NOT a pass.\n' "$SCANNED"
  exit 2
fi
printf 'check-page-shell: %s page(s) across %s file(s); %s violation(s).\n' "$PAGES" "$SCANNED" "$VIOLATIONS"
[ "$VIOLATIONS" -eq 0 ] || exit 1
