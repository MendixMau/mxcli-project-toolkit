**From:** ChristmasGift2
**Date:** 2026-12-19
**Kind:** fix
**Field evidence:** installed toolkit scripts in ChristmasGift2/bin that differ from the shipped copy — a local patch here is a fix that never traveled (how graph-sweep's stat bug got patched twice)
**Proposed target:** see per-item notes below

---

- bin/app-restart.sh — STALE: identical to shipped 1cfda5be (2026-11-23); fix: bin/sync-project.sh <project-root> --only-bin app-restart.sh --upgrade-bin app-restart.sh

- bin/check-design-portability.sh — STALE: identical to shipped 3e606c35 (2026-11-10); fix: bin/sync-project.sh <project-root> --only-bin check-design-portability.sh --upgrade-bin check-design-portability.sh

- bin/check-page-shell.sh — STALE: identical to shipped ea416f4f (2026-12-10); fix: bin/sync-project.sh <project-root> --only-bin check-page-shell.sh --upgrade-bin check-page-shell.sh

- bin/coverage-preflight.sh — STALE: identical to shipped e3aac18b (2026-11-06); fix: bin/sync-project.sh <project-root> --only-bin coverage-preflight.sh --upgrade-bin coverage-preflight.sh

- bin/install-project-hooks.sh — STALE: identical to shipped 3e606c35 (2026-11-10); fix: bin/sync-project.sh <project-root> --only-bin install-project-hooks.sh --upgrade-bin install-project-hooks.sh

- bin/look-ledger.sh — STALE: identical to shipped ea416f4f (2026-12-10); fix: bin/sync-project.sh <project-root> --only-bin look-ledger.sh --upgrade-bin look-ledger.sh

- bin/verify-module.sh — STALE: identical to shipped 3f788edd (2026-12-11); fix: bin/sync-project.sh <project-root> --only-bin verify-module.sh --upgrade-bin verify-module.sh

## bin/assemble-prototype.js differs from shipped project-bin/assemble-prototype.js — LOCAL-FIX

Not byte-identical to any shipped version in toolkit history — a real local fix. Closest historical base: 57270e34 (2026-09-15), 539 diff line(s) from this project's copy. Diff (shipped -> project), truncated at 120 lines:

```diff
--- shipped/project-bin/assemble-prototype.js
+++ project/bin/assemble-prototype.js
@@ -69,15 +69,6 @@
 const files = fs.readdirSync(wfDir).filter(f => /\.html$/i.test(f)).sort((a, b) => (a < b ? -1 : a > b ? 1 : 0));
 if (!files.length) fail('no *.html wireframes in ' + wfDir + ' - nothing to assemble');
 
-// HTML comments are not markup, so they leave the wireframe before any regex reads it (#918): a
-// head comment saying "the <style> below is layout" started the <style> match INSIDE the comment,
-// its words became the first rule's selector, and the browser dropped that rule - a sign-in card
-// rendered pinned top-left in the prototype while its wireframe was centred, every instrument
-// green. Leftmost match wins, so a comment that mentions <style>/<script> is removed whole, while
-// a real <script>/<style> block is kept verbatim (a "<!--" inside JS or CSS is not an HTML comment).
-// page-fidelity.js strips comments before reading a wireframe for the same reason.
-const noComments = h => h.replace(/(<(script|style)\b[^>]*>[\s\S]*?<\/\2\s*>)|<!--[\s\S]*?-->/gi,
-  (all, block) => block || '');
 const kebab = name => name.replace(/\.html$/i, '')
   .replace(/([a-z0-9])([A-Z])/g, '$1-$2')
   .replace(/([A-Z]+)([A-Z][a-z])/g, '$1-$2')
@@ -89,7 +80,7 @@
 
 const screens = [];
 for (const f of files) {
-  const html = noComments(fs.readFileSync(path.join(wfDir, f), 'utf8'));
+  const html = fs.readFileSync(path.join(wfDir, f), 'utf8');
   const bodyTag = (html.match(/<body\b[^>]*>/i) || [''])[0];
   const htmlTag = (html.match(/<html\b[^>]*>/i) || [''])[0];
   let body;
@@ -144,8 +135,7 @@
 // screen's element in the document - the button opened screen 1's hidden modal on every other
 // screen, with no console error. Ids are unique per HTML *file*, never per assembled *document*,
 // so id="X" here becomes id="<route>--X", along with every same-screen reference: href="#X",
-// for=, aria-controls/aria-labelledby/aria-describedby=, data-bind= naming a row id, url(#X) in attributes
-// and style= (#915), "#X" inside this screen's own <style>,
+// for=, aria-controls/aria-labelledby/aria-describedby=, data-bind= naming a row id, "#X" inside this screen's own <style>,
 // and getElementById('X') / querySelector[All]('#X') string literals inside its <script>.
 // href="#/route" navigation (a different namespace: routes, not element ids) is left alone.
 const reEsc = v => v.replace(/[.*+?^${}()|[\]\\]/g, '\\$&');
@@ -162,12 +152,6 @@
   // resolves it against the <tr id=>); a data-bind that names a row by label is not an id and
   // is left alone, so the checker's label match keeps working.
   body = body.replace(/\bdata-bind\s*=\s*(["'])([^"']+)\1/gi, (all, q, v) => ids.has(v) ? 'data-bind=' + q + ns(v) + q : all);
-  // url(#X) in presentation attributes and inline style= (marker-end, fill, stroke, clip-path, mask,
-  // filter): an SVG arrowhead or gradient pointed at an id that no longer existed and vanished from
-  // the prototype, exit 0 (#915). <style> blocks are skipped here: scopeCssIds rewrites every #X in
-  // them, url(#X) included, and a second pass would namespace twice. <script> is left to the pass below.
-  body = body.replace(/(<(style|script)\b[\s\S]*?<\/\2\s*>)|url\(\s*(["']?)#([^"')\s]+)\3\s*\)/gi,
-    (all, block, tag, q, v) => block ? block : ids.has(v) ? 'url(' + q + '#' + ns(v) + q + ')' : all);
   return body.replace(/<script\b([^>]*)>([\s\S]*?)<\/script\s*>/gi, (all, attrs, code) => {
     code = code.replace(/\bgetElementById\s*\(\s*(["'])([^"']+)\1\s*\)/g,
       (m2, q, v) => ids.has(v) ? 'getElementById(' + q + ns(v) + q + ')' : m2);
```

## bin/process-map.js differs from shipped project-bin/process-map.js — LOCAL-FIX

Not byte-identical to any shipped version in toolkit history — a real local fix. Closest historical base: 77ba324f (2026-10-16), 1228 diff line(s) from this project's copy. Diff (shipped -> project), truncated at 120 lines:

```diff
--- shipped/project-bin/process-map.js
+++ project/bin/process-map.js
@@ -363,14 +363,9 @@
 function addItem(it) { if (itemById[it.id]) return; ITEMS.push(it); itemById[it.id] = it; }
 // What the BRD says about one question: its state and the answer, the consent and the options.
 // state: answered | consented (assumed, owner agreed) | assumed (waiting for confirmation) | open.
-// Settled words: the answered subset of bin/brd-report.sh's RESOLVED_STATES (keep the two in step),
-// read from the status's first word as brd-report.sh does. skills/brd-generation.md's own example
-// writes "Resolved"; reading only ANSWERED pinned such questions as phantom open ones (#942).
-const SETTLED = ['ANSWERED', 'RESOLVED', 'CLOSED', 'DONE', 'CONFIRMED'];
 function qFacts(q) {
   const st = clean(q.status).toUpperCase();
-  const w0 = st.split(/[\s.,:;\u2014-]/)[0];
-  const state = SETTLED.includes(w0) ? 'answered' : st === 'ASSUMED' ? (clean(q.consentBy) ? 'consented' : 'assumed') : 'open';
+  const state = st === 'ANSWERED' ? 'answered' : st === 'ASSUMED' ? (clean(q.consentBy) ? 'consented' : 'assumed') : 'open';
   const opts = Array.isArray(q.options) ? q.options.map(clean).filter(Boolean) : [];
   return { state, status: st, answer: clean(q.answer), answeredBy: clean(q.answeredBy), answeredAt: clean(q.answeredAt),
     consentBy: clean(q.consentBy), consentAt: clean(q.consentAt), options: opts, recommendation: clean(q.recommendation) };
```

7 stale (one line each) · 2 local fix(es) (diffs above)
