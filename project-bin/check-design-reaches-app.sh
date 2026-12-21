#!/usr/bin/env bash
# check-design-reaches-app.sh — did any of the design system ARRIVE in the built app?
#
# Sibling of check-design-portability.sh, and its correction. That script asks whether the
# design system's RULES can match the DOM Mendix emits, and its header opens by asserting the
# premise this one exists to test:
#
#     "A design system's *tokens* port into Mendix perfectly — colours, radii and spacing
#      variables survive the SCSS port intact. Its *rules* may not."
#
# The first half is false, and it was the sentence that made everyone comfortable. Tokens
# survive the port into a FILE. Nothing about surviving into the file makes the framework read
# them, and nothing about the file makes the app wear them.
#
# ── THE FIELD RUN (2026-09-09, a requirements-driven MOC/PSSR app replacement) ──────────────
#
# 55 tokens sampled from the customer's own screenshots were ported into
# themesource/<app>/web/main.scss correctly, on time, at the stage that owed them. The app then
# rendered every screen in the framework's default blue for two more phases of build.
#
# Three independent failures, none of them visible to any check in this toolkit:
#
#   1. THE BRIDGE TARGETED A DEAD LAYER. The port wrote SCSS variables:
#
#          $brand-primary: var(--brand);
#
#      Atlas 3 with `$use-css-variables: true` — the default in Mendix 10/11 — reads CSS custom
#      properties and never reads that SCSS variable. The assignment compiled to NOTHING.
#      Measured in deployment/web/theme.compiled.css:
#
#          --brand:         #FC3122     <- ours, present, correct
#          --brand-primary: #264ae5     <- the framework default, untouched
#          var(--brand)     0 occurrences
#
#   2. THE COMPONENT CLASSES WERE NEVER PORTED AT ALL. 20 classes defined in the design system,
#      0 present in the built stylesheet. `ds-muted` sat on 12 widgets and resolved to the body
#      colour, so every caption on every page rendered at full ink.
#
#   3. THE PORT ALSO WON NOTHING IT DID SET, because a project theme module's :root is emitted
#      BEFORE theme/web/custom-variables.scss in the compiled sheet. Anything the module said
#      about a framework knob lost the cascade to the stock value.
#
# `mx check` returned 0 errors. `mxcli lint` returned 0 errors. The MDL suite was green, both
# e2e journeys passed, and check-design-portability.sh had nothing to say, because every one of
# those looks at the model or at the authored stylesheet and none of them looks at the BUILT one.
# It was found by a human opening a screenshot and asking why the UI was poor.
#
# ── WHAT THIS CHECKS, AND WHY IT NEEDS NO TABLE OF FRAMEWORK DEFAULTS ───────────────────────
#
# The tempting check is "is --brand-primary still #264ae5". That is a cache of one framework's
# one version — the defect CLAUDE.md's authoring rule 5 forbids, and it goes stale on the next
# Atlas release. So the question is inverted, and then it needs no such table:
#
#     For every knob the framework declares in its own customization file, is the winning
#     definition in the BUILT stylesheet pointed at a design-system token?
#
# A framework's customization file enumerates its own knobs; that is what it is for. Count how
# many are bound. Zero bound is not a style opinion, it is a wire that was never connected.
#
# Four passes, each with a denominator, because a pass that cannot say what it covered has not
# covered it:
#
#   1  knobs bound        N of M framework knobs point at a design-system token.  0 = VIOLATION
#   2  tokens arrived     N of M design-system tokens exist in the built sheet.   0 = VIOLATION
#      tokens valued      K of M carry the DESIGN's value there (not just its name). K < N = WARN
#   3  classes arrived    N of M design-system classes exist in the built sheet.  0 = VIOLATION
#   4  dead SCSS bridge   `$x: var(--y)` while the theme runs on custom properties. any = VIOL
#
# Plus one WARN pass: classes the MODEL asks for that the built sheet does not define. That is
# how `ds-help` was found on the same run — a class name typed from memory, on a live widget,
# styling nothing.
#
#   project-bin/check-design-reaches-app.sh                     # defaults, from the project root
#   project-bin/check-design-reaches-app.sh <design.css> <built.css> [custom-variables.scss]
#
# Exit 0 clean, 1 violations, 2 inspected nothing or a pass could not run (NOT a pass).
#
# ── BOTH LAYOUTS (2026-09-28) ───────────────────────────────────────────────────────────────
#
# The theme, themesource and deployment trees sit beside the .mpr, NOT at the project root.
# On a single-tree checkout those are the same directory; on a two-tree checkout (repo at the
# root, the app under app/) they are not. This script used to read theme/web/custom-variables.scss
# relative to the working directory, found nothing on a two-tree checkout, and printed
# "knobs bound 0 of 0" under "clean, 1 warning" — a false clean on a Mendix 11.14 app whose
# real figure, with the path given by hand, was 26 of 30 knobs bound and 157 of 157 tokens.
# The model directory is now resolved the way every other project-bin script resolves it
# (find_model_dir in _common.sh: $PROJECT_ROOT, $MPR_FILE, the app/ probe), and a knob file
# that cannot be found, or that declares no knobs, is an instrument fault — exit 2, never clean.
#
# THIS CHECK REQUIRES A BUILD. That is the point: there is no way to answer "did it reach the
# app" from source alone, which is exactly why nothing answered it. With no built stylesheet it
# exits 2 and says so, and 2 is not green.

