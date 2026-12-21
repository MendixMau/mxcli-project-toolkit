# repo-setup.sh — init-project.sh's opt-in "where does this project's git live?" step. Source, do not execute.
#
#   mxtk_repo_setup <project-dir> <mode> <dry-run 0|1> <toolkit-bin-dir>
#   (5th arg: 1 = --repos-unscanned-ok)
#     <mode>  ask | teamserver | github | both | none | "" (unset: ask when interactive, else none)
#
# WHY. A new project's first push was left to the user, and the two real homes for a Mendix app's
# model (Mendix Team Server, GitHub) take different setup. init detects what is already there,
# then OFFERS — it never creates anything without an explicit yes (a y/N per create step, or the
# --repos=<what> flag, which is the explicit yes in a non-interactive run).
#
#   | Detected                                  | Default                    | Also offered              |
#   | Team Server remote already on the repo     | keep it as origin          | GitHub copy (gh ready)    |
#   | no remote, Mendix token (MENDIX_PAT/MX_PAT)| Team Server (guided)       | GitHub only, local only   |
#   | no token, gh logged in                     | private GitHub repo        | local only                |
#   | neither                                    | local git only             | how to add a remote later |
#
# TEAM SERVER IS "GUIDED", NOT AUTOMATED. Researched 2026-12-21: Mendix documents no REST endpoint
# for creating an app. The only programmatic route is the Platform SDK's createNewApp (a Node
# package, npm install, and a Node-ignores-HTTPS_PROXY trap — skills/platform-link.md "The
# sequence" step 1), which POSTs an endpoint Mendix does not document for direct use. This script
# does not call it and does not invent an endpoint: it prints the Portal steps and the exact
# `git remote add origin <url>` and, interactively, accepts the app ID back and adds the remote.
#   Platform SDK        https://docs.mendix.com/apidocs-mxsdk/mxsdk/creating-your-first-script/
#   Team Server URL/auth https://docs.mendix.com/refguide/version-control-external-tools/
#                        (https://git.api.mendix.com/<AppID>.git; user "pat", password = a PAT
#                        with mx:modelrepository:repo:read/write)
#   App Repository API  https://docs.mendix.com/apidocs-mxsdk/apidocs/app-repository-api/
#                        (read-only branch/commit info; it does not create apps)
#   mxcli               `mxcli new` / `mxcli auth` have no create-Team-Server-app command; `mxcli
#                        auth` reads the same MENDIX_PAT variable.
# The token variable names are MENDIX_PAT (mxcli auth) and MX_PAT (skills/platform-link.md), or a
# stored ~/.mxcli/auth.json. The token's VALUE is never read into a variable here, never printed,
# never put in a URL or .git/config: only "is one set" is tested.
#
# TWO REMOTES. Team Server stays `origin`; GitHub is added as `github`, pushed one way
# (`git push github`), never pulled from, so the two cannot drift. GitHub-only: GitHub is `origin`.
# GitHub repos are created with `gh repo create --private` only. Nothing is ever pushed by this
# script; before creating the GitHub repo the leak guard (check-no-client-data.sh, with the
# toolkit's denylist) is run over the repo and a hit refuses the step; with no denylist it warns.
#
# IDEMPOTENT. A second run sees the remotes the first made and offers nothing new.
# TEST SEAMS. MXTK_ASSUME_TTY=1 treats stdin as interactive (the fixture cannot allocate a TTY);
# git and gh are looked up on PATH so a fixture can shim them.
#
# PRODUCER/CONSUMER. Called from bin/init-project.sh (mandatory scaffold step) and reads only the
# repo's own git config, the environment and PROJECT.md's `Interview mode:` line.

# A remote URL on Mendix's Team Server: git.api.mendix.com (current git), or the legacy
# *.sprintr.com SVN/git hosts. userinfo in the URL ("https://user:tok@host/") is tolerated on read.
_RS_TS_RE='^(https?://([^/@]*@)?|ssh://([^/@]*@)?|[^/@]+@)(git\.api\.mendix\.com|[A-Za-z0-9.-]*\.sprintr\.com|teamserver\.mendix\.com)([/:]|$)'

