#!/bin/bash
# test-init-repo-setup.sh — init-project.sh's opt-in repository step (bin/lib/repo-setup.sh).
#
# Four detection rows (Team Server remote / token / gh only / neither), --dry-run, non-TTY default
# none, idempotence, both layouts (.git at the project root, and under app/), the token never echoed,
# nothing ever pushed, GitHub created --private only. git is a logging wrapper over the real git (real
# repos, a fake Team Server remote URL: no network is touched); gh is a shim that records its argv and
# performs the one side effect that matters (adds the remote). The interactive path uses the
# MXTK_ASSUME_TTY seam because a fixture cannot allocate a TTY.
#
# usage: test-init-repo-setup.sh [path-to-bin/lib/repo-setup.sh]
export MXTK_LEAKGUARD_DENYFILE="${TMPDIR:-/tmp}/mxtk-fixture-denylist.$$"
export MXTK_NO_GUIDE=1
SUBJECT="${1:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../../bin/lib" && pwd)/repo-setup.sh}"
case "$SUBJECT" in /*) ;; *) SUBJECT="$PWD/$SUBJECT" ;; esac
BIN="$(cd "$(dirname "$SUBJECT")/.." && pwd)"
PASS=0; FAIL=0
ok()  { PASS=$((PASS+1)); echo "  ok   — $1"; }
bad() { FAIL=$((FAIL+1)); echo "  FAIL — $1"; }
WORK=$(mktemp -d "${TMPDIR:-/tmp}/reposetup.XXXXXX") || exit 2
trap 'rm -rf "$WORK" "$MXTK_LEAKGUARD_DENYFILE"' EXIT
REALGIT="$(command -v git)"
SHIM="$WORK/shim"; mkdir -p "$SHIM"
export GITLOG="$WORK/git.log" GHLOG="$WORK/gh.log"
printf '#!/bin/bash\necho "$*" >> "$GITLOG"\nexec "%s" "$@"\n' "$REALGIT" > "$SHIM/git"
cat > "$SHIM/gh" <<'SH'
#!/bin/bash
echo "$*" >> "$GHLOG"
case "$1 $2" in
  "auth status") [ "${GH_FAKE_AUTH:-1}" = 1 ]; exit $? ;;
  "repo create")
    src=""; rem=""
    for a in "$@"; do case "$a" in --source=*) src="${a#--source=}" ;; --remote=*) rem="${a#--remote=}" ;; esac; done
    git -C "$src" remote add "$rem" "https://github.com/fixture/$3.git"; exit 0 ;;
esac
exit 0
SH
chmod +x "$SHIM/git" "$SHIM/gh"
printf '%s\n' 'NeverMatchesAnythingXyzzy' > "$MXTK_LEAKGUARD_DENYFILE"   # a denylist must exist: the guard fails closed
SECRET="tok-SECRET-9f3a"
TS="https://git.api.mendix.com/0b1f2c3d-aaaa-bbbb-cccc-1234567890ab.git"
. "$SUBJECT"

# run <proj> <mode> <dry> <stdin> : prints the step's output; env comes from the caller
run() { ( cd "$WORK" && PATH="$SHIM:$PATH" bash -c '. "$1"; mxtk_repo_setup "$2" "$3" "$4" "$5" "$6"' _ "$SUBJECT" "$1" "$2" "$3" "$BIN" "${UNS:-0}" <<<"$4" 2>&1 ); }
mk() {  # $1 name, $2 layout single|two, $3 with-git yes|no -> echoes repo dir
  local p="$WORK/$1"; rm -rf "$p"; mkdir -p "$p"; local r="$p"
  [ "$2" = two ] && { mkdir -p "$p/app"; r="$p/app"; }
  : > "$r/App.mpr"
  [ "$3" = yes ] && "$REALGIT" -C "$r" init -q
  echo "$p"
}
remotes() { "$REALGIT" -C "$1" remote -v 2>/dev/null; }
nopush() { ! grep -qE '(^| )push( |$)' "$GITLOG" 2>/dev/null; }
clean() { : > "$GITLOG"; : > "$GHLOG"; unset MENDIX_PAT MX_PAT; export HOME="$WORK/home"; mkdir -p "$HOME"; export GH_FAKE_AUTH=1; }

for layout in single two; do
  echo "== layout: $layout"
  RD() { [ "$layout" = two ] && echo "$1/app" || echo "$1"; }

  echo "-- row 1: Team Server remote present"
  clean; P="$(mk r1 $layout yes)"; R="$(RD "$P")"; "$REALGIT" -C "$R" remote add origin "$TS"
  OUT="$(MXTK_ASSUME_TTY=1 run "$P" "" 0 "n")"
  grep -q "keeping it" <<<"$OUT" && ok "row1: keeps Team Server origin" || bad "row1 keep: $OUT"
  grep -q "private GitHub copy" <<<"$OUT" && ok "row1: GitHub copy offered (gh ready)" || bad "row1 offer: $OUT"
  ! grep -q "repo create" "$GHLOG" && ok "row1: 'n' creates nothing" || bad "row1 created on n"
  OUT="$(MXTK_ASSUME_TTY=1 run "$P" ask 0 "y")"
  remotes "$R" | grep -q "^github[[:space:]].*github.com" && ok "row1: 'y' adds remote github" || bad "row1 y: $(remotes "$R")"
  remotes "$R" | grep -q "^origin[[:space:]].*git.api.mendix.com" && ok "row1: origin still Team Server" || bad "row1 origin moved"
  grep -q -- "--private" "$GHLOG" && ok "row1: gh repo create --private" || bad "row1 not --private"
  grep -q "git push github" <<<"$OUT" && ok "row1: one-way push documented" || bad "row1 no push doc"
  nopush && ok "row1: nothing pushed" || bad "row1 pushed"
  GH_FAKE_AUTH=0 clean >/dev/null; export GH_FAKE_AUTH=0
  P2="$(mk r1b $layout yes)"; R2="$(RD "$P2")"; "$REALGIT" -C "$R2" remote add origin "$TS"
  OUT="$(MXTK_ASSUME_TTY=1 run "$P2" "" 0 "y")"
  grep -q "needs gh installed" <<<"$OUT" && ! grep -q "private GitHub copy" <<<"$OUT" && ok "row1: no gh login -> no GitHub offer" || bad "row1 gh-less: $OUT"

  echo "-- idempotence"
  clean; OUT="$(MXTK_ASSUME_TTY=1 run "$P" ask 0 "y")"
  grep -q "already present" <<<"$OUT" && ! grep -q "repo create" "$GHLOG" && ok "second run offers nothing new" || bad "not idempotent: $OUT"

  echo "-- row 2: no remote, Mendix token"
  clean; export MENDIX_PAT="$SECRET"; P="$(mk r2 $layout yes)"; R="$(RD "$P")"
  OUT="$(MXTK_ASSUME_TTY=1 run "$P" "" 0 "")"
  grep -q "Team Server (guided; default)" <<<"$OUT" && grep -q "git remote add origin https://git.api.mendix.com/<AppID>.git" <<<"$OUT" && ok "row2: default = guided Team Server with the exact remote command" || bad "row2: $OUT"
  grep -q "GitHub only" <<<"$OUT" && grep -q "local only" <<<"$OUT" && ok "row2: GitHub-only and local-only offered" || bad "row2 menu"
  grep -q "$SECRET" <<<"$OUT" && bad "row2: token echoed" || ok "row2: token never printed"
  [ -z "$(remotes "$R")" ] && ok "row2: guided adds no remote unprompted" || bad "row2 added remote"
  OUT="$(MXTK_ASSUME_TTY=1 run "$P" "" 0 $'1\n0b1f2c3d-aaaa-bbbb-cccc-1234567890ab')"
  remotes "$R" | grep -q "^origin[[:space:]]*$TS" && ok "row2: pasted app ID becomes origin" || bad "row2 paste: $(remotes "$R") / $OUT"
  P="$(mk r2b $layout yes)"; R="$(RD "$P")"
  OUT="$(MXTK_ASSUME_TTY=1 run "$P" "" 0 $'1\nhttps://user:pw@git.api.mendix.com/x.git')"
  [ -z "$(remotes "$R")" ] && grep -q "Refused" <<<"$OUT" && ok "row2: URL with credentials refused" || bad "row2 userinfo accepted"
  OUT="$(MXTK_ASSUME_TTY=1 run "$P" "" 0 $'2\ny')"
  remotes "$R" | grep -q "^origin[[:space:]].*github.com" && ok "row2: GitHub only -> origin" || bad "row2 gh only"
  unset MENDIX_PAT

  echo "-- row 3: no token, gh logged in"
  clean; P="$(mk r3 $layout yes)"; R="$(RD "$P")"
  OUT="$(MXTK_ASSUME_TTY=1 run "$P" "" 0 "")"
  grep -q "private GitHub repo (default)" <<<"$OUT" && ok "row3: default = private GitHub" || bad "row3 menu: $OUT"
  ! grep -q "repo create" "$GHLOG" && ok "row3: offering the menu creates nothing" || bad "row3 created unasked"
  clean; P="$(mk r3b $layout yes)"; R="$(RD "$P")"
  OUT="$(MXTK_ASSUME_TTY=1 run "$P" "" 0 $'2\ny')"
  grep -q "repo create r3b --private" "$GHLOG" && remotes "$R" | grep -q "^origin" && ok "row3: '2' then 'y' -> gh repo create --private, remote origin" || bad "row3 create: $(cat "$GHLOG")"
  clean; P="$(mk r3c $layout yes)"
  OUT="$(MXTK_ASSUME_TTY=1 run "$P" "" 0 $'2\nn')"
  ! grep -q "repo create" "$GHLOG" && ok "row3: 'n' creates nothing" || bad "row3 created on n"

  echo "-- row 4: neither"
  clean; export GH_FAKE_AUTH=0; P="$(mk r4 no no)"
  [ "$layout" = two ] && { rm -rf "$P"; P="$WORK/r4two"; mkdir -p "$P/app"; : > "$P/app/App.mpr"; }
  OUT="$(MXTK_ASSUME_TTY=1 run "$P" "" 0 "y")"
  grep -q "local git only" <<<"$OUT" && grep -q "Add a remote later" <<<"$OUT" && ok "row4: local only + how to add a remote" || bad "row4: $OUT"
  "$REALGIT" -C "$(RD "$P")" rev-parse --git-dir >/dev/null 2>&1 && ok "row4: git init on yes" || bad "row4 no git init"
  OUT="$(MXTK_ASSUME_TTY=1 run "$P" "" 0 "y")"; grep -q "git init" <<<"$OUT" && bad "row4: second run re-offers init" || ok "row4: idempotent"
  export GH_FAKE_AUTH=1

  echo "-- dry-run / non-TTY / auto"
  clean; export MENDIX_PAT="$SECRET"; P="$(mk d1 $layout no)"
  OUT="$(MXTK_ASSUME_TTY=1 run "$P" both 1 "")"
  grep -q "dry-run: nothing created" <<<"$OUT" && ! "$REALGIT" -C "$(RD "$P")" rev-parse --git-dir >/dev/null 2>&1 && ! grep -q "repo create" "$GHLOG" && ok "dry-run creates nothing" || bad "dry-run created: $OUT"
  grep -q "$SECRET" <<<"$OUT" && bad "dry-run: token echoed" || ok "dry-run: token not printed"
  P="$(mk n1 $layout yes)"; OUT="$(run "$P" "" 0 "y")"
  grep -q "Skipped (--repos=none" <<<"$OUT" && [ -z "$(remotes "$(RD "$P")")" ] && ! grep -q "repo create" "$GHLOG" && ok "non-TTY default = none" || bad "non-TTY: $OUT"
  P="$(mk n2 $layout yes)"; printf 'Interview mode: auto\n' > "$P/PROJECT.md"
  OUT="$(MXTK_ASSUME_TTY=1 run "$P" "" 0 "y")"
  grep -q "Skipped (--repos=none" <<<"$OUT" && ok "Interview mode: auto -> none even on a TTY" || bad "auto: $OUT"
  P="$(mk n2b $layout yes)"; OUT="$(run "$P" ask 0 "y")"
  grep -q "Skipped (--repos=none" <<<"$OUT" && ok "explicit --repos=ask without a TTY -> none" || bad "ask non-TTY: $OUT"
  P="$(mk n2c $layout yes)"; printf 'Interview mode: auto\n' > "$P/PROJECT.md"; OUT="$(MXTK_ASSUME_TTY=1 run "$P" ask 0 "y")"
  grep -q "Skipped (--repos=none" <<<"$OUT" && [ -z "$(remotes "$(RD "$P")")" ] && ok "Interview mode: auto beats --repos=ask" || bad "auto+ask: $OUT"
  P="$(mk n3 $layout yes)"; OUT="$(run "$P" github 0 "")"
  remotes "$(RD "$P")" | grep -q "^origin.*github.com" && grep -q -- "--private" "$GHLOG" && ok "--repos=github non-TTY is the explicit yes" || bad "flag github: $OUT"
  P="$(mk n4 $layout yes)"; OUT="$(run "$P" teamserver 0 "")"
  grep -q "guided" <<<"$OUT" && [ -z "$(remotes "$(RD "$P")")" ] && ok "--repos=teamserver prints guided steps, adds nothing" || bad "flag ts: $OUT"
  nopush && ok "no push anywhere" || bad "pushed"
  unset MENDIX_PAT
done

echo "-- leak guard: fail closed"
clean; P="$(mk lk single yes)"; echo "client Zorblax secret" > "$P/notes.md"
printf '%s\n' 'Zorblax' > "$MXTK_LEAKGUARD_DENYFILE"
OUT="$(run "$P" github 0 "")"
grep -q "REFUSED" <<<"$OUT" && ! grep -q "repo create" "$GHLOG" && ok "denylist hit refuses the GitHub step" || bad "leak: $OUT"
P="$(mk lk2 single no)"; echo "client Zorblax secret" > "$P/notes.md"; clean
OUT="$(run "$P" github 0 "")"
grep -q "REFUSED" <<<"$OUT" && ! grep -q "repo create" "$GHLOG" && ok "NOT-yet-a-repo dir is git-init'd and scanned (hit refused)" || bad "non-repo leak: $OUT"
printf '%s\n' 'NeverMatchesAnythingXyzzy' > "$MXTK_LEAKGUARD_DENYFILE"
P="$(mk lk3 single no)"; clean; OUT="$(run "$P" github 0 "")"
grep -q "repo create" "$GHLOG" && ok "clean non-repo dir: scanned, then created" || bad "clean non-repo: $OUT"
rm -f "$MXTK_LEAKGUARD_DENYFILE"
P="$(mk lk4 single yes)"; clean; OUT="$(run "$P" github 0 "")"
grep -q "REFUSED" <<<"$OUT" && ! grep -q "repo create" "$GHLOG" && ok "no denylist, non-interactive: refused" || bad "no-denylist: $OUT"
P="$(mk lk5 single yes)"; clean; OUT="$(UNS=1 run "$P" github 0 "")"
grep -q "NOT scanned" <<<"$OUT" && grep -q "repo create" "$GHLOG" && ok "--repos-unscanned-ok overrides" || bad "override: $OUT"
P="$(mk lk6 single yes)"; clean; OUT="$(MXTK_ASSUME_TTY=1 run "$P" github 0 "n")"
! grep -q "repo create" "$GHLOG" && grep -q "anyway, NOT scanned" <<<"$OUT" && ok "interactive: 'anyway' asked, n refuses" || bad "anyway n: $OUT"
P="$(mk lk7 single yes)"; clean; OUT="$(MXTK_ASSUME_TTY=1 run "$P" github 0 "y")"
grep -q "repo create" "$GHLOG" && ok "interactive: 'anyway' y creates" || bad "anyway y: $OUT"
GUARDLESS="$WORK/nobin"; mkdir -p "$GUARDLESS"; printf '%s\n' 'x' > "$MXTK_LEAKGUARD_DENYFILE"
P="$(mk lk8 single yes)"; clean
OUT="$( cd "$WORK" && PATH="$SHIM:$PATH" bash -c '. "$1"; mxtk_repo_setup "$2" github 0 "$3" 0' _ "$SUBJECT" "$P" "$GUARDLESS" </dev/null 2>&1 )"
grep -q "REFUSED" <<<"$OUT" && ! grep -q "repo create" "$GHLOG" && ok "guard script missing: refused" || bad "guardless: $OUT"
printf '%s\n' 'NeverMatchesAnythingXyzzy' > "$MXTK_LEAKGUARD_DENYFILE"

echo "-- lazy gh, remembered decline"
clean; P="$(mk z1 single yes)"; run "$P" none 0 "" >/dev/null; run "$P" "" 0 "" >/dev/null
! grep -q "auth status" "$GHLOG" && ok "no 'gh auth status' with --repos=none or without a TTY" || bad "gh auth ran eagerly"
clean; P="$(mk z2 single yes)"; MXTK_ASSUME_TTY=1 run "$P" "" 0 $'3' >/dev/null
OUT="$(MXTK_ASSUME_TTY=1 run "$P" "" 0 "")"
grep -q "not offered again" <<<"$OUT" && ok "declined/local choice remembered, not re-offered" || bad "re-offered: $OUT"
grep -q "^Repos: local (declined" "$P/.claude/.repos-choice" && ok "stamp line written" || bad "no stamp"
OUT="$(MXTK_ASSUME_TTY=1 run "$P" ask 0 "")"
grep -q "Where should this project" <<<"$OUT" && ok "--repos=ask revisits it" || bad "ask did not revisit: $OUT"
clean; P="$(mk z3 single yes)"; MXTK_ASSUME_TTY=1 run "$P" "" 0 $'2\nn' >/dev/null
OUT="$(MXTK_ASSUME_TTY=1 run "$P" "" 0 "")"; grep -q "not offered again" <<<"$OUT" && ok "declined 'Create it?' remembered" || bad "create-decline not remembered"
OUT="$(bash "$BIN/init-project.sh" --help)"
grep -q "EXPLICIT yes" <<<"$OUT" && grep -q -- "--repos-unscanned-ok" <<<"$OUT" && ok "--help states explicit github creates without y/N" || bad "help text"

echo "-- init-project.sh wiring (full scaffold)"
IP="$BIN/init-project.sh"
clean; P="$WORK/full"; mkdir -p "$P"
OUT="$(PATH="$SHIM:$PATH" bash "$IP" "$P" --repos=none </dev/null 2>&1)"
grep -q "Repository setup (--repos=none)" <<<"$OUT" && ok "init runs the step" || bad "init wiring"
OUT="$(PATH="$SHIM:$PATH" bash "$IP" "$P" --repos=bogus </dev/null 2>&1)"; grep -q "Unknown --repos" <<<"$OUT" && ok "init rejects a bad --repos value" || bad "bad value accepted"
OUT="$(PATH="$SHIM:$PATH" bash "$IP" "$P" </dev/null 2>&1)"
grep -q "Skipped (--repos=none" <<<"$OUT" && ok "init, no TTY, no flag -> none" || bad "init default"

echo ""; echo "passed $PASS, failed $FAIL"; [ "$FAIL" -eq 0 ]
