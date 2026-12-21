#!/usr/bin/env bash
# test-exec-first-run-order.sh - the first-exec refusals print the whole order (#996 D12).
#
# On a model nobody had verified, exec.sh refused (uncommitted model), then --commit-first
# refused (the commit hook wants a verification stamp), and no message said that
# ./bin/verify-model.sh comes first. Both refusals now print the order:
#   1. ./bin/verify-model.sh    2. ./bin/exec.sh --commit-first <script>
# Run end to end on a stub project (stub mxcli, no mxbuild), both layouts (single-tree and
# .mpr under app/, resolved by _common.sh). The refusing hook is a plain pre-commit stub.
#
# usage: bash tests/wave2/test-exec-first-run-order.sh [path-to-exec.sh]
set -uo pipefail
TOOLKIT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
SUBJECT="${1:-$TOOLKIT/project-bin/exec.sh}"
case "$SUBJECT" in /*) ;; *) SUBJECT="$PWD/$SUBJECT" ;; esac
WORK="$(cd "$(mktemp -d "${TMPDIR:-/tmp}/firstrun.XXXXXX")" && pwd -P)" || exit 2
trap 'rm -rf "$WORK"' EXIT
PASS=0; FAIL=0
ok()  { PASS=$((PASS+1)); echo "  ok   - $1"; }
bad() { FAIL=$((FAIL+1)); echo "  FAIL - $1${2:+: $2}"; }

mkproj() {  # $1 = name, $2 = app subdir ("" or "app")
  local P="$WORK/$1" A="$WORK/$1${2:+/$2}"
  mkdir -p "$P/bin" "$A/mprcontents" "$P/mdlsource"
  printf 'not a real model\n' > "$A/Fixture.mpr"; printf 'bson\n' > "$A/mprcontents/a.mxunit"
  printf 'CREATE MODULE "Nope";\n' > "$P/mdlsource/test.mdl"
  cp "$TOOLKIT/project-bin/_common.sh" "$TOOLKIT/project-bin/restore-mpr.sh" "$P/bin/"
  cp "$SUBJECT" "$P/bin/exec.sh"
  printf '#!/usr/bin/env bash\necho "Snapshot saved: none"\n' > "$P/bin/snapshot-mpr.sh"
  printf '#!/usr/bin/env bash\nexit 0\n' > "$P/mxcli"
  chmod +x "$P/bin/"*.sh "$P/mxcli"
  ( cd "$P" && git init -q . && printf '.mpr-snapshots/\ndocs/\n.claude/\n' > .gitignore && git add -A \
    && git -c user.email=t@t -c user.name=t commit -qm fixture ) >/dev/null 2>&1
  printf 'bson changed\n' > "$A/mprcontents/a.mxunit"
  echo "$P"
}
run() {  # $1 = project, rest = exec.sh args
  local P="$1"; shift
  ( cd "$P" && MXBUILD_PATH="$WORK/no-mxbuild" SP_RESTART=0 MXTK_NO_INSTALL=1 MXTK_NO_SCORE=1 TMPDIR="$WORK" \
      ./bin/exec.sh "$@" ) >"$WORK/out" 2>&1
  RC=$?
}
in_order() {  # the two numbered steps appear, verify-model first
  local a b
  a="$(grep -n '1\. ./bin/verify-model.sh' "$WORK/out" | head -1 | cut -d: -f1)"
  b="$(grep -n '2\. ./bin/exec.sh --commit-first mdlsource/test.mdl' "$WORK/out" | head -1 | cut -d: -f1)"
  [ -n "$a" ] && [ -n "$b" ] && [ "$a" -lt "$b" ]
}

for layout in "" app; do
  tag="${layout:-single}"
  echo "== layout: $tag"
  P="$(mkproj "L$tag" "$layout")"
  run "$P" mdlsource/test.mdl
  [ "$RC" = 1 ] && ok "$tag: uncommitted model refused (exit 1)" || bad "$tag: uncommitted refusal exit" "$RC"
  in_order && ok "$tag: uncommitted refusal prints verify-model THEN --commit-first" || bad "$tag: order missing in uncommitted refusal" "$(cat "$WORK/out")"
  printf '#!/bin/sh\necho "model-stamp: no verification stamp" >&2\nexit 1\n' > "$P/.git/hooks/pre-commit"; chmod +x "$P/.git/hooks/pre-commit"
  run "$P" --commit-first mdlsource/test.mdl
  grep -q 'git commit was refused' "$WORK/out" && ok "$tag: --commit-first refusal reached (hook stub)" || bad "$tag: commit-first refusal not reached" "$(cat "$WORK/out")"
  in_order && ok "$tag: --commit-first refusal prints verify-model THEN --commit-first" || bad "$tag: order missing in --commit-first refusal" "$(cat "$WORK/out")"
done
echo "passed=$PASS failed=$FAIL"
[ "$FAIL" -eq 0 ]