set -uo pipefail

DESIGN="${1:-}"
BUILT="${2:-}"

# ── Where things live ───────────────────────────────────────────────────────────────────────
# ROOT holds design/ and mdlsource/; MODEL_DIR holds the .mpr and, beside it, theme/,
# themesource/ and deployment/. The script has always run from the project root, so ROOT is
# $PROJECT_ROOT when set, else the working directory — not _common.sh's own tier-2 guess, which
# for the toolkit's shared copy is the toolkit. MODEL_DIR comes from find_model_dir when an .mpr
# can be found; a copy installed beside an older _common.sh, or a tree with no .mpr, falls back
# to probing app/ for the framework's trees.
ROOT="${PROJECT_ROOT:-$(pwd)}"
MODEL_DIR=""
if [ -f "$(dirname "${BASH_SOURCE[0]}")/_common.sh" ]; then
  PROJECT_ROOT="$ROOT"
  . "$(dirname "${BASH_SOURCE[0]}")/_common.sh"
  if type find_model_dir >/dev/null 2>&1; then
    MODEL_DIR="$(find_model_dir 2>/dev/null)" || MODEL_DIR=""
  fi
fi
if [ -z "$MODEL_DIR" ]; then
  MODEL_DIR="$ROOT"
  if [ ! -d "$ROOT/theme" ] && [ ! -d "$ROOT/deployment" ] && { [ -d "$ROOT/app/theme" ] || [ -d "$ROOT/app/deployment" ]; }; then
    MODEL_DIR="$ROOT/app"
  fi
