#!/usr/bin/env bash
# Usage: bash test-design-audit-corpus-fault.sh [path-to-design-audit.js]
#
# Fixture for #856 parts A and A2 in project-tests/e2e/design-audit.js.
#
# The defect (requirements-driven equipment-maintenance app, Mendix 11.16, field comment
# 2026-12-02): the design system lived in design/_ds.css, linked from design-system.html.
# design-audit read a fixed design/ds.css, so the class corpus was empty; the corpus row FAULTed,
# but the class rows still graded against the empty set (51 pass / 21 fail / 20 fault), and the
# review read those as findings.
#   A   DS_CSS is the CSS design-system.html links (resolveDesignCss, the mirror of
#       project-bin/_design-css.sh), so the linked _ds.css loads and never-promoted can fire.
#   A2  with no design CSS at all, every class row is FAULT blockedBy the corpus row — not a
#       pass, not a fail measured against nothing.
#
# Golden input: the page is the CAPTURED `describe --format elk` output that
# test-design-audit-controlbar.sh uses (fixtures/design-audit-controlbar/, mxcli v0.32, Mendix
# 11.8), with one MARKED edit: `Class: 'ds-muted'` added to the data grid's MDL, the same kind of
# mdlSource edit that fixture makes, so the page references one design-system class. The theme is
# the captured fixtures/design-audit-css/theme-excerpt.css. The design files are project-authored
# HTML/CSS, not tool output. Runs --static-only through a stub mxcli: no app, no browser.
# Positive control: the pre-fix script reports `design/ds.css is missing or empty` with a linked
# _ds.css, and grades invented-class `fail` (ds-muted "defined nowhere") with no design CSS.

set -uo pipefail

SUT="${1:-}"
[ -z "$SUT" ] && SUT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)/project-tests/e2e/design-audit.js"
[ -f "$SUT" ] || { echo "SKIP: subject not found at $SUT"; exit 0; }
command -v node >/dev/null 2>&1 || { echo "SKIP: node not installed"; exit 0; }
E2E="$(cd "$(dirname "$SUT")" && pwd)"
FX="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/fixtures"
ELK="$FX/design-audit-controlbar/elk-Task_Overview-mx11.8.json"
THEME="$FX/design-audit-css/theme-excerpt.css"
[ -f "$ELK" ] && [ -f "$THEME" ] || { echo "FAIL — golden capture missing"; exit 1; }

PASS=0; FAIL=0
ok()  { PASS=$((PASS+1)); echo "  ok   — $1"; }
bad() { FAIL=$((FAIL+1)); echo "  FAIL — $1"; [ -n "${2:-}" ] && echo "         got: $2"; }

WORK="$(mktemp -d "${TMPDIR:-/tmp}/dacorpus.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT

# $1 case name, $2 = linked | none. Prints the report rows as "verdict id | detail | blockedBy".
audit() {
  local W="$WORK/$1"
  mkdir -p "$W/tests/e2e/artifacts" "$W/design/wireframes" "$W/deployment/web"
  for f in design-audit.js scope-ensure.js settle.js otel.js; do [ -f "$E2E/$f" ] && cp "$E2E/$f" "$W/tests/e2e/"; done
  : > "$W/Fixture.mpr"
  cat > "$W/tests/e2e/project.config.js" <<'EOF'
'use strict';
const path = require('path');
const root = path.resolve(__dirname, '..', '..');
module.exports = { root, rootSource: 'fixture', mpr: path.join(root, 'Fixture.mpr'), mprName: 'Fixture.mpr',
  id: 'fixture', displayName: 'fixture', otelService: 'fixture', defaultPort: '1', mxcli: './mxcli',
  credentials: () => ({ user: 'u', pass: 'p', fallbackUser: '', fallbackPass: '' }),
  readySelectors: ['.mx-page'], signOutPattern: null, dsCss: path.join(root, 'design', 'ds.css'),
  NAV: {}, TARGETS: {}, PAGE_WIREFRAME: {}, probePage: () => null, exemplars: {}, walkthroughs: [],
  roles: {}, walkthrough: null };
EOF
  # MARKED edit of the capture: the grid references one design-system class.
  node -e 'const fs=require("fs");const d=JSON.parse(fs.readFileSync(process.argv[1],"utf8"));
    d.mdlSource=d.mdlSource.replace("Selection: Single)","Selection: Single, Class: \x27ds-muted\x27)");
    fs.writeFileSync(process.argv[2],JSON.stringify(d));' "$ELK" "$W/elk.json"
  printf '#!/bin/sh\ncat "%s"\n' "$W/elk.json" > "$W/mxcli"; chmod +x "$W/mxcli"
  cp "$THEME" "$W/deployment/web/theme.compiled.css"
  echo '<html><body><style>.wf-note{color:red}</style></body></html>' > "$W/design/wireframes/task-overview.html"
  if [ "$2" = linked ]; then
    echo '.ds-muted { color: #666; } .kt-badge { border-radius: 4px; }' > "$W/design/_ds.css"
    printf '<html><head>\n<link href="https://fonts.example/css" rel="stylesheet">\n<link rel="stylesheet" href="./_ds.css?v=2">\n</head></html>\n' \
      > "$W/design/design-system.html"
  fi
  ( cd "$W/tests/e2e" && MXCLI="$W/mxcli" node design-audit.js --static-only --page Tasks.Task_Overview >/dev/null 2>&1 )
  node -e 'const d=require(process.argv[1]);
    for (const c of d.checks) console.log(`${c.verdict} ${c.id} | ${c.detail} | ${c.blockedBy || ""}`);' \
    "$W/tests/e2e/artifacts/design-audit.json" 2>&1
}
row() { printf '%s\n' "$1" | grep -F " design-audit/$2" | head -1; }

