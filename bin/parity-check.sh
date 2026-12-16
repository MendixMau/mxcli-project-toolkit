#!/usr/bin/env bash
# parity-check.sh — keep a fork of this toolkit (the HAM / Mendix CLI kit) structurally the same as upstream.
#
#   bin/parity-check.sh <upstream-dir> <fork-dir> [--manifest FILE] [--seed]
#
# THE RULE (owner, 2026-12-16): the two kits keep one structure. A file the fork keeps lives at upstream's
# path; every difference is DECLARED, one row each, in the fork's PARITY.tsv (default <fork-dir>/PARITY.tsv):
#
#     <path or glob> <TAB> cut|pending|fork-only <TAB> <reason>
#
#   cut        an upstream path the fork does not carry, by decision (`bug-logs/**` for a whole folder)
#   pending    an upstream path the fork has not ported YET (added upstream after the fork, or not decided):
#              declared, so it does not fail, but counted as the port backlog on every run
#   fork-only  a fork path upstream does not have (`skills/mendixcli-*.md`)
#   A moved file is one row of each. A reason of `UNREVIEWED` (what --seed writes) is allowed but counted.
#   Globs: `*` stays within one path segment, `**` crosses folders, a trailing `/**` means "everything under".
#
# WHAT IT REPORTS, compared on tracked files (`git ls-files`, or a walk when the dir is not a git checkout):
#   MISSING      upstream path absent in the fork with no `cut` row          → FAIL
#   EXTRA        fork path absent upstream with no `fork-only` row           → FAIL
#   CONTRADICTS  a `cut` row matches a path the fork still has, or a
#                `fork-only` row matches a path upstream has                  → FAIL
#   STALE        a row that matches nothing (upstream deleted the file, or a typo)  → WARN
#   PENDING      upstream paths covered only by `pending` rows: the port backlog → counted
#   UNREVIEWED   rows whose reason is still UNREVIEWED                        → WARN, counted
# It compares PATHS only: content inside a shared file is expected to differ in a fork.
#
# WHERE IT RUNS. In the fork's CI, against a checkout of upstream at the commit PARITY.tsv pins on a
# `# upstream: <sha>` line (printed back here). Upstream is public, the fork may be private, so upstream's own
# CI cannot see the fork. The pin keeps a fork PR from failing because upstream added a file that day: moving
# the pin is a deliberate sync, and that PR declares what upstream added (usually as `pending`). --seed prints PARITY.tsv rows for every current
# difference (whole folders collapsed to one `dir/**` row) with reason UNREVIEWED — the starting point,
# never the answer.
#
# Exit: 0 no FAIL · 1 at least one FAIL · 2 could not run (bad dirs, bad manifest, no Python 3).
# Python 3 stdlib (bin/lib/portable.sh). Field run: upstream master against the HAM kit, 2026-12-16 (PR body).
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck disable=SC1091
. "$HERE/lib/portable.sh"

usage() { sed -n '4p' "$0" | sed 's/^# \{0,1\}//' >&2; exit 2; }
UP=""; FK=""; MAN=""; SEED=0
while [ $# -gt 0 ]; do
  case "$1" in
    --manifest) MAN="${2:-}"; shift ;;
    --seed) SEED=1 ;;
    -h|--help) usage ;;
    -*) echo "parity-check: unknown option $1" >&2; usage ;;
    *) if [ -z "$UP" ]; then UP="$1"; elif [ -z "$FK" ]; then FK="$1"; else usage; fi ;;
  esac
  shift
done
[ -n "$UP" ] && [ -n "$FK" ] && [ -d "$UP" ] && [ -d "$FK" ] || usage
UP="$(cd "$UP" && pwd)"; FK="$(cd "$FK" && pwd)"
[ -n "$MAN" ] || MAN="$FK/PARITY.tsv"
require_py