fi
# Paths print relative to where the user stands when they can; absolute otherwise.
rel() { case "$1" in "$(pwd)"/*) printf '%s' "${1#"$(pwd)"/}" ;; *) printf '%s' "$1" ;; esac; }

# The design system stylesheet is the CSS design/design-system.html links, else design/ds.css,
# else design/design-system.css — _design-css.sh, the one rule Stage 3, Stage 5 and design-audit
# share (#856: a design/_ds.css the showcase linked passed Stage 3 and was never found here, so
# this obligation stayed owed for a whole build). A copy installed beside no _design-css.sh keeps
# the old fixed names.
DS_LINKED_MISSING=""
if [ -z "$DESIGN" ]; then
  if [ -f "$(dirname "${BASH_SOURCE[0]}")/_design-css.sh" ]; then
    . "$(dirname "${BASH_SOURCE[0]}")/_design-css.sh"
    c="$(mxtk_design_css "$ROOT/design" "$MODEL_DIR/design")" && DESIGN="$(rel "$c")"
    for c in "$ROOT/design/design-system.html" "$MODEL_DIR/design/design-system.html"; do
      [ -f "$c" ] || continue
      DS_LINKED_MISSING="$(mxtk_design_css_links "$c" | while IFS= read -r l; do [ -f "$l" ] || printf ' %s' "$(rel "$l")"; done)"
      break
    done
  else
    for c in "$ROOT/design/ds.css" "$ROOT/design/design-system.css" "$MODEL_DIR/design/ds.css" "$MODEL_DIR/design/design-system.css"; do
      [ -f "$c" ] && { DESIGN="$(rel "$c")"; break; }
    done
  fi
fi
# A `mxcli docker build` writes its compiled theme under .docker/build/, not deployment/, so a
# project that only ever ran the docker stack had no BUILT stylesheet here and this check
# exited 2 on an app that was up and serving the theme (field report, 2026-10-02). When both
# trees exist, the NEWER file wins — it is the one the running app was built from.
BUILT_ABS=""
if [ -z "$BUILT" ]; then
  for c in "$MODEL_DIR/deployment/web/theme.compiled.css" "$MODEL_DIR/deployment/web/theme.css"; do
    [ -f "$c" ] && { BUILT_ABS="$c"; break; }
  done
  # The toolkit's full builds write a copy's deployment/ (.mxtk/build/model/, #686): same rule.
  for c in "$MODEL_DIR/.docker/build/app/web/theme.compiled.css" "$ROOT/.mxtk/build/model/deployment/web/theme.compiled.css"; do
    if [ -f "$c" ] && { [ -z "$BUILT_ABS" ] || [ "$c" -nt "$BUILT_ABS" ]; }; then BUILT_ABS="$c"; fi
  done
  [ -n "$BUILT_ABS" ] && BUILT="$(rel "$BUILT_ABS")"
fi

# The framework's own customization surface. Atlas has called this file the same thing since
# Atlas 2; a project that renamed it passes it as the third argument, or via CUSTOM_VARS.
CUSTOM_VARS="${3:-${CUSTOM_VARS:-$(rel "$MODEL_DIR/theme/web/custom-variables.scss")}}"
THEME_WEB="$MODEL_DIR/theme/web"

if [ -z "$DESIGN" ] || [ ! -f "$DESIGN" ]; then
  printf 'check-design-reaches-app: no design system stylesheet found.\n' >&2
  printf '  Searched: the CSS design/design-system.html links, design/ds.css, design/design-system.css under %s and %s\n' "$ROOT" "$MODEL_DIR" >&2
  [ -n "$DS_LINKED_MISSING" ] && printf '  design-system.html links a stylesheet that does not exist:%s\n' "$DS_LINKED_MISSING" >&2
  printf '  This is NOT a pass. Name it explicitly, or run from the project root.\n' >&2
  exit 2
fi
if [ -z "$BUILT" ] || [ ! -f "$BUILT" ]; then
  printf 'check-design-reaches-app: no BUILT stylesheet found.\n' >&2
  printf '  Searched: deployment/web/theme.compiled.css, deployment/web/theme.css,\n' >&2
  printf '            .docker/build/app/web/theme.compiled.css under %s\n' "$MODEL_DIR" >&2
  printf '  Run a build first. "Did the design system reach the app" cannot be answered from\n' >&2
  printf '  source, and answering it from source is how this defect shipped.\n' >&2
  printf '  This is NOT a pass.\n' >&2
  exit 2
fi

VIOLATIONS=0
WARNINGS=0
FAULTS=0

report() { printf 'FAIL  %s\n      %s\n' "$1" "$2"; VIOLATIONS=$((VIOLATIONS + 1)); }
warn()   { printf 'WARN  %s\n      %s\n' "$1" "$2"; WARNINGS=$((WARNINGS + 1)); }
fault()  { printf 'FAULT %s\n      %s\n' "$1" "$2"; FAULTS=$((FAULTS + 1)); }

# ── Normalise both stylesheets once (#670) ─────────────────────────────────────────────────
# Every reader below is line-based and was written for a pretty-printed sheet: one declaration
# per line, `:root {` alone on its line. A minified or one-line sheet (`:root{--a:1;--b:2}`)
# read as ONE token whose value kept its `}`, and a minified built sheet as having no bare
# :root at all — the report then printed denominators like "1 of 1" over almost nothing.
# So: drop /* comments */, then put every selector (`sel {`), declaration (`prop: value;`) and
# closing `}` on a line of its own. `;` `{` `}` inside (...) or "..." / '...' (url(data:...;base64,..)) do not
# split; a multi-line selector list collapses onto one line; a rule inside @media gets its own
# line. A sheet that was already one-declaration-per-line comes out with the same lines.
normalise_css() {
  awk '
    function emit(s) { gsub(/[ \t\r]+/, " ", s); sub(/^ /, "", s); sub(/ $/, "", s); return s }
    BEGIN { SPECIAL = "[/*\"(){};\\\\\047]"; buf = ""; depth = 0; q = ""; inc = 0 }
    {
      line = $0
      if (!inc && q == "" && depth == 0 && line !~ SPECIAL) { buf = buf " " line; next }
      n = length(line)
      for (i = 1; i <= n; i++) {
        c = substr(line, i, 1)
        if (inc) { if (c == "*" && substr(line, i + 1, 1) == "/") { inc = 0; i++; buf = buf " " } continue }
        if (q != "") {
          buf = buf c
          if (c == "\\") { buf = buf substr(line, i + 1, 1); i++ } else if (c == q) q = ""
          continue
        }
        if (c == "/" && substr(line, i + 1, 1) == "*") { inc = 1; i++; continue }
        if (c == "\"" || c == "\047") { q = c; buf = buf c; continue }
        if (c == "\\") { buf = buf c substr(line, i + 1, 1); i++; continue }
        if (c == "(") { depth++; buf = buf c; continue }
        if (c == ")") { if (depth > 0) depth--; buf = buf c; continue }
        if (depth == 0 && c == "{") { s = emit(buf); print (s == "" ? "{" : s " {"); buf = ""; continue }
        if (depth == 0 && c == ";") { s = emit(buf); if (s != "") print s ";"; buf = ""; continue }
        if (depth == 0 && c == "}") { s = emit(buf); if (s != "") print s; print "}"; buf = ""; continue }
        buf = buf c
      }
      q = ""; buf = buf " "
    }
    END { s = emit(buf); if (s != "") print s }
  ' "$1"
}
NORM_DIR="$(mktemp -d "${TMPDIR:-/tmp}/cdra.XXXXXX")"
trap 'rm -rf "$NORM_DIR"' EXIT
DESIGN_N="$NORM_DIR/design.css"; BUILT_N="$NORM_DIR/built.css"
normalise_css "$DESIGN" > "$DESIGN_N"
normalise_css "$BUILT" > "$BUILT_N"

# A whole-class match: `.card` is present when `.card` is followed by a character that cannot
# continue a class name, never when only `.card-header` exists (a substring match counted it).
has_class() { grep -qE -- "$(printf '%s' "$2" | sed 's/\./\\./g')([^A-Za-z0-9_-]|\$)" "$1"; }

# ── Pass 0: read the design system ──────────────────────────────────────────────────────────
# Tokens: custom properties declared in a :root block. Values too, because a knob may be bound
# by repeating the literal rather than by var() — still bound, and still correct.
TOKENS="$(awk '
  /:root/            { inroot = 1 }
  inroot && /^[[:space:]]*}/ { inroot = 0 }
  inroot && match($0, /--[a-z0-9-]+[[:space:]]*:/) {
    name = substr($0, RSTART, RLENGTH); sub(/[[:space:]]*:$/, "", name)
    rest = substr($0, RSTART + RLENGTH); sub(/;[[:space:]]*$/, "", rest)
    gsub(/^[[:space:]]+|[[:space:]]+$/, "", rest)
    if (!(name in seen)) { seen[name] = 1; print name "\t" rest }
  }
