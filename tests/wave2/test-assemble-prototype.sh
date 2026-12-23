#!/bin/bash
# test-assemble-prototype.sh: pin what assemble-prototype.js promises about prototype.html.
#
# The prototype is an ASSEMBLED OUTPUT that a stakeholder clicks and three instruments read a
# screen back out of (page-fidelity.js, check-page-shell.sh, check-prototype-links.js). So the
# properties worth pinning are the ones a reader relies on without looking: one section per
# screen under the right route, links between wireframe FILES turned into routes, ds.css inlined
# once, the annotation apparatus hidden by default, and the same input giving the same bytes
# (a generated file that changes on every run is a file nobody can review in a diff).
#
# Fixtures are generated at runtime in a mktemp dir, never committed.
#
# Usage: bash test-assemble-prototype.sh [path-to-assemble-prototype.js]

set -u

TOOLKIT="$(cd "$(dirname "$0")/../.." && pwd)"
SUT="${1:-$TOOLKIT/project-bin/assemble-prototype.js}"
SUT="$(cd "$(dirname "$SUT")" && pwd)/$(basename "$SUT")"   # fixtures cd away; a relative $1 must survive

PASS=0; FAIL=0
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT

ok()   { PASS=$((PASS+1)); printf '  ok   %s\n' "$1"; }
bad()  { FAIL=$((FAIL+1)); printf '  FAIL %s\n     %s\n' "$1" "${2:-}"; }
check(){ if [ "$2" = "$3" ]; then ok "$1"; else bad "$1" "expected '$3', got '$2'"; fi; }
has()  { case "$2" in *"$3"*) ok "$1" ;; *) bad "$1" "missing '$3'" ;; esac; }
hasnt(){ case "$2" in *"$3"*) bad "$1" "unexpected '$3'" ;; *) ok "$1" ;; esac; }
count(){ printf '%s' "$1" | grep -o -- "$2" | wc -l | tr -d ' '; }

command -v node >/dev/null 2>&1 || { echo "test-assemble-prototype: node not available, skipping"; exit 0; }

printf 'test-assemble-prototype: %s\n' "$SUT"

