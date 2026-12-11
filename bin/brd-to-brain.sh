#!/usr/bin/env bash
# brd-to-brain.sh — turn a project's BRD use cases into the entries `mxcli brain capture --from-json`
# queues, so `mxcli report traceability` has requirements to trace. Prints the JSON array on stdout,
# one line of counts on stderr. It writes NOTHING into the brain: a person promotes what it queues.
#
#   <toolkit>/bin/brd-to-brain.sh <project-root> > docs/brain-import.json
#   mxcli brain capture --from-json docs/brain-import.json -p app/<App>.mpr     # queues, duplicates skipped
#   mxcli brain staged -p app/<App>.mpr ; mxcli brain promote <ids> -p app/<App>.mpr   # a person promotes
#   <toolkit>/bin/brd-to-brain.sh --brd F001.brd.json                                      # one file, no discovery
#
# One entry per use case: text "<title> (<BRD id> <UC id>)", slice "<brd id>-<title slug>" (lower case),
# anchors "@Module.Element". Where the anchors come from, first match wins:
#   1. the use case's own `implementedBy` list ("Module.Element", the field a hand-written BRD can carry)
#   2. its `screens` list, matched to the BRD's pages[] by name
#   3. a page or microflow name that the use case's own text (mainFlow, alternateFlows, pre/postconditions)
#      mentions as a whole word (`Request_List` also matches "request list"): the shape brd-generation.md's BRDs have, which carry no explicit link
# The element's module is its own `module`, else the BRD's single `modules[]` entry; with neither the
# name is skipped (an unqualified anchor never resolves). A use case with no anchor is emitted WITHOUT
# anchors and reads "not traceable" in the report: that is the honest answer, not a defect to paper over.
# Whether an anchor RESOLVES is mxcli's job (the report), not this script's: nothing here reads the model.
#
# Reads BRDs through bin/lib/discover-brds.sh (CLAUDE.md "Writing in this toolkit"). Python 3 stdlib.
# Producer of its input: Stage 2 (brd-generation.md) or a hand-written BRD. Consumer: the traceability
# report at module close / Stage 4 / pre-release (skills/mxcli-reports.md).
# Exit 0 · 2 usage / no BRDs.
# Golden input: tests/wave2/fixtures/mxcli-reports-0.35.0/handwritten-F001.brd.json (hand-written, five use
# cases) and examples/brd/F101-purchase-requests.brd.json (the brd-generation.md shape).
set -uo pipefail
# libs resolve from this script's real location (symlinks followed), so a link from anywhere works
_s="${BASH_SOURCE[0]}"; while [ -L "$_s" ]; do _t="$(readlink "$_s")"; case "$_t" in /*) _s="$_t" ;; *) _s="$(dirname "$_s")/$_t" ;; esac; done
_h="$(cd "$(dirname "$_s")" && pwd)"
. "$_h/lib/discover-brds.sh"
if ! type resolve_py >/dev/null 2>&1; then . "$_h/lib/portable.sh"; fi
PY="$(resolve_py)" || { echo "brd-to-brain: Python 3 is required" >&2; exit 2; }
case "${1:-}" in
  --brd) files="${2:-}"; [ -f "$files" ] || { echo "brd-to-brain: no such file: ${2:-}" >&2; exit 2; } ;;
  ""|-h|--help) sed -n '2,8p' "$0" >&2; exit 2 ;;
  *) files="$(discover_brds "$1")"
     [ -n "$files" ] || { echo "brd-to-brain: no *.brd.json under $1 (analysis/*/knowledge-base/brd/)" >&2; exit 2; } ;;
esac
printf '%s\n' "$files" | "$PY" -I -c '
import json, re, sys
out = []; withanc = 0
def slug(s): return re.sub(r"[^a-z0-9]+", "-", s.lower()).strip("-")[:40]
for path in sys.stdin.read().split("\n"):
    if not path.strip(): continue
    try: brd = json.load(open(path))
    except (OSError, ValueError): sys.stderr.write("brd-to-brain: unreadable %s, skipped\n" % path); continue
    if not isinstance(brd, dict): continue
    mods = brd.get("modules") if isinstance(brd.get("modules"), list) else []
    only = mods[0] if len(mods) == 1 and isinstance(mods[0], str) else ""
    els = {}                                     # name -> "Module.Name"
    for key in ("pages", "microflows"):
        for e in brd.get(key) or []:
            if isinstance(e, dict) and isinstance(e.get("name"), str):
                m = e.get("module") if isinstance(e.get("module"), str) else only
                if m: els[e["name"]] = m + "." + e["name"]
    bid = str(brd.get("id") or re.sub(r"\..*", "", path.rsplit("/", 1)[-1]))
    sl = (bid.lower() + "-" + slug(str(brd.get("title") or ""))).strip("-")
    for uc in brd.get("useCases") or []:
        if not isinstance(uc, dict) or not uc.get("title"): continue
        anchors = []
        def add(a):
            a = a.lstrip("@")
            if "." in a and "@" + a not in anchors: anchors.append("@" + a)
        for a in uc.get("implementedBy") or []:
            if isinstance(a, str): add(a)
        if not anchors:
            for s in uc.get("screens") or []:
                if isinstance(s, str) and s in els: add(els[s])
        if not anchors:
            text = " ".join(str(x) for k in ("mainFlow", "alternateFlows", "preconditions", "postconditions")
                            for x in (uc.get(k) or []) if isinstance(x, str))
            for name, q in els.items():
                spaced = name.replace("_", " ")
                if re.search(r"(?<![A-Za-z0-9_])" + re.escape(name) + r"(?![A-Za-z0-9_])", text) or \
                   (spaced != name and re.search(r"(?<![A-Za-z0-9])" + re.escape(spaced) + r"(?![A-Za-z0-9])", text, re.I)): add(q)
        e = {"text": "%s (%s %s)" % (uc["title"], bid, uc.get("id", "?")), "slice": sl}
        if anchors: e["anchors"] = anchors; withanc += 1
        out.append(e)
json.dump(out, sys.stdout, indent=2); sys.stdout.write("\n")
sys.stderr.write("brd-to-brain: %d use case(s), %d with anchors, %d without (they read not traceable)\n" % (len(out), withanc, len(out) - withanc))
'