' "$DESIGN_N")"
TOKEN_COUNT="$(printf '%s\n' "$TOKENS" | grep -c '^--' || true)"

# Classes: any `.name` appearing at the head of a rule. Compound selectors contribute each.
CLASSES="$(grep -oE '^[^{@}]*\{' "$DESIGN_N" \
  | grep -oE '\.[A-Za-z_-][A-Za-z0-9_-]*' | sort -u)"
CLASS_COUNT="$(printf '%s\n' "$CLASSES" | grep -c '^\.' || true)"

if [ "$TOKEN_COUNT" -eq 0 ] && [ "$CLASS_COUNT" -eq 0 ]; then
  printf 'check-design-reaches-app: %s declares neither tokens nor classes.\n' "$DESIGN" >&2
  printf '  Nothing to trace. This is NOT a pass.\n' >&2
  exit 2
fi

# ── Pass 1: are the framework's knobs bound to our tokens? ──────────────────────────────────
# Declarations in BARE `:root {` blocks of the built sheet, last one winning. Anything scoped
# — `:root.theme-dark`, `:root.theme-neutral`, a class, a media query — is a theme or a state
# the app is not necessarily wearing, and counting it misreads the cascade.
BUILT_ROOT="$(awk '
  /^[[:space:]]*:root[[:space:]]*\{[[:space:]]*$/ { inroot = 1; next }
  inroot && /^[[:space:]]*\}/                     { inroot = 0; next }
  inroot && match($0, /--[a-zA-Z0-9-]+[[:space:]]*:/) {
    name = substr($0, RSTART, RLENGTH); sub(/[[:space:]]*:$/, "", name)
    rest = substr($0, RSTART + RLENGTH); sub(/;[[:space:]]*$/, "", rest)
    gsub(/^[[:space:]]+|[[:space:]]+$/, "", rest)
    map[name] = rest
  }
  END { for (k in map) print k "\t" map[k] }