# ── fixture: three screens, one named by data-route, one kebab-cased, one home ───────────
P="$TMP/proj"
mkdir -p "$P/design/wireframes"
cat > "$P/design/ds.css" <<'EOF'
:root { --ds-sentinel-token: #123456; }
.btn { color: var(--ds-sentinel-token); }
EOF
cat > "$P/design/wireframes/Home.html" <<'EOF'
<!doctype html>
<html><head><title>Start screen</title><link rel="stylesheet" href="../ds.css">
<style>
/* a comment naming {braces} must not break the scoper */
body { margin: 0 }
main{max-width:900px}
.tile, .card:is(.a, .b) { padding: 4px }
@media (max-width: 600px) { .tile { padding: 0 } }
@keyframes spin { from { transform: rotate(0) } to { transform: rotate(1turn) } }
</style></head>
<body>
<main><h1>Start</h1><a class="tile" href="OrderList.html">Orders</a></main>
<div class="wf-note">annotation text</div>
<table class="bind"><tr><th>Element</th><th>Widget</th><th>Datasource</th></tr>
<tr><td>Orders tile</td><td>action button</td><td>Nav to Order_Overview</td></tr></table>
</body></html>
EOF
cat > "$P/design/wireframes/OrderList.html" <<'EOF'
<html><head><title>Orders</title><link rel="stylesheet" href="../ds.css"></head>
<body>
<main><h1>Orders</h1><a href="./OrderDetail.html#top">Open order</a> <a href="#/home">Back</a>
<a href="https://example.invalid/Elsewhere.html">external</a></main>
</body></html>
EOF
cat > "$P/design/wireframes/OrderDetail.html" <<'EOF'
<html><head><title>Order</title><link rel="stylesheet" href="../ds.css"></head>
<body data-route="detail">
<main><h1>Order</h1><a href="OrderList.html">Back to list</a></main>
</body></html>
EOF

run() { ( cd "$P" && node "$SUT" "$@" 2>&1 ); }
code(){ ( cd "$P" && node "$SUT" "$@" >/dev/null 2>&1; printf '%s' "$?" ); }

echo "  -- assembles"
out="$(run)"
check "exit 0 on a valid wireframe set" "$(code)" "0"
has   "reports the screen count and default route" "$out" "3 screen(s)"
[ -f "$P/design/prototype.html" ] && ok "writes design/prototype.html" || bad "writes design/prototype.html" "no file"
H="$(cat "$P/design/prototype.html" 2>/dev/null)"

echo "  -- one section per screen, under the right route"
check "three screen sections"                  "$(count "$H" '<section data-route=')" "3"
has   "data-route on <body> wins"               "$H" '<section data-route="detail" data-source="OrderDetail.html"'
has   "no data-route: kebab-cased filename"     "$H" '<section data-route="order-list" data-source="OrderList.html"'
has   "home is the default route"               "$H" 'data-default-route="home"'
has   "every section carries its end marker"    "$H" '<!-- proto-end:order-list -->'

echo "  -- links"
has   "Other.html becomes #/route"              "$H" '<a class="tile" href="#/order-list">Orders</a>'
has   "./Other.html#part becomes #/route"       "$H" 'href="#/detail">Open order'
has   "a file named by data-route maps to it"   "$H" 'href="#/order-list">Back to list'
has   "an existing #/route link is kept"        "$H" 'href="#/home">Back'
has   "a non-wireframe .html link is untouched" "$H" 'href="https://example.invalid/Elsewhere.html"'
hasnt "no wireframe file name survives as a link" "$H" 'href="OrderList.html"'

echo "  -- design system and screen CSS"
check "ds.css inlined exactly once"             "$(count "$H" 'ds-sentinel-token: #123456')" "1"
hasnt "no per-screen link to ds.css remains"    "$H" 'href="../ds.css"'
has   "screen CSS is scoped to its section"     "$H" 'section[data-route="home"] main{max-width:900px}'
has   "a body rule targets the section"         "$H" 'section[data-route="home"] { margin: 0 }'
has   "selectors inside :is() are not split"    "$H" 'section[data-route="home"] .card:is(.a, .b)'
has   "@media rules are scoped inside"          "$H" 'section[data-route="home"] .tile { padding: 0 }'
has   "@keyframes are left alone"               "$H" '@keyframes spin { from { transform: rotate(0) }'

echo "  -- bindings toggle and screen index"
has   "bindings are hidden unless toggled"      "$H" 'body:not(.proto-show-bindings) #proto-screens'
has   "table.bind is in the hidden set"         "$H" 'table.bind'
has   "the toggle control exists"               "$H" 'id="proto-bindings"'
has   "the annotation itself is still in the page" "$H" '<table class="bind">'
has   "the index lists every route"             "$H" '<a href="#/detail">Order</a>'
has   "the index uses the screen's <title>"     "$H" '<a href="#/home">Start screen</a>'

echo "  -- self-contained and deterministic"
hasnt "no external script"                      "$H" '<script src='
hasnt "no external stylesheet"                  "$H" '<link rel="stylesheet"'
cp "$P/design/prototype.html" "$TMP/first.html"
run >/dev/null
if cmp -s "$TMP/first.html" "$P/design/prototype.html"; then ok "same input, same bytes"; else bad "same input, same bytes" "second run differs"; fi

echo "  -- index beats home; first file is the fallback"
cp "$P/design/wireframes/Home.html" "$P/design/wireframes/index.html"
sed 's/<body>/<body data-route="start">/' "$P/design/wireframes/Home.html" > "$P/design/wireframes/Home.html.tmp" && mv "$P/design/wireframes/Home.html.tmp" "$P/design/wireframes/Home.html"
run >/dev/null
has   "index is the default when present"       "$(cat "$P/design/prototype.html")" 'data-default-route="index"'
rm "$P/design/wireframes/index.html"
run >/dev/null
has   "no index/home: first screen by filename" "$(cat "$P/design/prototype.html")" 'data-default-route="start"'

echo "  -- input errors exit 2"
sed 's/<body data-route="start">/<body data-route="detail">/' "$P/design/wireframes/Home.html" > "$P/design/wireframes/Dup.html"
out="$(run)"
check "a duplicate route exits 2"               "$(code)" "2"
has   "and names both files"                    "$out" "claimed by both"
rm "$P/design/wireframes/Dup.html"
mkdir -p "$TMP/empty/design/wireframes"
check "no wireframes exits 2"                   "$( cd "$TMP/empty" && node "$SUT" >/dev/null 2>&1; printf '%s' "$?" )" "2"

echo "  -- shared id across screens is namespaced per screen"
IDNS="$TMP/idns"
mkdir -p "$IDNS/design/wireframes"
cat > "$IDNS/design/wireframes/ScreenA.html" <<'EOF'
<html><head><title>A</title></head>
<body>
<main><button id="toggle-btn">Open</button>
<div id="shared-modal">A's modal</div></main>
<script>function toggleModal(){document.getElementById('shared-modal').classList.toggle('open');}</script>
</body></html>
EOF
cat > "$IDNS/design/wireframes/ScreenB.html" <<'EOF'
<html><head><title>B</title></head>
<body>
<main><button id="toggle-btn">Open</button>
<button data-bind="export-row">Export</button>
<button data-bind="New order">New order</button>
<div id="shared-modal">B's modal</div>
<table class="bind"><tr><th>Element</th><th>Widget</th></tr>
<tr id="export-row"><td>Export button</td><td>button</td></tr>
<tr><td>New order</td><td>button</td></tr></table></main>
<script>function toggleModal(){document.getElementById('shared-modal').classList.toggle('open');}</script>
</body></html>
EOF
( cd "$IDNS" && node "$SUT" >/dev/null 2>&1 )
IH="$(cat "$IDNS/design/prototype.html" 2>/dev/null)"
has   "screen A's id is namespaced"             "$IH" 'id="screen-a--shared-modal"'
has   "screen B's id is namespaced"             "$IH" 'id="screen-b--shared-modal"'
hasnt "the bare shared id no longer appears"    "$IH" 'id="shared-modal"'
has   "screen A's getElementById is rewritten"  "$IH" "getElementById('screen-a--shared-modal')"
has   "screen B's getElementById is rewritten"  "$IH" "getElementById('screen-b--shared-modal')"
has   "data-bind naming a row id follows the row" "$IH" 'data-bind="screen-b--export-row"'
has   "data-bind naming a row label is left alone" "$IH" 'data-bind="New order"'

echo "  -- shared function name across screens is namespaced per screen (onclick, with args, no-script screen)"
FNNS="$TMP/fnns"
mkdir -p "$FNNS/design/wireframes"
cat > "$FNNS/design/wireframes/ScreenA.html" <<'EOF'
<html><head><title>A</title></head>
<body>
<main>
<button id="toggle-btn" onclick="toggleCopilot()">Open</button>
<button id="kebab-btn" onclick="toggleKebab(this)">More</button>
<div id="copilot-modal">A's modal</div>
</main>
<script>
function toggleCopilot() { document.getElementById('copilot-modal').classList.toggle('open'); }
function toggleKebab(btn) { btn.closest('.wrap').classList.add('open'); }
</script>
</body></html>
EOF
cat > "$FNNS/design/wireframes/ScreenB.html" <<'EOF'
<html><head><title>B</title></head>
<body>
<main><button id="toggle-btn" onclick="toggleCopilot()">Open</button>
<div id="copilot-modal">B's modal</div></main>
<script>
function toggleCopilot() { document.getElementById('copilot-modal').classList.toggle('open'); }
</script>
</body></html>
EOF
cat > "$FNNS/design/wireframes/ScreenC.html" <<'EOF'
<html><head><title>C</title></head>
<body><main><h1>No scripts here</h1></main></body></html>
EOF
( cd "$FNNS" && node "$SUT" >/dev/null 2>&1 )
FH="$(cat "$FNNS/design/prototype.html" 2>/dev/null)"
has   "screen A's onclick calls through A's namespace"      "$FH" "onclick=\"window.__proto['screen-a'].toggleCopilot()\""
has   "screen B's onclick calls through B's namespace (same fn name)" "$FH" "onclick=\"window.__proto['screen-b'].toggleCopilot()\""
has   "an onclick with an argument keeps its argument"      "$FH" "onclick=\"window.__proto['screen-a'].toggleKebab(this)\""
has   "screen A's IIFE exports its own toggleCopilot"       "$FH" "window.__proto['screen-a'].toggleCopilot = toggleCopilot;"
has   "screen B's IIFE exports its own toggleCopilot"       "$FH" "window.__proto['screen-b'].toggleCopilot = toggleCopilot;"
check "each screen's function is declared exactly once (own IIFE, not merged)" \
      "$(count "$FH" 'function toggleCopilot')" "2"
has   "a screen with no <script> at all is left alone"      "$FH" '<section data-route="screen-c"'
hasnt "no <script> tag is introduced for a script-less screen" \
      "$(printf '%s' "$FH" | sed -n '/data-route="screen-c"/,/proto-end:screen-c/p')" '<script'

# ── #632: the wireframe's <body class> survives assembly ──────────────────────────────────
# A design system scoping border-box to `.rc-app *` (and a screen rule `body.rc-app ...`) stopped
# applying once the assembled page had a bare <body>: every width:100% input overflowed its card
# by 17-18 px in the prototype while each wireframe rendered fine. Shape taken from the field
# run's wireframes (<body class="wf-page rc-app">, a .wf-layout frame wrapper).
BC="$TMP/bodyclass"; mkdir -p "$BC/design/wireframes"
cat > "$BC/design/ds.css" <<'EOF'
.rc-app *, .rc-app *::before, .rc-app *::after { box-sizing: border-box; }
.rc-card { width: 300px; padding: 0; overflow: visible; }
.rc-input { display: block; width: 100%; padding: 8px; border: 1px solid #999; }
EOF
cat > "$BC/design/wireframes/Login.html" <<'EOF'
<!doctype html>
<html><head><title>Login</title><link rel="stylesheet" href="../ds.css">
<style>body.rc-app .rc-btn { display:block; width:100%; padding:0 8px; border:1px solid #333; }</style></head>
<body class="wf-page rc-app">
<div class="wf-layout"><div class="rc-card" id="card">
<input class="rc-input" id="user"><button class="rc-btn" id="go">Log in</button>
</div><div class="wf-note">annotation</div></div>
</body></html>
EOF
BCERR="$( cd "$BC" && node "$SUT" 2>&1 >/dev/null )"
BH="$(cat "$BC/design/prototype.html" 2>/dev/null)"
has   "#632 body class carried onto the screen's section" "$BH" '<section data-route="login" data-source="Login.html" data-title="Login" class="wf-page rc-app">'
has   "#632 a screen's body.rc-app rule now targets the classed section" "$BH" 'section[data-route="login"].rc-app .rc-btn'
has   "#632 hide rule never matches the section itself"   "$BH" '#proto-screens > section[data-route] :is([class^="wf-"]'
has   "#632 .wf-layout is a layout wrapper, not an annotation" "$BH" ':not(.wf-layout)'
SA="$(node "$(dirname "$SUT")/prototype-route.js" "$BC/design/prototype.html#/login" 2>&1)"
has   "#632 standalone() gives the body class back" "$SA" '<body class="wf-page rc-app">'
has   "#632 standalone() unscopes the classed rule to body.rc-app" "$SA" 'body.rc-app .rc-btn'
hasnt "#632 no ds.css body.<class> warning when ds.css uses .rc-app *" "$BCERR" 'scopes rules to body.'
cp "$BC/design/ds.css" "$BC/ds.keep"
printf 'body.rc-app input { width: 100%%; }\n' >> "$BC/design/ds.css"
BCERR="$( cd "$BC" && node "$SUT" 2>&1 >/dev/null )"
has   "#632 a ds.css body.rc-app rule is named on stderr, not silently dead" "$BCERR" 'scopes rules to body.rc-app'
cp "$BC/ds.keep" "$BC/design/ds.css"; ( cd "$BC" && node "$SUT" >/dev/null 2>&1 )

# Real-Chromium overflow probe (the process-map T6/fit-probe pattern): at 390 px phone width with
# bindings OFF, the frame must not be 0 px wide and the input/button must end inside the card.
# Before the fix both fail: .wf-layout is display:none (0 px - the false green) and the
# content-box input is 18 px wider than its card. Skipped, loudly, when no browser is present.
CHROME="${CHROME:-}"
if [ -z "$CHROME" ]; then
  MAC_CHROME=""; [ "$(uname)" = Darwin ] && MAC_CHROME="/Applic""ations/Google Chrome.app/Contents/MacOS/Google Chrome"   # macOS only; elsewhere PATH or skipped
  for c in "$MAC_CHROME" google-chrome chromium chromium-browser; do
    if { [ -n "$c" ] && [ -x "$c" ]; } || command -v "$c" >/dev/null 2>&1; then CHROME="$c"; break; fi
  done
fi
if [ -n "$CHROME" ]; then
  PROBE='<script>setTimeout(function(){var c=document.querySelector(".rc-card").getBoundingClientRect();var o=0;document.querySelectorAll(".rc-card .rc-input,.rc-card .rc-btn").forEach(function(e){var r=e.getBoundingClientRect();o=Math.max(o,Math.round(r.right-c.right));});document.title="FIT:w"+Math.round(c.width)+":over"+o;},300);</script></body>'
  node -e 'const fs=require("fs");const f=process.argv[1];fs.writeFileSync(f,fs.readFileSync(f,"utf8").replace("</body>",process.argv[2]));' "$BC/design/prototype.html" "$PROBE"
  TO=""; command -v timeout >/dev/null 2>&1 && TO="timeout 60"   # no coreutils timeout on stock macOS
  FIT="$( ($TO "$CHROME" --headless=new --disable-gpu --no-sandbox --virtual-time-budget=3000 --window-size=390,844 --dump-dom "file://$BC/design/prototype.html" </dev/null 2>/dev/null || true) | grep -o 'FIT:[^<]*' | head -1)"
  case "$FIT" in
    FIT:*) check "#632 Chromium @390px, bindings off: card 300 px wide, 0 px overflow" "$FIT" "FIT:w300:over0" ;;
    *) echo "  skip Chromium probe unreadable" ;;
  esac
  # Same probe with bindings ON, so the body-class defect is measured on its own (before the fix:
  # FIT:w300:over18 - the field run's 17-18 px).
  ( cd "$BC" && node "$SUT" >/dev/null 2>&1 )
  node -e 'const fs=require("fs");const f=process.argv[1];fs.writeFileSync(f,fs.readFileSync(f,"utf8").replace("</body>",process.argv[2]));' "$BC/design/prototype.html" "${PROBE/setTimeout(/document.body.classList.add(\"proto-show-bindings\");setTimeout(}"
  FIT="$( ($TO "$CHROME" --headless=new --disable-gpu --no-sandbox --virtual-time-budget=3000 --window-size=390,844 --dump-dom "file://$BC/design/prototype.html" </dev/null 2>/dev/null || true) | grep -o 'FIT:[^<]*' | head -1)"
  case "$FIT" in
    FIT:*) check "#632 Chromium @390px, bindings on: inputs/buttons end inside their card" "$FIT" "FIT:w300:over0" ;;
    *) echo "  skip Chromium probe unreadable" ;;
  esac
