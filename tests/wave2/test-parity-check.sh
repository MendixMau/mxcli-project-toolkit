#!/usr/bin/env bash
# Fixture for bin/parity-check.sh: a fork keeps upstream's structure, every difference declared in PARITY.tsv.
# usage: tests/wave2/test-parity-check.sh bin/parity-check.sh   (run-all.sh resolves the subject from this line)
#
#   tests/wave2/test-parity-check.sh /path/to/bin/parity-check.sh
#
# Synthetic trees (not git checkouts, so the walk path is exercised). The field run — upstream master against
# a fork — is cited in the PR, not repeated here (the fork is private). Positive control: on master the
# script does not exist.
set -uo pipefail
PC="${1:?usage: test-parity-check.sh /path/to/parity-check.sh}"
PC="$(cd "$(dirname "$PC")" && pwd)/$(basename "$PC")"
WORK="$(mktemp -d /tmp/parity.XXXXXX)"; trap 'rm -rf "$WORK"' EXIT
PASS=0; FAIL=0
ok()  { PASS=$((PASS+1)); printf '  ok   %s\n' "$1"; }
bad() { FAIL=$((FAIL+1)); printf '  FAIL %s\n' "$1"; }
U="$WORK/up"; F="$WORK/fork"
mkdir -p "$U/bin/lib" "$U/skills" "$U/bug-logs/old" "$F/bin/lib" "$F/skills" "$F/forkdir"
for p in bin/a.sh bin/lib/x.sh skills/s1.md skills/s2.md bug-logs/b.md bug-logs/old/c.md README.md; do printf 'x\n' > "$U/$p"; done
for p in bin/a.sh bin/lib/x.sh skills/s1.md skills/forkonly-loop.md forkdir/notes.md README.md; do printf 'y\n' > "$F/$p"; done
man() { printf '# upstream: abc1234\n%s' "$1" > "$F/PARITY.tsv"; }
GOOD="$(printf 'bug-logs/**\tcut\tremoved whole\nskills/s2.md\tpending\tadded upstream after the fork\nskills/forkonly-*.md\tfork-only\tfork route\nforkdir/**\tfork-only\tfork notes\n')"

echo "== T1: every difference declared — PASS, pending counted, pin shown =="
man "$GOOD"; OUT="$("$PC" "$U" "$F")"; RC=$?
[ "$RC" -eq 0 ] && ok "exit 0" || bad "exit $RC: $OUT"
case "$OUT" in *"PASS — 0 undeclared"*"1 pending port(s)"*) ok "PASS with 1 pending" ;; *) bad "$OUT" ;; esac
case "$OUT" in *"upstream pin abc1234"*) ok "pin printed" ;; *) bad "pin missing" ;; esac
case "$OUT" in *"PARITY.tsv"*"MISSING"*|*"EXTRA"*) bad "manifest itself or a declared path reported" ;; *) ok "manifest not counted as a fork-only path" ;; esac

echo "== T2: an undeclared cut and an undeclared fork-only file — FAIL =="
man "$(printf 'skills/forkonly-*.md\tfork-only\tfork route\nforkdir/**\tfork-only\tfork notes\nskills/s2.md\tpending\tx\n')"
printf 'z\n' > "$F/bin/new.sh"
OUT="$("$PC" "$U" "$F")"; RC=$?
[ "$RC" -eq 1 ] && ok "exit 1" || bad "exit $RC"
case "$OUT" in *"FAIL MISSING      bug-logs/b.md"*"FAIL MISSING      bug-logs/old/c.md"*) ok "undeclared cut named (both files under bug-logs/)" ;; *) bad "$OUT" ;; esac
case "$OUT" in *"FAIL EXTRA        bin/new.sh"*) ok "undeclared fork-only file named" ;; *) bad "$OUT" ;; esac
rm "$F/bin/new.sh"

echo "== T3: a cut row for a file the fork still has — CONTRADICTS; a row matching nothing — STALE (warn) =="
man "$GOOD$(printf '\nREADME.md\tcut\twrong\nskills/gone.md\tcut\ttypo\n')"
OUT="$("$PC" "$U" "$F")"; RC=$?
case "$OUT" in *"FAIL CONTRADICTS"*"README.md"*) ok "contradiction named" ;; *) bad "$OUT" ;; esac
case "$OUT" in *"WARN STALE"*"skills/gone.md"*) ok "stale row warned" ;; *) bad "$OUT" ;; esac
[ "$RC" -eq 1 ] && ok "contradiction fails" || bad "exit $RC"