_rs_say()  { printf '%s\n' "$*"; }
_rs_yn() {  # $1 = prompt -> 0 on y/Y. Anything else, EOF included, is no.
  printf '%s [y/N] ' "$1"
  read -r _rs_a || _rs_a=""
  case "$_rs_a" in [Yy]|[Yy][Ee][Ss]) return 0 ;; *) return 1 ;; esac
}
_rs_redact() { sed -E 's#(://)[^/@]*@#\1***@#'; }   # never echo userinfo of a remote URL

_rs_have_token() {
  [ -n "${MENDIX_PAT:-}" ] || [ -n "${MX_PAT:-}" ] || [ -s "${HOME:-/nonexistent}/.mxcli/auth.json" ]
}
_rs_gh_ready() { command -v gh >/dev/null 2>&1 && gh auth status >/dev/null 2>&1; }

# Which directory holds (or will hold) the app's git repo: the project dir, or app/ when the
# model sits there (two-tree layout) and the project dir itself is not the repo.
_rs_repo_dir() {
  _p="$1"
  if [ -d "$_p/.git" ] || [ -f "$_p/.git" ]; then printf '%s\n' "$_p"; return; fi
  if [ -d "$_p/app/.git" ] || [ -f "$_p/app/.git" ]; then printf '%s\n' "$_p/app"; return; fi
  if ls "$_p"/*.mpr >/dev/null 2>&1; then printf '%s\n' "$_p"; return; fi
  if ls "$_p"/app/*.mpr >/dev/null 2>&1; then printf '%s\n' "$_p/app"; return; fi
  printf '%s\n' "$_p"
}

_rs_is_repo() { git -C "$1" rev-parse --git-dir >/dev/null 2>&1; }

# Reads the remotes of $1 into RS_TS_NAME / RS_GH_NAME / RS_NREMOTES (names only; URLs are shown redacted).
_rs_scan_remotes() {
  RS_TS_NAME=""; RS_GH_NAME=""; RS_NREMOTES=0; RS_TS_URL=""
  _rs_is_repo "$1" || return 0
  for _n in $(git -C "$1" remote 2>/dev/null); do
    RS_NREMOTES=$((RS_NREMOTES+1))
    _u="$(git -C "$1" remote get-url "$_n" 2>/dev/null || true)"
    if [ -z "$RS_TS_NAME" ] && printf '%s' "$_u" | grep -Eq "$_RS_TS_RE"; then RS_TS_NAME="$_n"; RS_TS_URL="$_u"; fi
    case "$_u" in *github.com[/:]*) [ -n "$RS_GH_NAME" ] || RS_GH_NAME="$_n" ;; esac
  done
}

_rs_guided_teamserver() {  # $1 = repo dir, $2 = interactive 0|1, $3 = dry-run
  _rs_say "  Team Server app: guided (Mendix documents no API to create one from a script)."
  _rs_say "    1. Mendix Portal (https://sprintr.home.mendix.com) -> Create App -> choose Git version control."
  _rs_say "    2. Copy the app ID from Settings -> General, then in this folder run:"
  _rs_say "         git remote add origin https://git.api.mendix.com/<AppID>.git"
  _rs_say "    3. Git auth is user 'pat', password = a Personal Access Token (https://user-settings.mendix.com,"
  _rs_say "       scopes mx:modelrepository:repo:read and :write). Use a credential helper; never put the"
  _rs_say "       token in the URL. See skills/platform-link.md."
  _rs_say "    Model at the repo root (next to the .mpr), Team Server as origin from the first commit."
  [ "$2" = 1 ] && [ "$3" = 0 ] || return 0
  printf '  Paste the app ID (or the https://git.api.mendix.com/<AppID>.git URL) to add it now, blank to do it later: '
  read -r _rs_in || _rs_in=""
  [ -n "$_rs_in" ] || return 0
  case "$_rs_in" in
    *@*) _rs_say "  Refused: that has credentials (user@) in it. Give the plain URL or app ID."; return 0 ;;
    https://git.api.mendix.com/*.git) _rs_url="$_rs_in" ;;
    *[!A-Za-z0-9-]*|"") _rs_say "  Not an app ID or a git.api.mendix.com URL; nothing added."; return 0 ;;
    *) _rs_url="https://git.api.mendix.com/$_rs_in.git" ;;
  esac
  if git -C "$1" remote add origin "$_rs_url" 2>/dev/null; then _rs_say "  Added remote origin -> $_rs_url"
  else _rs_say "  Could not add remote origin (already exists?). Run: git remote -v"; fi
}

# Fail closed: the scan runs on a real repo (git init first), and a missing guard script or
# denylist REFUSES the GitHub step unless the user says so (interactive "create anyway" y/N, or
# --repos-unscanned-ok when there is nobody to ask). 0 = ok to create.
_rs_leakcheck() {  # $1 repo dir, $2 denyfile, $3 bin dir, $4 interactive, $5 unscanned-ok
  _guard="$3/check-no-client-data.sh"
  _deny=""
  [ -f "${2:-}" ] && _deny="$(grep -vE '^[[:space:]]*(#|$)' "$2" | paste -sd '|' -)"
  if [ -f "$_guard" ] && [ -n "$_deny" ]; then
    if ( cd "$1" && LEAKGUARD_DENY="$_deny" bash "$_guard" >/dev/null 2>&1 ); then return 0; fi
    _rs_say "  REFUSED: bin/check-no-client-data.sh flags files in $1. Fix them before putting this on GitHub."
    return 1
  fi
  _why="no leak-guard denylist on this machine ($2)"; [ -f "$_guard" ] || _why="leak guard script not found ($_guard)"
  _rs_say "  Warning: $_why — the contents cannot be scanned for client names."
  if [ "$5" = 1 ]; then _rs_say "  --repos-unscanned-ok given: creating, NOT scanned."; return 0; fi
  if [ "$4" = 1 ] && _rs_yn "  Create it anyway, NOT scanned?"; then return 0; fi
  _rs_say "  REFUSED: not creating an unscanned GitHub repo. Create the denylist (see bin/check-no-client-data.sh) or pass --repos-unscanned-ok."
  return 1
}

_rs_remember() {  # $1 = project dir, $2 = what was chosen. Interactive, real runs only.
  mkdir -p "$1/.claude" 2>/dev/null || return 0
  printf 'Repos: %s (declined %s)\n' "$2" "$(date +%Y-%m-%d)" > "$1/.claude/.repos-choice" 2>/dev/null || true
}

_rs_create_github() {  # $1 repo dir, $2 remote name, $3 interactive, $4 dry, $5 explicit-flag, $6 bin dir, $7 denyfile, $8 project dir, $9 unscanned-ok
  _rname="$(basename "$(cd "$8" && pwd)" | sed 's/[^A-Za-z0-9._-]/-/g; s/^-*//; s/-*$//')"
  [ -n "$_rname" ] || _rname="mendix-app"
  _rs_say "  Will create: a PRIVATE GitHub repository '$_rname' under the logged-in gh account,"
  _rs_say "    git remote '$2' -> it (nothing is pushed). Command: gh repo create $_rname --private --source=<dir> --remote=$2"
  if [ "$4" = 1 ]; then _rs_say "  --dry-run: nothing created."; return 0; fi
  if [ "$3" = 1 ] && [ "$5" = 0 ]; then _rs_yn "  Create it?" || { _rs_say "  Skipped."; _rs_remember "$8" "no GitHub"; return 0; }
  elif [ "$5" = 0 ]; then _rs_say "  Not interactive and no --repos flag: not creating."; return 0; fi
  if ! _rs_is_repo "$1"; then git -C "$1" init -q && _rs_say "  git init: $1"; fi
  _rs_leakcheck "$1" "$7" "$6" "$3" "$9" || return 0
  if gh repo create "$_rname" --private --source="$1" --remote="$2" >/dev/null 2>&1; then
    _rs_say "  Created private GitHub repo '$_rname', remote '$2' added."
  else
    _rs_say "  gh repo create failed (name taken? scopes?). Nothing else changed; retry by hand: gh repo create $_rname --private --source=. --remote=$2"
    return 0
  fi
  if [ "$2" = github ]; then
    _rs_say "  One-way mirror: Team Server stays origin. Publish with: git push github <branch>. Never pull from it."
  else
    _rs_say "  First publish: git push -u origin <branch>"
  fi
}