else
  echo "  skip no Chrome/Chromium found (set CHROME=/path/to/chrome)"
fi

# ── the shipped low-fi sheet: a wireframe's <link> is not carried, so the file is inlined ──
K="$TMP/kit"; mkdir -p "$K/design/wireframes"
printf '.btn { min-height: 44px }\n' > "$K/design/ds.css"
cp "$TOOLKIT/templates/design/wireframe.css" "$K/design/wireframes/wireframe.css"
cat > "$K/design/wireframes/Home.html" <<'WF'
<html><head><title>Start</title><link rel="stylesheet" href="wireframe.css"><link rel="stylesheet" href="../ds.css"></head>
<body><main><h1>Start</h1></main></body></html>
WF
( cd "$K" && node "$SUT" >/dev/null 2>&1 )
KH="$(cat "$K/design/prototype.html" 2>/dev/null)"
check "wireframe.css inlined exactly once"        "$(count "$KH" '<style data-proto-wireframe>')" "1"
case "$KH" in *'<style data-proto-wireframe>'*'<style data-proto-ds>'*) ok "wireframe.css comes before ds.css, so ds.css wins" ;; *) bad "wireframe.css comes before ds.css" "order wrong" ;; esac
has   "a linking screen's section carries wf-kit" "$KH" 'data-title="Start" class="wf-kit"'
hasnt "no wireframe.css file: no extra style block" "$H" 'data-proto-wireframe'
hasnt "the sheet holds no tag text"               "$(cat "$K/design/wireframes/wireframe.css")" '<'
for case_ in own other; do
  C="$TMP/kit-$case_"; mkdir -p "$C/design/wireframes"; echo '/* ds */' > "$C/design/ds.css"
  if [ "$case_" = own ]; then echo '.row{}' > "$C/design/wireframes/wireframe.css"; href=wireframe.css
  else cp "$TOOLKIT/templates/design/wireframe.css" "$C/design/wireframes/my-wireframe.css"; href=my-wireframe.css; fi
  printf '<html><head><link rel="stylesheet" href="%s"></head><body><h1>Start</h1></body></html>\n' "$href" > "$C/design/wireframes/Home.html"
  ( cd "$C" && node "$SUT" >/dev/null 2>&1 )
  [ -f "$C/design/prototype.html" ] || bad "$case_: prototype written" ""
  hasnt "$case_ stylesheet is not the kit: nothing inlined, no wf-kit" "$(cat "$C/design/prototype.html" 2>/dev/null)" 'class="wf-kit"'
  hasnt "$case_ stylesheet is not the kit: no style block" "$(cat "$C/design/prototype.html" 2>/dev/null)" '<style data-proto-wireframe>'