TMPD="$(mktemp -d "${TMPDIR:-/tmp}/parity.XXXXXX")" || exit 2
trap 'rm -rf "$TMPD"' EXIT
list() {   # tracked files, relative, one per line; a walk when the dir is not a checkout's TOP level
  # (a plain folder inside some other repo would list 0 tracked files and PASS — review of #963);
  # core.quotePath=false so a non-ASCII path reads the same as in the walk
  if [ -z "$(git -C "$1" rev-parse --show-prefix 2>/dev/null || echo x)" ]; then git -C "$1" -c core.quotePath=false ls-files
  else (cd "$1" && find . -type f ! -path './.git/*' | sed 's|^\./||'); fi | LC_ALL=C sort -u
}
list "$UP" > "$TMPD/up.txt"; list "$FK" > "$TMPD/fk.txt"
[ -s "$TMPD/up.txt" ] || { echo "parity-check: FAULT — no files listed under $UP; cannot compare, which is not a pass" >&2; exit 2; }
# MANREL from the POSIX path, before native_path: on Git Bash MAN becomes C:/… while FK stays /c/… (review of #963)
MANREL="${MAN#"$FK"/}"

UPL="$(native_path "$TMPD/up.txt")" FKL="$(native_path "$TMPD/fk.txt")" MAN="$(native_path "$MAN")" \
MANREL="$MANREL" SEED="$SEED" "$PY" - <<'PY'
import os, re, sys
def _fault(t, v, tb):   # a traceback (a non-UTF-8 manifest, say) is "could not run", never a FAIL
    sys.stderr.write("parity-check: FAULT — %s: %s\n" % (t.__name__, v)); sys.exit(2)
sys.excepthook = _fault
up = set(l.rstrip("\r\n") for l in open(os.environ["UPL"], encoding="utf-8") if l.strip())
fk = set(l.rstrip("\r\n") for l in open(os.environ["FKL"], encoding="utf-8") if l.strip())
manrel = os.environ["MANREL"]
fk.discard(manrel)   # the manifest itself is the fork's declaration, not a structural difference
missing_all = sorted(up - fk); extra_all = sorted(fk - up)

def rx(glob):
    g = glob
    out, i = "", 0
    while i < len(g):
        if g.startswith("/**", i) and i + 3 == len(g): out += "(/.*)?"; i += 3; continue
        if g.startswith("**/", i): out += "(.*/)?"; i += 3; continue
        if g.startswith("**", i): out += ".*"; i += 2; continue
        c = g[i]
        out += "[^/]*" if c == "*" else "[^/]" if c == "?" else re.escape(c)
        i += 1
    return re.compile("^" + out + "$")

if os.environ["SEED"] == "1":
    # collapse to the top-most folder whose every upstream file is missing in the fork (and vice versa)
    def collapse(paths, universe, other):
        rows, done = [], set()
        for p in paths:
            if p in done: continue
            parts = p.split("/"); best = None
            for k in range(1, len(parts)):
                d = "/".join(parts[:k]) + "/"
                # the whole folder only when every file on THIS side is in the set and the OTHER side has
                # nothing there — a folder both sides partly have would seed `d/**` as cut AND fork-only
                if all(q in paths_set for q in universe if q.startswith(d)) and not any(q.startswith(d) for q in other):
                    best = d; break
            if best:
                rows.append(best + "**"); done.update(q for q in paths if q.startswith(best))
            else:
                rows.append(p); done.add(p)
        return sorted(set(rows))
    paths_set = set(missing_all)
    cut = collapse(missing_all, up, fk)
    paths_set = set(extra_all)
    only = collapse(extra_all, fk, up)
    print("# PARITY.tsv — every structural difference between this fork and upstream (bin/parity-check.sh)")
    print("# <path or glob>\t<cut|pending|fork-only>\t<reason>   — replace UNREVIEWED with the real reason; a file not ported YET is `pending`")
    for r in cut: print("%s\tcut\tUNREVIEWED" % r)
    for r in only: print("%s\tfork-only\tUNREVIEWED" % r)
    sys.exit(0)