' "$BUILT_N")"

# Themed palettes. A design system may keep its whole palette in scoped blocks,
# `:root.theme-light { ... }`, `:root.theme-dark { ... }`, with no bare `:root` at all. Pass 1
# above must stay bare-only (a knob bound inside a theme the app is not wearing is not bound),
# but the value comparison in pass 2b has nothing to compare for such a token in a bare block.
# The honest reading is the SAME block on both sides: a token the design declares in
# `:root.theme-light` is valued when the built sheet's `:root.theme-light` carries that value.
# Output is "scope<TAB>name<TAB>value", first-seen order, last declaration in a scope winning.
scoped_root() {
  awk '
    /^[[:space:]]*:root[^{,]*[.\[:][^{,]*\{[[:space:]]*$/ {
      sel = $0; sub(/[[:space:]]*\{[[:space:]]*$/, "", sel); gsub(/[[:space:]]+/, " ", sel); gsub(/^ | $/, "", sel); inscope = 1; next }
    inscope && /^[[:space:]]*\}/ { inscope = 0; next }
    inscope && match($0, /--[a-zA-Z0-9-]+[[:space:]]*:/) {
      name = substr($0, RSTART, RLENGTH); sub(/[[:space:]]*:$/, "", name)
      rest = substr($0, RSTART + RLENGTH); sub(/;[[:space:]]*$/, "", rest)
      gsub(/^[[:space:]]+|[[:space:]]+$/, "", rest)
      key = sel "\t" name; if (!(key in map)) order[++n] = key; map[key] = rest
    }
    END { for (i = 1; i <= n; i++) print order[i] "\t" map[order[i]] }
  ' "$1"
}
DESIGN_SCOPED="$(scoped_root "$DESIGN_N")"
BUILT_SCOPED="$(scoped_root "$BUILT_N")"
# Names the design declares in a bare `:root`; every other token is themed-only.
DESIGN_BARE_NAMES="$(awk '
  /^[[:space:]]*:root[[:space:]]*\{[[:space:]]*$/ { inroot = 1; next }
  inroot && /^[[:space:]]*\}/ { inroot = 0; next }
  inroot && match($0, /--[a-zA-Z0-9-]+[[:space:]]*:/) { n = substr($0, RSTART, RLENGTH); sub(/[[:space:]]*:$/, "", n); print n }
' "$DESIGN_N" | sort -u)"

KNOB_TOTAL=0
KNOB_BOUND=0
UNBOUND_SAMPLE=""
if [ -f "$CUSTOM_VARS" ]; then
  # Uncommented custom-property declarations in the framework's customization file. A `//`
  # commented line is a knob the framework OFFERS and the project has not taken; it is not
  # unbound, it is unclaimed, and counting it would drown the signal.
  KNOBS="$(grep -oE '^[[:space:]]*--[a-z0-9-]+[[:space:]]*:' "$CUSTOM_VARS" \
    | grep -oE '\-\-[a-z0-9-]+' | sort -u)"
  for knob in $KNOBS; do
    KNOB_TOTAL=$((KNOB_TOTAL + 1))
    # The WINNING definition, read from BARE `:root` blocks only.
    #
    # A plain "last occurrence in the file" reading is wrong and was measured wrong: the last
    # definition of --brand-primary in a real built sheet sits inside `:root.theme-neutral`,
    # a THEME the app does not wear, and reading it reported a correctly bound knob as unbound.
    # An instrument that miscounts its own denominator teaches people to ignore it.
    val="$(printf '%s\n' "$BUILT_ROOT" | awk -F'\t' -v k="$knob" '$1 == k { v = $2 } END { print v }')"
    [ -z "$val" ] && continue
    bound=0
    vals="$(printf '%s' "$val" | tr -d ' ')"
    # (a) bound by reference
    while IFS="$(printf '\t')" read -r tname tval; do
      [ -z "$tname" ] && continue
      # `var(--x)` and `var(--x, fallback)` both use --x
      case "$vals" in *"var($tname)"*|*"var($tname,"*) bound=1; break ;; esac
      # (b) bound by repeating the literal. Only for values that look like a value, so an
      #     empty or inherit-ish token cannot mark every knob bound.
      if [ -n "$tval" ] && [ "${#tval}" -ge 3 ]; then
        stripped="$(printf '%s' "$val" | tr -d ' ')"
        tstripped="$(printf '%s' "$tval" | tr -d ' ')"
        if [ "$stripped" = "$tstripped" ]; then bound=1; break; fi
      fi
    done <<EOF
$TOKENS
EOF
    if [ "$bound" -eq 1 ]; then
      KNOB_BOUND=$((KNOB_BOUND + 1))
    elif [ "$(printf '%s' "$UNBOUND_SAMPLE" | wc -w)" -lt 6 ]; then
      UNBOUND_SAMPLE="$UNBOUND_SAMPLE $knob"
    fi
  done
fi

# ── Pass 2: did the tokens arrive? ──────────────────────────────────────────────────────────
TOKENS_ARRIVED=0
while IFS="$(printf '\t')" read -r tname tval; do
  [ -z "$tname" ] && continue
  grep -qE -- "$tname[[:space:]]*:" "$BUILT_N" && TOKENS_ARRIVED=$((TOKENS_ARRIVED + 1))
done <<EOF
$TOKENS
EOF

# ── Pass 2b: did they arrive WITH THE DESIGN'S VALUE? ───────────────────────────────────────
# A name in the built sheet is not the design in the built sheet. The `mxcli new` template for
# Mendix 11.13 ships its own `--mxt-*` token bridge with its own values; a design system
# authored on the same vocabulary read "40 of 40 tokens arrived" while 8 of 40 carried the
# design's value (brand designed #4f46e5, built #0f6e6b — the template's teal). Field run,
# card-disbursement requirements-driven build, 2026-09-25. So: for each token, compare the
# design's value with the WINNING value in a bare `:root` of the built sheet (the same reading
# as pass 1), case- and whitespace-insensitive.
norm_val() { printf '%s' "$1" | tr -d ' \t' | tr 'A-Z' 'a-z'; }
TOKENS_VALUED=0
VALUE_MISS_SAMPLE=""
VALUE_MISS_N=0
THEMED_TOKENS=0
while IFS="$(printf '\t')" read -r tname tval; do
  [ -z "$tname" ] && continue
  if ! printf '%s\n' "$DESIGN_BARE_NAMES" | grep -qxF -- "$tname" \
     && printf '%s\n' "$DESIGN_SCOPED" | awk -F'\t' -v k="$tname" '$2 == k { f = 1 } END { exit !f }'; then
    # Themed-only token: valued when EVERY scoped block that declares it is matched by the
    # built sheet's same-named block carrying the same value.
    THEMED_TOKENS=$((THEMED_TOKENS + 1))
    themed_ok=1; themed_note=""
    while IFS="$(printf '\t')" read -r dscope dname dval; do
      [ "$dname" = "$tname" ] || continue
      bv="$(printf '%s\n' "$BUILT_SCOPED" | awk -F'\t' -v s="$dscope" -v k="$tname" '$1 == s && $2 == k { v = $3 } END { print v }')"
      if [ -z "$bv" ] || [ "$(norm_val "$bv")" != "$(norm_val "$dval")" ]; then
        themed_ok=0; themed_note="$dscope built ${bv:-absent}, designed $dval"; break
      fi
    done <<EOF
$DESIGN_SCOPED
EOF
    if [ "$themed_ok" -eq 1 ]; then
      TOKENS_VALUED=$((TOKENS_VALUED + 1))
    elif [ "$VALUE_MISS_N" -lt 4 ]; then
      VALUE_MISS_N=$((VALUE_MISS_N + 1))
      VALUE_MISS_SAMPLE="$VALUE_MISS_SAMPLE $tname ($themed_note);"
    fi
    continue
  fi
  bval="$(printf '%s\n' "$BUILT_ROOT" | awk -F'\t' -v k="$tname" '$1 == k { v = $2 } END { print v }')"
  if [ -n "$bval" ] && [ "$(norm_val "$bval")" = "$(norm_val "$tval")" ]; then
    TOKENS_VALUED=$((TOKENS_VALUED + 1))
  elif [ -n "$bval" ] && [ "$VALUE_MISS_N" -lt 4 ]; then
    VALUE_MISS_N=$((VALUE_MISS_N + 1))
    VALUE_MISS_SAMPLE="$VALUE_MISS_SAMPLE $tname (built $bval, designed $tval);"
  fi
done <<EOF
$TOKENS
EOF

# ── Pass 3: did the classes arrive? ─────────────────────────────────────────────────────────
CLASSES_ARRIVED=0
MISSING_CLASS_SAMPLE=""
for cls in $CLASSES; do
  if has_class "$BUILT_N" "$cls"; then
    CLASSES_ARRIVED=$((CLASSES_ARRIVED + 1))
  elif [ "$(printf '%s' "$MISSING_CLASS_SAMPLE" | wc -w)" -lt 6 ]; then
    MISSING_CLASS_SAMPLE="$MISSING_CLASS_SAMPLE $cls"
  fi
done

# ── Pass 4: the dead SCSS-variable bridge ───────────────────────────────────────────────────
# Only dead where the theme actually runs on custom properties. Where it does not, assigning a
# framework SCSS variable is the CORRECT bridge and must not be reported.
CSS_VARS_MODE="unknown"
if grep -rqE '^[[:space:]]*\$use-css-variables[[:space:]]*:[[:space:]]*true' "$THEME_WEB/" 2>/dev/null; then
  CSS_VARS_MODE="true"
elif grep -rqE '^[[:space:]]*\$use-css-variables[[:space:]]*:[[:space:]]*false' "$THEME_WEB/" 2>/dev/null; then
  CSS_VARS_MODE="false"
fi
if [ "$CSS_VARS_MODE" = "true" ]; then
  for f in "$THEME_WEB"/*.scss "$MODEL_DIR"/themesource/*/web/*.scss; do
    [ -f "$f" ] || continue
    case "$f" in */themesource/atlas_*) continue ;; esac
    while IFS= read -r hit; do
      [ -z "$hit" ] && continue
      ln="${hit%%:*}"
      report "$(rel "$f"):$ln assigns a framework SCSS variable while the theme runs \$use-css-variables: true" \
        'That assignment compiles to nothing. Set the matching CSS custom property in the framework customization file instead.'
    done <<EOF
$(grep -nE '^[[:space:]]*\$[a-z0-9-]+[[:space:]]*:[[:space:]]*var\(--' "$f" 2>/dev/null)
EOF
  done
fi

# ── WARN pass: classes the model asks for that the built sheet does not define ──────────────
MODEL_CLASS_TOTAL=0
MODEL_CLASS_MISSING=0
MODEL_MISSING_SAMPLE=""
MDLSOURCE=""
for c in "$ROOT/mdlsource" "$MODEL_DIR/mdlsource"; do [ -d "$c" ] && { MDLSOURCE="$c"; break; }; done
if [ -n "$MDLSOURCE" ]; then
  MODEL_CLASSES="$(grep -rhoE "Class:[[:space:]]*'[^']+'" "$MDLSOURCE" 2>/dev/null \
    | sed "s/.*'\\(.*\\)'/\\1/" | tr ' ' '\n' | grep -E '^[A-Za-z_-][A-Za-z0-9_-]*$' | sort -u)"
  for cls in $MODEL_CLASSES; do
    MODEL_CLASS_TOTAL=$((MODEL_CLASS_TOTAL + 1))
    if ! has_class "$BUILT_N" ".$cls"; then
      MODEL_CLASS_MISSING=$((MODEL_CLASS_MISSING + 1))
      if [ "$(printf '%s' "$MODEL_MISSING_SAMPLE" | wc -w)" -lt 8 ]; then
        MODEL_MISSING_SAMPLE="$MODEL_MISSING_SAMPLE $cls"
      fi
    fi
  done
fi

# ── Verdicts ────────────────────────────────────────────────────────────────────────────────
# A knob file that is missing, or that declares nothing, means Pass 1 read nothing. "0 of 0
# knobs bound" under a clean verdict is the false green this used to print on every two-tree
# checkout, so it is a FAULT: exit 2, the pass is UNMEASURED, never clean.
KNOBS_LINE="$KNOB_BOUND of $KNOB_TOTAL framework knobs point at a design-system token"
if [ ! -f "$CUSTOM_VARS" ]; then
  fault "framework customization file not found: $CUSTOM_VARS" \
    "Pass 1 (knobs bound) did not run. Model directory: $MODEL_DIR. Pass the file as the third argument or CUSTOM_VARS=<path>; on a two-tree checkout check that the .mpr is under app/."
  KNOBS_LINE="UNMEASURED — $CUSTOM_VARS not found"
elif [ "$KNOB_TOTAL" -eq 0 ]; then
  fault "no framework knobs declared in $CUSTOM_VARS" \
    'Pass 1 (knobs bound) read nothing: no uncommented --name: declarations. Point CUSTOM_VARS at the real framework customization file, or say in the review why this project has none.'
  KNOBS_LINE="UNMEASURED — no knobs declared in $CUSTOM_VARS"
elif [ "$KNOB_BOUND" -eq 0 ]; then
  report "0 of $KNOB_TOTAL framework knobs are bound to a design-system token" \
    "The framework is still wearing its own defaults. Unbound:${UNBOUND_SAMPLE:- (all)}"
fi

if [ "$TOKENS_ARRIVED" -eq 0 ] && [ "$TOKEN_COUNT" -gt 0 ]; then
  report "0 of $TOKEN_COUNT design-system tokens exist in $BUILT" \
    'The port did not reach the build at all. Check that the theme module directory name matches a real module.'
fi

if [ "$TOKENS_ARRIVED" -gt 0 ] && [ "$TOKENS_VALUED" -lt "$TOKENS_ARRIVED" ]; then
  warn "$TOKENS_ARRIVED of $TOKEN_COUNT design-system tokens exist in $BUILT by name, $TOKENS_VALUED carry the design's value" \
    "Differing:${VALUE_MISS_SAMPLE:- (none in a bare :root or a matching themed block)} — a name the framework or app template also defines is not the design arriving. Read the values, not the count."
fi

if [ "$CLASS_COUNT" -gt 0 ] && [ "$CLASSES_ARRIVED" -eq 0 ]; then
  report "0 of $CLASS_COUNT design-system classes exist in $BUILT" \
    'Every class the pages reference resolves to nothing. Port the component rules, not only the tokens.'
elif [ "$CLASS_COUNT" -gt 0 ] && [ "$CLASSES_ARRIVED" -lt "$CLASS_COUNT" ]; then
  warn "$CLASSES_ARRIVED of $CLASS_COUNT design-system classes exist in $BUILT" \
    "Absent:${MISSING_CLASS_SAMPLE:- (none sampled)} — dormant until a widget carries one, then silently inert."
fi

if [ "$MODEL_CLASS_MISSING" -gt 0 ]; then
  warn "$MODEL_CLASS_MISSING of $MODEL_CLASS_TOTAL classes the MODEL asks for are not defined in $BUILT" \
    "Sample:${MODEL_MISSING_SAMPLE} — a class on a live widget that styles nothing. Atlas's own class names are legitimate; anything project-shaped here is a name typed from memory."
fi

printf '\n'
printf 'design system   %s\n' "$DESIGN"
printf 'built stylesheet %s\n' "$BUILT"
printf 'knob file       %s\n' "$CUSTOM_VARS"
printf 'knobs bound     %s\n' "$KNOBS_LINE"
printf 'tokens arrived  %s of %s\n' "$TOKENS_ARRIVED" "$TOKEN_COUNT"
printf 'tokens valued   %s of %s carry the design value in a bare :root (%s themed-only, compared block for block)\n' "$TOKENS_VALUED" "$TOKEN_COUNT" "$THEMED_TOKENS"
printf 'classes arrived %s of %s\n' "$CLASSES_ARRIVED" "$CLASS_COUNT"
printf 'model classes   %s of %s asked for by the model are undefined\n' "$MODEL_CLASS_MISSING" "$MODEL_CLASS_TOTAL"
printf 'css-vars mode   $use-css-variables: %s\n' "$CSS_VARS_MODE"

if [ "$VIOLATIONS" -gt 0 ]; then
  printf '\ncheck-design-reaches-app: %s violation(s).\n' "$VIOLATIONS"
  printf 'The design system exists and the app is not wearing it. Fix the BINDING, not the tokens\n'
  printf '—-the tokens were never the problem, which is why every other check stayed green.\n'
  exit 1
fi
if [ "$FAULTS" -gt 0 ]; then
  printf '\ncheck-design-reaches-app: %s pass(es) could not run — UNMEASURED, NOT a pass.\n' "$FAULTS"
  exit 2
fi
if [ "$WARNINGS" -gt 0 ]; then
  printf '\ncheck-design-reaches-app: clean, %s warning(s) — read them.\n' "$WARNINGS"
  exit 0
fi
printf '\ncheck-design-reaches-app: clean.\n'