done
hasnt "no external reference in the sheet"        "$(cat "$K/design/wireframes/wireframe.css")" '@import'
hasnt "no url() in the sheet"                     "$(cat "$K/design/wireframes/wireframe.css")" 'url('

# ── #915: url(#X) references move with the ids they name; #918: a head comment that says <style> ──
# Before #915 the ids were namespaced and every url(#X) still named the old id, so SVG arrowheads,
# gradients and clip paths vanished from prototype.html (exit 0). Before #918 the head <style> regex
# started inside a comment mentioning "<style>" and the first CSS rule got the comment as selector.
U="$TMP/urlref"; mkdir -p "$U/wf"; echo '/* ds */' > "$U/ds.css"
cat > "$U/wf/ArrowDemo.html" <<'WF'
<html><head><style>.x { fill: url(#g1) }</style></head><body>
<a href="Comment.html">c</a>
<svg><defs><marker id="arr" viewBox="0 0 10 10"><path d="M0,0 L10,5 L0,10 z"/></marker>
<linearGradient id="g1"><stop offset="0" stop-color="#000"/></linearGradient>
<clipPath id="clip"><rect width="5" height="5"/></clipPath></defs>
<path d="M10,30 L180,30" marker-end="url(#arr)"/>
<rect width="50" height="10" fill="url('#g1')"/>
<rect style="clip-path: url(#clip)" fill="url(#not-on-this-screen)"/>
</svg>
<style>.y { stroke: url(#arr) }</style>
</body></html>
WF
cat > "$U/wf/Comment.html" <<'WF'
<html><head><!-- note: the <style> below is drawing layout -->
<style>.first-rule{display:flex;justify-content:center} .second-rule{color:#123456}</style></head>
<body><a href="ArrowDemo.html">a</a><script>/* <!-- kept: JS, not an HTML comment --> */ var k = 1;</script></body></html>
WF
node "$SUT" --wireframes "$U/wf" --ds "$U/ds.css" --out "$U/prototype.html" >/dev/null 2>&1 </dev/null
UH="$(cat "$U/prototype.html" 2>/dev/null)"
has   "#915 marker-end url(#X) is namespaced with its id" "$UH" 'marker-end="url(#arrow-demo--arr)"'
has   "#915 quoted fill url('#X') is namespaced" "$UH" "fill=\"url('#arrow-demo--g1')\""
has   "#915 url(#X) inside style= is namespaced" "$UH" 'clip-path: url(#arrow-demo--clip)'
has   "#915 a url(#X) naming no id on this screen is left as drawn" "$UH" 'fill="url(#not-on-this-screen)"'
hasnt "#915 no url() still names a bare screen id" "$UH" 'url(#arr)'
check "#915 a body <style> url(#X) is namespaced once, not twice" "$(count "$UH" 'arrow-demo--arrow-demo--')" "0"
has   "#915 a body <style> url(#X) is namespaced" "$UH" 'stroke: url(#arrow-demo--arr)'
has   "#918 the first rule after a head comment mentioning <style> is scoped" "$UH" 'section[data-route="comment"] .first-rule{display:flex'
hasnt "#918 the comment text is not read as CSS" "$UH" 'below is drawing layout'
has   "#918 a <!-- inside a <script> is kept (JS, not a comment)" "$UH" 'kept: JS, not an HTML comment'

printf '\ntest-assemble-prototype: %d passed, %d failed\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