rows = []
man = os.environ["MAN"]
if not os.path.isfile(man):
    print("parity-check: FAULT — no manifest at %s; start one with --seed" % manrel); sys.exit(2)
for n, ln in enumerate(open(man, encoding="utf-8"), 1):
    ln = ln.rstrip("\r\n")
    if not ln.strip() or ln.lstrip().startswith("#"): continue
    f = ln.split("\t")
    if len(f) < 3 or f[1] not in ("cut", "pending", "fork-only") or not f[0].strip() or not f[2].strip():
        print("parity-check: FAULT — %s:%d is not `<glob>\\t<cut|pending|fork-only>\\t<reason>`: %s" % (manrel, n, ln[:80])); sys.exit(2)
    rows.append(dict(n=n, glob=f[0].strip(), kind=f[1], reason=f[2].strip(), rx=rx(f[0].strip()), hits=0))

fails, warns = [], []
def covered(p, kind):
    hit = False
    for r in rows:
        if r["kind"] == kind and r["rx"].match(p): r["hits"] += 1; hit = True
    return hit
pend = [p for p in missing_all if not any(r["kind"] == "cut" and r["rx"].match(p) for r in rows) and covered(p, "pending")]
missing = [p for p in missing_all if p not in set(pend) and not covered(p, "cut")]
extra = [p for p in extra_all if not covered(p, "fork-only")]
contra = []
for r in rows:
    pool = fk if r["kind"] in ("cut", "pending") else up
    bad = sorted(p for p in pool if r["rx"].match(p))
    if bad: contra.append((r, bad))
stale = [r for r in rows if r["hits"] == 0 and not any(c[0] is r for c in contra)]
unrev = [r for r in rows if r["reason"].upper().startswith("UNREVIEWED")]

shared = len(up & fk)
pin = next((l.split(":", 1)[1].strip() for l in open(man, encoding="utf-8") if re.match(r"^#\s*upstream\s*:", l)), "")
print("parity-check: upstream pin %s" % (pin or "none (add a `# upstream: <sha>` line to PARITY.tsv)"))
print("parity-check: upstream %d files · fork %d · shared paths %d · declared: %d cut, %d pending, %d fork-only rows (%s)"
      % (len(up), len(fk), shared, sum(r["kind"] == "cut" for r in rows), sum(r["kind"] == "pending" for r in rows),
         sum(r["kind"] == "fork-only" for r in rows), manrel))
for p in missing[:40]: print("  FAIL MISSING      %s — upstream has it, the fork does not, no `cut` row" % p)
if len(missing) > 40: print("  FAIL MISSING      … %d more" % (len(missing) - 40))
for p in extra[:40]: print("  FAIL EXTRA        %s — fork-only path with no `fork-only` row (or move it to upstream's path)" % p)
if len(extra) > 40: print("  FAIL EXTRA        … %d more" % (len(extra) - 40))
for r, bad in contra:
    print("  FAIL CONTRADICTS  %s:%d `%s` (%s) matches %d path(s) the %s has: %s"
          % (manrel, r["n"], r["glob"], r["kind"], len(bad), "fork" if r["kind"] in ("cut", "pending") else "upstream", ", ".join(bad[:3])))
for r in stale: print("  WARN STALE        %s:%d `%s` (%s) matches nothing — remove it" % (manrel, r["n"], r["glob"], r["kind"]))
if pend: print("  PENDING           %d upstream file(s) not ported yet (port backlog; first: %s)" % (len(pend), ", ".join(pend[:5])))
if unrev: print("  WARN UNREVIEWED   %d of %d rows still have no reason (first: %s)" % (len(unrev), len(rows), ", ".join(r["glob"] for r in unrev[:5])))
nf = len(missing) + len(extra) + len(contra)
print("parity-check: %s — %d undeclared difference(s), %d contradiction(s), %d pending port(s), %d stale row(s), %d unreviewed row(s)"
      % ("FAIL" if nf else "PASS", len(missing) + len(extra), len(contra), len(pend), len(stale), len(unrev)))
sys.exit(1 if nf else 0)
PY
