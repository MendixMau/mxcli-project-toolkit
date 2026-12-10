#!/usr/bin/env bash
# _design-css.sh — which file IS the project's design system stylesheet? One answer, everywhere.
#
# Sourced, not executed. No side effects at source time: it defines two functions and nothing
# else, so bin/gate-check.sh can source it as well as the installed project-bin scripts.
#
# THE CONTRACT. The design system's stylesheet is the CSS that design/design-system.html links
# (<link rel="stylesheet" href="...">), because that is the file the showcase — the thing a
# human signed off at Stage 3 — actually renders with. When the showcase links no local CSS
# that exists, fall back to the documented name design/ds.css (skills/design-artifacts.md
# Step 1), then to the older design/design-system.css.
#
# WHY (#856, field run 2026-12-02, a requirements-driven equipment-maintenance app). The tokens
# were named design/_ds.css and linked from design-system.html. Stage 3 accepted the showcase;
# check-design-reaches-app.sh looked only for design/ds.css and design/design-system.css, so
# the design-reaches-app obligation stayed owed for the whole build with no hint that a file
# name was the cause; design-audit.js loaded an empty corpus from design/ds.css. The app
# shipped the framework's default theme. Three readers, three name rules — now one.
#
# The JavaScript mirror is resolveDesignCss() in project-tests/e2e/design-audit.js; change both
# together. Bash 3.2 compatible; grep -o / tr / sed only (macOS, Git Bash, Linux).

# mxtk_design_css_links <design-system.html> — print each LOCAL stylesheet the page links,
# resolved against the page's directory, one per line, in document order. Remote (http:, https:,
# protocol-relative //, data:) and root-absolute (/x.css) hrefs are skipped: they are not a
# project file. Prints nothing when the page links no local stylesheet. Existence is not tested.
mxtk_design_css_links() {
  local html="$1" dir tag href
  [ -s "$html" ] || return 0
  dir="${html%/*}"; [ "$dir" != "$html" ] || dir=.
  tr '\r\n' '  ' < "$html" 2>/dev/null | grep -io '<link[^>]*>' 2>/dev/null | while IFS= read -r tag; do
    printf '%s' "$tag" | grep -iq 'rel *= *["'\'']\{0,1\}stylesheet' || continue
    href="$(printf '%s' "$tag" | sed -n 's/.*[Hh][Rr][Ee][Ff] *= *["'\'']\([^"'\'']*\)["'\''].*/\1/p')"
    [ -n "$href" ] || continue
    case "$href" in
      [Hh][Tt][Tt][Pp]:*|[Hh][Tt][Tt][Pp][Ss]:*|//*|[Dd][Aa][Tt][Aa]:*|/*) continue ;;
    esac
    href="${href%%\?*}"; href="${href%%#*}"; href="${href#./}"
    [ -n "$href" ] && printf '%s/%s\n' "$dir" "$href"
  done
}

# mxtk_design_css <design-dir>... — print the design system stylesheet, or return 1 when none
# exists. Each argument is a candidate design/ directory, tried in order: first the
# CSS its design-system.html links, then ds.css, then design-system.css. A linked file that
# does not exist is skipped (the caller can report it with mxtk_design_css_links).
# Among several linked stylesheets, a linked ds.css or design-system.css wins over the rest: a
# showcase that links showcase.css and then ds.css means ds.css, never its own page chrome
# (#888 review). The first other linked file counts only when neither documented name is linked.
mxtk_design_css() {
  local d f first
  for d in "$@"; do
    [ -n "$d" ] && [ -d "$d" ] || continue
    first=""
    while IFS= read -r f; do
      [ -n "$f" ] && [ -f "$f" ] || continue
      case "${f##*/}" in ds.css|design-system.css) printf '%s\n' "$f"; return 0 ;; esac
      [ -n "$first" ] || first="$f"
    done <<EOF
$(mxtk_design_css_links "$d/design-system.html")
EOF
    [ -n "$first" ] && { printf '%s\n' "$first"; return 0; }
  done
  for d in "$@"; do
    [ -n "$d" ] && [ -d "$d" ] || continue
    for f in "$d/ds.css" "$d/design-system.css"; do
      [ -f "$f" ] && { printf '%s\n' "$f"; return 0; }
    done
  done
  return 1
}
