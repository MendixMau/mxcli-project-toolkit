#!/usr/bin/env bash
# upstream-watch.sh — weekly: has upstream mxcli shipped something we are waiting for?
#
# WHY. #727 waited on mxcli `--reuse-build`; it shipped in v0.33.1 and nobody noticed, because
# the only detector was a human re-reading release notes. This reads the upstream releases and
# each awaited item in docs/upstream-watch.tsv, and keeps ONE tracking issue up to date.
#
#   bin/upstream-watch.sh [--capture] [--dry-run] [--watch FILE] [--repo OWNER/REPO] [--upstream OWNER/REPO]
#
# Checks per watch row: upstream issue/PR closed (or merged), and/or the probe string appears in
# a release's notes. Writes (create or PATCH the tracking issue) only when the latest release or
# the set of actionable rows differs from the marker in the tracking issue's last body — that body
# is the only state; CI commits nothing. --dry-run prints the body instead of writing.
# --capture touches only upstream (no read or write on our repo): prints the raw releases JSON and
# each watch row's issue JSON between BEGIN/END markers, to harvest golden fixtures from CI logs.
# Exit 0 ok (written or not); 2 = could not read releases, could not list/look up the tracking issue,
# or more than half the upstream items unreadable: nothing is written. One unreadable item keeps its
# previous state (carried from the marker). A tracking issue a maintainer CLOSED is reopened only when
# a row NEW to the actionable set appears, never for a release or a dropped row.
#
# PRODUCER/CONSUMER (CLAUDE.md "Shipping an instrument", rule 5): the consumer of
# docs/upstream-watch.tsv is this script; the mandatory producer is the maintainer, who adds a row
# when filing or waiting on an upstream item (see the header of that file). Run by
# .github/workflows/mxcli-upstream-watch.yml with GH_TOKEN; MXTK_GH overrides the `gh` binary
# (the fixture points it at a stub that serves captured JSON).

set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$HERE/.." && pwd)"
. "$HERE/lib/portable.sh"
require_py

GH="${MXTK_GH:-gh}"
WATCH="$ROOT/docs/upstream-watch.tsv"
REPO="${GITHUB_REPOSITORY:-MendixMau/mxcli-project-toolkit}"
UP="mendixlabs/mxcli"
DRY=0
CAPTURE=0
TITLE="mxcli upstream watch: awaited items and new releases"
LABEL="upstream-watch"

while [ "$#" -gt 0 ]; do
  case "$1" in
    --dry-run) DRY=1 ;;
    --capture) CAPTURE=1 ;;
    --watch) WATCH="${2:-}"; shift ;;
    --repo) REPO="${2:-}"; shift ;;
    --upstream) UP="${2:-}"; shift ;;
    *) echo "usage: upstream-watch.sh [--dry-run] [--watch FILE] [--repo O/R] [--upstream O/R]" >&2; exit 2 ;;
  esac
  shift
done
[ -f "$WATCH" ] || { echo "ERROR: watch list not found: $WATCH" >&2; exit 2; }

ENGINE=("$PY" -I "$HERE/lib/upstream-watch.py")
W="$(mktemp -d)"; trap 'rm -rf "$W"' EXIT
mkdir -p "$W/issues"

if ! "$GH" api "repos/$UP/releases?per_page=30" > "$W/releases.json" 2> "$W/err"; then
  echo "ERROR: could not read releases of $UP: $(head -c 300 "$W/err")" >&2; exit 2
fi

if [ "$CAPTURE" = 1 ]; then
  echo "=== BEGIN releases?per_page=30 ==="; "$GH" api "repos/$UP/releases?per_page=30"; echo; echo "=== END releases?per_page=30 ==="
  while IFS= read -r n; do
    [ -n "$n" ] || continue
    echo "=== BEGIN issues/$n ==="; "$GH" api "repos/$UP/issues/$n" || echo "(unreadable)"; echo; echo "=== END issues/$n ==="
  done < <("${ENGINE[@]}" numbers --watch "$WATCH")
  exit 0
fi

TOTAL=0; FAILED=0
while IFS= read -r n; do
  [ -n "$n" ] || continue
  TOTAL=$((TOTAL+1))
  if "$GH" api "repos/$UP/issues/$n" > "$W/issues/$n.json.tmp" 2>/dev/null; then
    mv "$W/issues/$n.json.tmp" "$W/issues/$n.json"
  else
    rm -f "$W/issues/$n.json.tmp"; FAILED=$((FAILED+1))
    echo "NOTE: could not read $UP#$n; its previous state is carried, not counted as a change" >&2
  fi
done < <("${ENGINE[@]}" numbers --watch "$WATCH")
if [ $((FAILED * 2)) -gt "$TOTAL" ]; then
  echo "ERROR: could not read $FAILED of $TOTAL upstream items (more than half); writing nothing" >&2; exit 2
fi

: > "$W/prev-body"
# Never guess "no tracking issue": a failed listing or lookup would open a duplicate, or PATCH issues/.
if ! "$GH" api "repos/$REPO/issues?state=all&labels=$LABEL&per_page=100" > "$W/tracker.json" 2>/dev/null; then
  echo "ERROR: could not list tracking issues in $REPO; writing nothing" >&2; exit 2
fi
TRACK="$("${ENGINE[@]}" tracker --issues "$W/tracker.json" --title "$TITLE" --out-body "$W/prev-body")" || {
  echo "ERROR: could not read the tracking-issue list; writing nothing" >&2; exit 2; }
[ -n "$TRACK" ] || { echo "ERROR: empty tracking-issue lookup; writing nothing" >&2; exit 2; }
TSTATE="${TRACK#* }"; [ "$TRACK" = "none" ] && TSTATE=none

VERDICT="$("${ENGINE[@]}" decide --releases "$W/releases.json" --watch "$WATCH" --issues-dir "$W/issues" \
  --prev-body "$W/prev-body" --out-body "$W/body" --upstream "$UP" --tracker-state "$TSTATE")" || exit 2

if [ "$VERDICT" = "UNCHANGED" ]; then
  echo "upstream-watch: nothing changed since the last run; no write."
  exit 0
fi
if [ "$DRY" = 1 ]; then
  echo "upstream-watch: CHANGED (dry run, tracking issue: $TRACK). Body follows."
  cat "$W/body"
  exit 0
fi

NUM="${TRACK%% *}"
if [ "$NUM" = "none" ]; then
  "$GH" api "repos/$REPO/labels" -f name="$LABEL" -f color=5319e7 >/dev/null 2>&1 || true  # exists already is fine
  "$GH" api "repos/$REPO/issues" -f title="$TITLE" -f "labels[]=$LABEL" -F body=@"$W/body" --jq '"upstream-watch: opened #\(.number)"'
else
  case "$NUM" in ''|*[!0-9]*) echo "ERROR: bad tracking issue number '$NUM'; writing nothing" >&2; exit 2 ;; esac
  "$GH" api -X PATCH "repos/$REPO/issues/$NUM" -F body=@"$W/body" -f state=open --jq '"upstream-watch: updated #\(.number)"'
fi