_rs_local_git() {  # $1 repo dir, $2 interactive, $3 dry, $4 explicit
  _rs_is_repo "$1" && return 0
  _rs_say "  Will create: a local git repository in $1 (git init). No remote."
  if [ "$3" = 1 ]; then _rs_say "  --dry-run: nothing created."; return 0; fi
  if [ "$2" = 1 ] && [ "$4" = 0 ]; then _rs_yn "  git init?" || { _rs_say "  Skipped."; _rs_remember "${_P}" "local"; return 0; }
  elif [ "$4" = 0 ]; then return 0; fi
  git -C "$1" init -q && _rs_say "  git init: $1"
}

_rs_later_hints() {
  _rs_say "  Add a remote later:"
  _rs_say "    Team Server : git remote add origin https://git.api.mendix.com/<AppID>.git   (skills/platform-link.md)"
  _rs_say "    GitHub      : gh repo create <name> --private --source=. --remote=origin   (needs gh auth login)"
  _rs_say "    Re-run this step any time: bin/init-project.sh <dir> --repos=ask"
}

mxtk_repo_setup() {
  _P="$1"; _MODE="${2:-}"; _DRY="${3:-0}"; _BIN="${4:-.}"; _UNS="${5:-0}"; _MODE_GIVEN="$_MODE"
  _DENY="${MXTK_LEAKGUARD_DENYFILE:-$_BIN/../.leakguard-deny}"
  _EXPLICIT=0; [ -n "$_MODE" ] && [ "$_MODE" != ask ] && _EXPLICIT=1
  _INTER=0
  if [ -t 0 ] || [ "${MXTK_ASSUME_TTY:-}" = 1 ]; then _INTER=1; fi
  if [ -f "$_P/PROJECT.md" ] && grep -Eiq '^[*[:space:]-]*Interview mode[*:[:space:]]+(auto|unattended)([^A-Za-z]|$)' "$_P/PROJECT.md"; then
    _INTER=0   # unattended run: nobody to answer
    [ -n "$_MODE" ] || _MODE=none
  fi
  [ -n "$_MODE" ] || { [ "$_INTER" = 1 ] && _MODE=ask || _MODE=none; }
  [ "$_MODE" = ask ] && [ "$_INTER" = 0 ] && _MODE=none
  _EXPLICIT=0; case "$_MODE" in teamserver|github|both) _EXPLICIT=1 ;; esac

  echo ""
  _dl=""; [ "$_DRY" = 1 ] && _dl=", dry-run"
  echo "Repository setup (--repos=$_MODE$_dl):"
  _R="$(_rs_repo_dir "$_P")"
  _rs_scan_remotes "$_R"
  _TOK=0; _rs_have_token && _TOK=1
  _GH=-1   # gh auth status is run lazily (_gh), only when a GitHub option is reachable
  _gh() { [ "$_GH" -ge 0 ] || { _GH=0; _rs_gh_ready && _GH=1; }; }
  # An earlier "no thanks" is remembered; only an explicit flag brings the offer back.
  if [ -f "$_P/.claude/.repos-choice" ] && { [ -z "$_MODE_GIVEN" ] || [ "$_MODE_GIVEN" = none ]; } && [ "$_MODE" != none ]; then
    _rs_say "  $(head -1 "$_P/.claude/.repos-choice") — not offered again. Re-run with --repos=ask to revisit."; return 0
  fi

  # Idempotence: a repo that already has a remote is described, and only a missing GitHub copy is offered.
  if [ -n "$RS_TS_NAME" ]; then
    _rs_say "  Detected: Team Server remote '$RS_TS_NAME' ($(printf '%s' "$RS_TS_URL" | _rs_redact)) — keeping it."
    [ "$RS_TS_NAME" = origin ] || _rs_say "  Note: it is not named 'origin'; left as is."
    if [ -n "$RS_GH_NAME" ]; then _rs_say "  GitHub remote '$RS_GH_NAME' already present — nothing to offer."; return 0; fi
    [ "$_MODE" = none ] && { _rs_say "  Skipped (--repos=none)."; return 0; }
    [ "$_MODE" = teamserver ] && return 0
    _gh
    if [ "$_GH" = 0 ]; then _rs_say "  A GitHub copy needs gh installed and 'gh auth login' done — not offered."; return 0; fi
    if [ "$_MODE" = ask ]; then
      [ "$_DRY" = 1 ] || _rs_yn "  Also add a private GitHub copy as remote 'github' (one-way mirror)?" || { _rs_remember "$_P" "Team Server only"; return 0; }
      _EXPLICIT=1   # that y was the yes; do not ask twice
    fi
    _rs_create_github "$_R" github "$_INTER" "$_DRY" "$_EXPLICIT" "$_BIN" "$_DENY" "$_P" "$_UNS"
    return 0
  fi
  if [ -n "$RS_GH_NAME" ]; then
    _rs_say "  Detected: GitHub remote '$RS_GH_NAME' — nothing new to offer."; return 0
  fi
  if [ "$RS_NREMOTES" -gt 0 ]; then
    _rs_say "  Detected: $RS_NREMOTES remote(s), none on Team Server or GitHub — leaving them alone."; return 0
  fi

  [ "$_MODE" = none ] && { _rs_say "  Skipped (--repos=none, or not interactive: nothing is created without a yes)."; _rs_later_hints; return 0; }
  _gh
  _rs_say "  Detected: no remote. Mendix token: $([ "$_TOK" = 1 ] && echo yes || echo no) (MENDIX_PAT / MX_PAT / ~/.mxcli/auth.json). gh: $([ "$_GH" = 1 ] && echo 'logged in' || echo 'not available')."

  _WANT_TS=0; _WANT_GH=0
  case "$_MODE" in
    teamserver) _WANT_TS=1 ;;
    github)     _WANT_GH=1 ;;
    both)       _WANT_TS=1; _WANT_GH=1 ;;
    ask)
      if [ "$_TOK" = 1 ]; then
        _rs_say "  Where should this project's git live?"
        _rs_say "    1) Mendix Team Server (guided; default)"
        [ "$_GH" = 1 ] && _rs_say "    2) GitHub only (private)"
        _rs_say "    3) local only"
        [ "$_GH" = 1 ] && _rs_say "    4) both (Team Server origin + GitHub mirror)"
      elif [ "$_GH" = 1 ]; then
        _rs_say "  Where should this project's git live?"
        _rs_say "    2) private GitHub repo (default)"
        _rs_say "    3) local only"
        _rs_say "    1) Mendix Team Server (guided)"
      else
        _rs_say "  Neither a Mendix token nor gh is available: local git only."
      fi
      if [ "$_DRY" = 1 ]; then _rs_say "  --dry-run: not asking; showing the default."; _c=""
      elif [ "$_TOK" = 1 ] || [ "$_GH" = 1 ]; then printf '  Choice: '; read -r _c || _c=""; else _c=3; fi
      if [ -z "$_c" ] || [ "$_c" = "" ]; then
        if [ "$_TOK" = 1 ]; then _c=1; elif [ "$_GH" = 1 ]; then _c=2; else _c=3; fi
      fi
      case "$_c" in 1) _WANT_TS=1 ;; 2) [ "$_GH" = 1 ] && _WANT_GH=1 ;; 4) [ "$_GH" = 1 ] && { _WANT_TS=1; _WANT_GH=1; } ;; *) : ;; esac
      ;;
  esac
  [ "$_WANT_GH" = 1 ] && _gh
  if [ "$_WANT_GH" = 1 ] && [ "$_GH" = 0 ]; then
    _rs_say "  GitHub needs gh installed and 'gh auth login' done — skipped."; _WANT_GH=0
  fi
  if [ "$_WANT_TS" = 0 ] && [ "$_WANT_GH" = 0 ]; then
    [ "$_MODE" = ask ] && [ "$_DRY" = 0 ] && _rs_remember "$_P" "local"
    _rs_local_git "$_R" "$_INTER" "$_DRY" "$_EXPLICIT"; _rs_later_hints; return 0
  fi
  if [ "$_WANT_TS" = 1 ]; then _rs_guided_teamserver "$_R" "$_INTER" "$_DRY"; fi
  if [ "$_WANT_GH" = 1 ]; then
    if [ "$_WANT_TS" = 1 ]; then _rs_create_github "$_R" github "$_INTER" "$_DRY" "$_EXPLICIT" "$_BIN" "$_DENY" "$_P" "$_UNS"
    else _rs_create_github "$_R" origin "$_INTER" "$_DRY" "$_EXPLICIT" "$_BIN" "$_DENY" "$_P" "$_UNS"; fi
  fi
  return 0
}