echo "== T4: * stays in one segment, ** crosses; UNREVIEWED counted =="
man "$(printf 'bug-logs/*\tcut\tUNREVIEWED\nskills/s2.md\tpending\tx\nskills/forkonly-*.md\tfork-only\tx\nforkdir/**\tfork-only\tx\n')"
OUT="$("$PC" "$U" "$F")"
case "$OUT" in *"FAIL MISSING      bug-logs/old/c.md"*) ok "bug-logs/* does not cover bug-logs/old/c.md" ;; *) bad "$OUT" ;; esac
case "$OUT" in *"1 unreviewed row(s)"*) ok "UNREVIEWED counted" ;; *) bad "$OUT" ;; esac

echo "== T5: malformed row and missing manifest — exit 2 =="
man "$(printf 'bad row\n')"; "$PC" "$U" "$F" >/dev/null; [ $? -eq 2 ] && ok "malformed row → 2" || bad "malformed accepted"
rm "$F/PARITY.tsv"; "$PC" "$U" "$F" >/dev/null; [ $? -eq 2 ] && ok "no manifest → 2" || bad "no manifest accepted"

echo "== T6: --seed declares every current difference, and a seeded manifest passes =="
"$PC" "$U" "$F" --seed > "$WORK/seed.tsv"; RC=$?
grep -q $'^bug-logs/\\*\\*\tcut\tUNREVIEWED$' "$WORK/seed.tsv" && ok "whole missing folder collapsed to one row" || bad "$(cat "$WORK/seed.tsv")"
cp "$WORK/seed.tsv" "$F/PARITY.tsv"; OUT="$("$PC" "$U" "$F")"
case "$OUT" in *"PASS — 0 undeclared"*) ok "seeded manifest passes" ;; *) bad "$OUT" ;; esac

echo "== T7 (review of #963): seed on a folder both sides partly have; a folder nested in another repo; git mode =="
U2="$WORK/u2"; F2="$WORK/f2"; mkdir -p "$U2/docs" "$F2/docs"; printf 'x\n' > "$U2/docs/u.md"; printf 'x\n' > "$U2/keep.md"
printf 'y\n' > "$F2/docs/forkdoc.md"; printf 'y\n' > "$F2/keep.md"
"$PC" "$U2" "$F2" --seed > "$F2/PARITY.tsv"
grep -q $'^docs/\\*\\*' "$F2/PARITY.tsv" && bad "seed collapsed a folder the other side has" || ok "seed lists files, not docs/**, when both sides have docs/"
OUT="$("$PC" "$U2" "$F2")"; case "$OUT" in *"PASS — 0 undeclared"*) ok "that seed passes its own check" ;; *) bad "$OUT" ;; esac
N="$WORK/outer"; mkdir -p "$N"; git -C "$N" init -q; printf 'o\n' > "$N/o.txt"; git -C "$N" add o.txt; git -C "$N" -c user.email=t@t -c user.name=t commit -qm o
cp -r "$U2" "$N/up"; cp -r "$F2" "$N/fk"
OUT="$("$PC" "$N/up" "$N/fk")"; RC=$?
case "$OUT" in *"upstream 2 files · fork 2"*"PASS — 0 undeclared"*) ok "folders inside another repo are walked (2 files each, not 0 tracked)" ;; *) bad "rc $RC: $OUT" ;; esac
G="$WORK/g"; cp -r "$U2" "$G"; git -C "$G" init -q; git -C "$G" add .; git -C "$G" -c user.email=t@t -c user.name=t commit -qm g; printf 'untracked\n' > "$G/scratch.md"
OUT="$("$PC" "$G" "$F2")"; case "$OUT" in *"upstream 2 files"*) ok "git mode lists tracked files only (untracked scratch ignored)" ;; *) bad "$OUT" ;; esac
E="$WORK/e"; mkdir -p "$E"; "$PC" "$E" "$F2" >/dev/null 2>&1; [ $? -eq 2 ] && ok "empty upstream list → exit 2" || bad "empty upstream accepted"

echo ""
echo "test-parity-check: $PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