echo "== A: the design system is the CSS design-system.html links (design/_ds.css) =="
OUT="$(audit linked linked)"
R="$(row "$OUT" corpus/defined-classes)"
case "$R" in pass*'design/_ds.css 2 classes'*) ok "corpus loaded from the linked design/_ds.css" ;; *) bad "corpus row" "$R" ;; esac
R="$(row "$OUT" rung6/never-promoted/)"
case "$R" in fail*ds-muted*) ok "never-promoted can fire: ds-muted is in _ds.css and not in the deployed theme" ;; *) bad "never-promoted row" "$R" ;; esac
R="$(row "$OUT" rung6/invented-class/)"
case "$R" in fail*) bad "ds-muted called invented although _ds.css defines it" "$R" ;; *) ok "ds-muted is not 'invented'" ;; esac

echo "== A2: no design CSS at all -> every class row is FAULT, blocked by the corpus row =="
OUT="$(audit none none)"
R="$(row "$OUT" corpus/defined-classes)"
case "$R" in fault*'design/ds.css is missing'*) ok "corpus row FAULTs naming the missing file" ;; *) bad "corpus row" "$R" ;; esac
for id in rung6/invented-class/ rung6/never-promoted/ rung6/wireframe-chrome/ rung7/unmatched-class/; do
  R="$(row "$OUT" "$id")"
  case "$R" in
    fault*'corpus did not load'*'| design-audit/corpus/defined-classes') ok "$id FAULT, blockedBy the corpus row" ;;
    *) bad "$id graded against an empty corpus" "$R" ;;
  esac
done

echo "== A: a showcase linking showcase.css before ds.css resolves to ds.css (#888 review) =="
M="$WORK/multilink/design"; mkdir -p "$M"
echo '.showcase-grid { display: grid; }' > "$M/showcase.css"; echo '.ds-muted { color: #666; }' > "$M/ds.css"
printf '<link rel="stylesheet" href="showcase.css">\n<link rel="stylesheet" href="ds.css">\n' > "$M/design-system.html"
# design-audit.js runs on load, so lift resolveDesignCss out of its text instead of requiring it.
resolve() {
  node -e 'const fs=require("fs"),path=require("path");const js=fs.readFileSync(process.argv[1],"utf8");
    const i=js.indexOf("\nfunction resolveDesignCss(");if(i<0){console.log("LIFT-FAIL");process.exit(0);}
    const j=js.indexOf("\n}\n",i);const f=new Function("fs","path",js.slice(i+1,j+2)+"\nreturn resolveDesignCss;")(fs,path);
    console.log(path.basename(f(process.argv[2],null).file));' "$SUT" "$M"
}
R="$(resolve)"; [ "$R" = ds.css ] && ok "showcase.css then ds.css -> ds.css" || bad "multi-link showcase" "$R"
rm -f "$M/ds.css"
R="$(resolve)"; [ "$R" = showcase.css ] && ok "neither documented name linked -> the first linked file" || bad "first-linked fallback" "$R"

echo ""
echo "PASS=$PASS FAIL=$FAIL"
[ "$FAIL" -eq 0 ]
