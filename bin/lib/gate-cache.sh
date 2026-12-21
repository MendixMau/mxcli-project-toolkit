#!/usr/bin/env bash
# gate-cache.sh — let `gate-check.sh --closeout <dir> <stage>` reuse the evaluation that
# `gate-check.sh <dir> <stage>` just finished, instead of running all of it a second time.
#
# WHY (#583, reported by OlafFede). A Stage 3 close is `gate-check <dir> 3` (the verdict the
# agent reads) and then `gate-check --closeout <dir> 3` (the block the user reads). The second
# one re-ran the ENTIRE evaluation — every stage checker, the obligation and artifact checks,
# the source ledger — to arrive at the verdict the first had already printed: ~850 process
# starts the second time round, a large part of a 12-minute close under Git Bash on Windows.
#
# WHAT IS CACHED. Not the printed text. The VARIABLES the evaluation leaves behind (results
# table, notes, drift/sync/open-question statuses, counts…): bin/gate-check.sh snapshots
# `declare -p` before and after the evaluation block, and this file keeps exactly the records
# that changed. A hit replays them with `eval` and the script continues into the code that
# follows the evaluation (the board write and the close-out block) exactly as if it had run it.
# The close-out block itself is always produced fresh from the files on disk.
#
# WHEN IT IS VALID — all of these, else the evaluation simply runs (a miss costs nothing but
# the evaluation that would have run anyway; a wrong hit would be a wrong verdict, so every
# doubt is a miss):
#   - same key: stage, absolute project dir, register, the flags that alter a verdict
#     (--strict-protocol, --force-stale, ...), the calendar day, the project's git HEAD and the
#     environment variables a verdict can read (MXTK_*, PATH, ...);
#   - the snapshot is complete (end marker) and replays without error in a trial subshell;
#   - younger than MXTK_GATE_CACHE_TTL_MIN minutes (default 30; 0 turns the cache off);
#   - NOTHING under the project (outside .git, node_modules and the cache itself) and nothing
#     under the toolkit (outside .git) has a modification time later than the moment the
#     cached run STARTED. That is the "key on the project files' state": a changed
#     PROJECT.md, stage artifact, source file, mpr, deleted file (its directory's mtime moves)
#     or a toolkit pull all end the cache. The reference time is backdated two seconds so a
#     coarse-timestamp filesystem cannot hide an edit made in the same second.
#   - CONTENT SIGNATURE (review of #589): the project's file contents, cksum'd, equal what they were
#     when the cached run finished. mtime alone is blind to an overwrite that keeps an old mtime
#     (`cp -p`, `rsync -t`, `tar x`, `unzip`, `touch -d`): a signed triage.md copied over a FAIL
#     one still replayed the cached FAIL. Skipped trees: .git node_modules .mxtk mprcontents
#     deployment theme-cache themesource userlib widgets, *.mpr, and any file over 1 MB (those
#     stay covered by the mtime test). One `find | xargs cksum` pipeline, not a process per file;
#     if it cannot be computed the cache is a miss.
#   - only for a plain stage query or --closeout: never with --adopt, --waive,
#     --ack-protocol (they write the register, so there is nothing to reuse).
#
# Written by bin/gate-check.sh after a stage-requested evaluation, into <project>/.mxtk/ (the
# per-machine, gitignored state directory; created only when the project's .gitignore already
# names it). Opt-out: MXTK_GATE_CACHE_TTL_MIN=0. Sourced by bin/gate-check.sh; no side effects
# on source.

# gc_cache_enabled — are we in a run that may read or write the cache?
gc_cache_enabled() {
  case "${MXTK_GATE_CACHE_TTL_MIN:-30}" in ''|*[!0-9]*|0) return 1 ;; esac
  case "${REQUESTED_STAGE:-}" in P|p|[0-7]) ;; *) return 1 ;; esac
  [ -z "${ADOPT_STAGE:-}" ] && [ -z "${WAIVE_STAGE:-}" ] && [ "${ACK_PROTOCOL:-0}" = "0" ] || return 1
  [ -d "${PROJECT_DIR:-/nonexistent}" ] || return 1
  return 0
}

GC_CACHE_DIR=""
gc_cache_paths() {
  GC_CACHE_DIR="$PROJECT_DIR/.mxtk"
  GC_CACHE_FILE="$GC_CACHE_DIR/gate-cache"
  GC_CACHE_REF="$GC_CACHE_DIR/gate-cache.ref"
  GC_CACHE_REF2="$GC_CACHE_DIR/gate-cache.ref2"
}

# gc_cache_key — sets GC_CKEY, one line.
gc_cache_key() {
  local abs v k head="" hf ref today
  abs="$(cd "$PROJECT_DIR" 2>/dev/null && pwd -P)" || abs="$PROJECT_DIR"
  today="$(date +%F 2>/dev/null)"
  hf="$PROJECT_DIR/.git/HEAD"
  if [ -f "$hf" ]; then
    IFS= read -r head < "$hf" 2>/dev/null || true
    case "$head" in
      "ref: "*) IFS= read -r ref < "$PROJECT_DIR/.git/${head#ref: }" 2>/dev/null || ref="packed"; head="$head@$ref" ;;
    esac
  fi
  GC_CKEY="v2|stage=${REQUESTED_STAGE}|dir=$abs|reg=${REGISTER:-}|strict=${STRICT_PROTOCOL:-0}|force=${FORCE_STALE:-0}|chat=${APPROVED_IN_CHAT:-0}|verbose=${PROTOCOL_VERBOSE:-0}|day=$today|head=$head|tk=${TOOLKIT_DIR:-}"
  # Environment a verdict can read. Names matched by pattern so a new MXTK_ knob needs no edit here.
  for k in $(compgen -e); do
    case "$k" in
      MXTK_GATE_CACHE_*|MXTK_ROWS_UPTO) continue ;;
      MXTK_*|MXCLI*|MX_*|PROJECT_*|CLAUDE_INTERVIEW_MODE|JOURNEY_DIR|PATH|ARTIFACT_TSV|OBLIGATIONS_TSV|ROUTING_TSV|SKILL_ROUTING_TSV|TMPDIR)
        v="${!k}"; GC_CKEY="$GC_CKEY|$k=$v" ;;
    esac
  done
  # A key must be one line.
  GC_CKEY="${GC_CKEY//$'\n'/ }"
}

# gc_cache_sig — sets GC_SIG to a checksum of the names and contents of the files the checks read.
# Returns 1 (=> miss / no cache) if it cannot be computed.
gc_cache_sig() {
  GC_SIG=""
  local s
  s="$(cd "$PROJECT_DIR" 2>/dev/null && LC_ALL=C find . \( -name .git -o -name node_modules -o -name .mxtk -o -name mprcontents -o -name deployment -o -name theme-cache -o -name themesource -o -name userlib -o -name widgets \) -prune -o -type f ! -name '*.mpr' -size -1025k -print0 2>/dev/null | LC_ALL=C sort -z 2>/dev/null | xargs -0 cksum 2>/dev/null | cksum 2>/dev/null)" || return 1
  [ -n "$s" ] || return 1
  GC_SIG="${s// /-}"
}

# gc_cache_clean <ref> <ref2> <own-writes> — true when nothing under the project or the toolkit
# changed since the cached run started, other than the files that run itself wrote (generated
# reports such as analysis/source-sufficiency.html, recorded in <own-writes>, "|"-separated),
# and none of THOSE changed after the run finished (ref2).
gc_cache_clean() {
  local ref="$1" ref2="$2" own="$3" f hit
  local P="$PROJECT_DIR"
  # The cache directory's own mtime moves whenever the cache is rewritten; exclude it (not its siblings).
  while IFS= read -r f; do
    [ -n "$f" ] || continue
    case "|$own|" in *"|$f|"*) ;; *) return 1 ;; esac
  done < <(find -H "$P" \( -name .git -o -name node_modules -o -name 'gate-cache*' \) -prune -o -newer "$ref" ! -path "$P/.mxtk" -print 2>/dev/null)
  hit="$(find -H "$P" \( -name .git -o -name node_modules -o -name 'gate-cache*' \) -prune -o -newer "$ref2" ! -path "$P/.mxtk" -print -quit 2>/dev/null)" || return 1
  [ -z "$hit" ] || return 1
  if [ -n "${TOOLKIT_DIR:-}" ] && [ -d "$TOOLKIT_DIR" ]; then
    hit="$(find "$TOOLKIT_DIR" \( -name .git -o -name node_modules \) -prune -o -newer "$ref" -print -quit 2>/dev/null)" || return 1
    [ -z "$hit" ] || return 1
  fi
  return 0
}

# gc_cache_try — on a valid cache, replays the snapshot into THIS shell and sets GC_CACHE_HIT=1.
# Must be called from the top level of the script (not from a function): `declare` inside a
# function would make the replayed variables local to it.
GC_CACHE_HIT=0
GC_CACHE_SNAPSHOT=""
gc_cache_try() {
  GC_CACHE_HIT=0; GC_CACHE_SNAPSHOT=""
  gc_cache_enabled || return 0
  gc_cache_paths
  [ -f "$GC_CACHE_FILE" ] && [ -f "$GC_CACHE_REF" ] && [ -f "$GC_CACHE_REF2" ] || return 0
  [ -n "$(find "$GC_CACHE_FILE" -mmin "-${MXTK_GATE_CACHE_TTL_MIN:-30}" 2>/dev/null)" ] || return 0
  local all first
  IFS= read -r -d '' all < "$GC_CACHE_FILE" || true
  first="${all%%$'\n'*}"
  gc_cache_key
  [ "$first" = "$GC_CKEY" ] || return 0
  case "$all" in *$'\n# gate-cache-end'*) ;; *) return 0 ;; esac
  GC_CACHE_SNAPSHOT="${all#*$'\n'}"
  local own="${GC_CACHE_SNAPSHOT%%$'\n'*}"
  GC_CACHE_SNAPSHOT="${GC_CACHE_SNAPSHOT#*$'\n'}"
  case "$own" in "# own-writes:"*) own="${own#\# own-writes:}" ;; *) return 0 ;; esac
  local sig="${GC_CACHE_SNAPSHOT%%$'\n'*}"
  GC_CACHE_SNAPSHOT="${GC_CACHE_SNAPSHOT#*$'\n'}"
  case "$sig" in "# sig:"*) sig="${sig#\# sig:}" ;; *) return 0 ;; esac
  gc_cache_clean "$GC_CACHE_REF" "$GC_CACHE_REF2" "$own" || return 0
  gc_cache_sig && [ "$GC_SIG" = "$sig" ] || return 0
  # Trial replay in a subshell: a snapshot that does not replay cleanly must not half-apply.
  ( eval "$GC_CACHE_SNAPSHOT" ) >/dev/null 2>&1 || return 0
  GC_CACHE_HIT=1
}

# gc_cache_begin — call just BEFORE the evaluation block runs (a miss). Takes the reference
# time and the "before" variable dump.
GC_SNAP_ON=0; GC_SNAP_BEFORE=""; GC_BKEY=""
gc_cache_begin() {
  GC_SNAP_ON=0
  gc_cache_enabled || return 0
  gc_cache_paths
  if [ ! -d "$GC_CACHE_DIR" ]; then
    grep -qsE '^/?\.mxtk/?[[:space:]]*$' "$PROJECT_DIR/.gitignore" 2>/dev/null || return 0
    mkdir -p "$GC_CACHE_DIR" 2>/dev/null || return 0
  fi
  local ts
  ts="$(TZ=UTC date -u -d '2 seconds ago' +%Y%m%d%H%M.%S 2>/dev/null || TZ=UTC date -u -v-2S +%Y%m%d%H%M.%S 2>/dev/null)" || return 0
  [ -n "$ts" ] || return 0
  GC_SNAP_BEFORE="$(mktemp "${TMPDIR:-/tmp}/gate-cache-before.XXXXXX" 2>/dev/null)" || return 0
  TZ=UTC touch -t "$ts" "$GC_CACHE_REF.new" 2>/dev/null || { rm -f "$GC_SNAP_BEFORE"; return 0; }
  # The key is taken HERE, before the evaluation exports anything of its own (MXTK_ROWS_UPTO...),
  # so the key a later --closeout computes at the same point matches.
  gc_cache_key; GC_BKEY="$GC_CKEY"
  declare -p > "$GC_SNAP_BEFORE" 2>/dev/null
  GC_SNAP_ON=1
}

# gc_cache_end — call just AFTER the evaluation block. Writes the cache from the variables that
# changed. Never fails the run; any trouble leaves no cache (the safe state).
gc_cache_end() {
  [ "$GC_SNAP_ON" = "1" ] || return 0
  GC_SNAP_ON=0
  local after out
  after="$(mktemp "${TMPDIR:-/tmp}/gate-cache-after.XXXXXX" 2>/dev/null)" || { rm -f "$GC_SNAP_BEFORE" "$GC_CACHE_REF.new"; return 0; }
  out="$GC_CACHE_FILE.new"
  declare -p > "$after" 2>/dev/null
  local own="" f
  gc_cache_sig || { rm -f "$GC_SNAP_BEFORE" "$after" "$GC_CACHE_REF.new"; return 0; }
  while IFS= read -r f; do own="$own|$f"; done < <(find -H "$PROJECT_DIR" \( -name .git -o -name node_modules -o -name 'gate-cache*' \) -prune -o -newer "$GC_CACHE_REF.new" ! -path "$PROJECT_DIR/.mxtk" -print 2>/dev/null)
  {
    printf '%s\n' "$GC_BKEY"
    printf '# own-writes:%s\n' "$own"
    printf '# sig:%s\n' "$GC_SIG"
    awk '
      function flush() {
        if (name != "") {
          if (pass == 1) before[name] = rec
          else if (flags !~ /r/ && name !~ skip && (!(name in before) || before[name] != rec)) print rec
        }
        name = ""; rec = ""
      }
      FNR == 1 { flush(); pass++ }
      /^declare -/ {
        flush()
        split($0, a, " "); flags = a[2]; name = a[3]; sub(/=.*/, "", name)
        rec = $0; next
      }
      { if (name != "") rec = rec "\n" $0 }
      END { flush() }
    ' skip='^(BASH|FUNCNAME$|LINENO$|SECONDS$|RANDOM$|SRANDOM$|EPOCH|PIPESTATUS$|_$|PPID$|UID$|EUID$|GROUPS$|SHLVL$|PWD$|OLDPWD$|COLUMNS$|LINES$|IFS$|REPLY$|OPTIND$|OPTARG$|DIRSTACK$|HISTCMD$|COMP|GC_C|GC_SNAP|GC_SIG|GC_FETCH)' \
      "$GC_SNAP_BEFORE" "$after"
    printf '# gate-cache-end\n'
  } > "$out" 2>/dev/null
  rm -f "$GC_SNAP_BEFORE" "$after"
  # Publish: ref first (its mtime is the reference), then the payload, atomically by rename.
  : > "$GC_CACHE_REF2" 2>/dev/null
  if [ -s "$out" ] && mv -f "$GC_CACHE_REF.new" "$GC_CACHE_REF" 2>/dev/null && mv -f "$out" "$GC_CACHE_FILE" 2>/dev/null; then
    return 0
  fi
  rm -f "$out" "$GC_CACHE_REF.new" "$GC_CACHE_FILE" "$GC_CACHE_REF" "$GC_CACHE_REF2" 2>/dev/null
  return 0
}

# ---------------------------------------------------------------------------------------------
# Stage-4 coverage cache (#686 speed audit). stage4_coverage runs coverage-preflight.sh once per
# module ledger on EVERY gate-check round — ~25 s of a Stage 5+ query on a field project — to
# re-derive a verdict whose inputs rarely change between rounds. The whole-evaluation cache
# above cannot help: during a build something in the project changes every round.
#
# So this one is keyed on exactly what the measurement reads, by CONTENT, never by mtime:
#   - every file under <project>/architecture/ (ledgers in all four shapes, build plans, briefs:
#     a superset of what preflight reads, so no ledger shape can be missed);
#   - every BRD where coverage-preflight.sh or discover-brds.sh looks
#     (analysis/*/brd, analysis/*/knowledge-base/brd, analysis/knowledge-base/brd, knowledge-base/brd);
#   - the toolkit code that produces the verdict (preflight, coverage-check, _common, _claims,
#     gate-check, this file, discover-brds), so a toolkit pull is a miss;
#   - the absolute project dir and the environment the measurement reads (COVERAGE_ENGINE,
#     LEDGER_FILE, BRD_FILE, COVERAGE_CHECK_CAP, PATH); the two env files mxtk_load_env reads
#     (.claude/toolkit.env, ~/.mxcli-toolkit.env); and the CONTENT of whatever BRD_FILE,
#     LEDGER_FILE or COVERAGE_ENGINE points at, from either source, wherever it lives;
#   - symlinks are followed (find -L), so a linked architecture/ or ledger is hashed by content.
# `cksum` prints each file's path, size and CRC, so an edit, an overwrite that keeps the old mtime
# (cp -p, touch -d), an added file and a deleted one all change the key. The signature is taken
# before AND after the measurement and the result is stored only when both match, so an edit
# made while preflight ran is never stored under the old key. Any failure to compute it is a
# miss, never a hit. File: <project>/.mxtk/gate-cache-s4cov (the name keeps it out of the
# whole-evaluation cache's freshness scan); written only where gc_cache_begin would write.
# Opt-out: MXTK_S4COV_CACHE=0, or MXTK_GATE_CACHE_TTL_MIN=0 (turns every gate cache off).
# ---------------------------------------------------------------------------------------------

# gc_s4cov_enabled — may this run read/write the stage-4 coverage cache? Sets GC_S4_FILE.
gc_s4cov_enabled() {
  GC_S4_FILE=""
  [ "${MXTK_S4COV_CACHE:-1}" = "0" ] && return 1
  [ "${MXTK_GATE_CACHE_TTL_MIN:-30}" = "0" ] && return 1
  [ -d "${PROJECT_DIR:-/nonexistent}" ] || return 1
  if [ ! -d "$PROJECT_DIR/.mxtk" ]; then
    grep -qsE '^/?\.mxtk/?[[:space:]]*$' "$PROJECT_DIR/.gitignore" 2>/dev/null || return 1
  fi
  GC_S4_FILE="$PROJECT_DIR/.mxtk/gate-cache-s4cov"
}

# gc_s4cov_values — every candidate value of BRD_FILE / LEDGER_FILE / COVERAGE_ENGINE, one per
# line: the shell's, and each such line of both env files mxtk_load_env reads. A shadowed value is
# listed too (over-inclusive is a miss at worst, never a stale hit).
gc_s4cov_values() {
  local v k f line
  printf '%s\n' "${BRD_FILE:-}" "${LEDGER_FILE:-}" "${COVERAGE_ENGINE:-}"
  for f in "$PROJECT_DIR/.claude/toolkit.env" "${HOME:-/nonexistent}/.mxcli-toolkit.env"; do
    [ -f "$f" ] || continue
    while IFS= read -r line || [ -n "$line" ]; do
      line="${line%$'\r'}"
      case "$line" in *=*) ;; *) continue ;; esac
      k="${line%%=*}"; k="${k#"${k%%[![:space:]]*}"}"; k="${k#export}"; k="${k//[[:space:]]/}"
      case "$k" in BRD_FILE|LEDGER_FILE|COVERAGE_ENGINE) ;; *) continue ;; esac
      v="${line#*=}"; v="${v#"${v%%[![:space:]]*}"}"; v="${v%"${v##*[![:space:]]}"}"
      case "$v" in \"*\") v="${v#\"}"; v="${v%\"}" ;; \'*\') v="${v#\'}"; v="${v%\'}" ;; esac
      printf '%s\n' "$v"
    done < "$f"
  done
}

# gc_s4cov_resolve <value> — prints every existing file or directory it may name, or returns 1.
# A Windows path (C:\x, C:/x — pasted as-is into toolkit.env, which _common.sh allows) is
# normalised first: `cygpath -u` where Git Bash has it, else X:\ / X:/ -> /x/ (mxtk_posix_path's
# rule). A relative value is tried as given and against the project dir.
gc_s4cov_resolve() {
  local v="$1" u c
  case "$v" in
    [A-Za-z]:*|*\\*)
      u=""
      command -v cygpath >/dev/null 2>&1 && u="$(cygpath -u -- "$v" 2>/dev/null)"
      if [ -z "$u" ]; then
        u="$v"
        case "$u" in [A-Za-z]:*) u="/$(printf '%s' "${u%%:*}" | tr '[:upper:]' '[:lower:]')${u#*:}" ;; esac
        u="${u//\\//}"
      fi
      v="$u" ;;
  esac
  # EVERY existing candidate is printed, not the first: the measurement runs inside the project
  # (preflight reads the value from there), while this runs from gate-check's cwd, so a decoy
  # copy beside the cwd must not stand in for the project's file (re-review of #715).
  local hit=1
  for c in "$v" "$PROJECT_DIR/$v"; do
    { [ -f "$c" ] || [ -d "$c" ]; } && { printf '%s\n' "$c"; hit=0; }
  done
  return $hit
}

# gc_s4cov_pointed — NUL-separated files that BRD_FILE / LEDGER_FILE / COVERAGE_ENGINE point at,
# wherever they live; a directory (a per-BRD ledger dir) contributes every file under it.
# Returns 1 when any value names nothing that exists: then the key is not computed and nothing is
# cached (review of #715 — hashing only the PATH of an unresolvable file let a Windows-style
# value replay a stale PASS after the file it really meant was edited).
gc_s4cov_pointed() {
  local v r out=""
  while IFS= read -r v; do
    [ -n "$v" ] || continue
    r="$(gc_s4cov_resolve "$v")" || return 1
    out="$out$r"$'\n'
  done < <(gc_s4cov_values)
  printf '%s' "$out" | while IFS= read -r r; do
    [ -n "$r" ] || continue
    if [ -d "$r" ]; then find -L "$r" -type f -print0 2>/dev/null; else printf '%s\0' "$r"; fi
  done
}

# gc_s4cov_key <architecture-dir> — sets GC_S4_KEY (one line); returns 1 if it cannot be computed.
# find -L: a symlinked architecture/ or ledger is hashed by its target's content (review of #715:
# without it both replayed a stale PASS). The two env files are hashed (they can set the keys the
# measurement reads), and so are the files those keys point at — a path in the key is not enough.
gc_s4cov_key() {
  local arch="$1" abs s f
  GC_S4_KEY=""
  abs="$(cd "$PROJECT_DIR" 2>/dev/null && pwd -P)" || return 1
  gc_s4cov_pointed >/dev/null || return 1
  s="$( {
          [ -d "$arch" ] && find -L "$arch" -type f -print0 2>/dev/null
          for f in "$PROJECT_DIR"/analysis/*/brd/*.brd.json "$PROJECT_DIR"/analysis/*/knowledge-base/brd/*.brd.json \
                   "$PROJECT_DIR"/analysis/knowledge-base/brd/*.brd.json "$PROJECT_DIR"/knowledge-base/brd/*.brd.json \
                   "$PROJECT_DIR"/.claude/toolkit.env "${HOME:-/nonexistent}"/.mxcli-toolkit.env \
                   "$TOOLKIT_DIR"/project-bin/coverage-preflight.sh "$TOOLKIT_DIR"/project-bin/_common.sh \
                   "$TOOLKIT_DIR"/project-bin/_claims.sh "$TOOLKIT_DIR"/bin/coverage-check.sh \
                   "$TOOLKIT_DIR"/bin/gate-check.sh "$TOOLKIT_DIR"/bin/lib/gate-cache.sh \
                   "$TOOLKIT_DIR"/bin/lib/discover-brds.sh; do
            [ -f "$f" ] && printf '%s\0' "$f"
          done
          gc_s4cov_pointed
        } | LC_ALL=C sort -zu | xargs -0 cksum 2>/dev/null | cksum 2>/dev/null )" || return 1
  [ -n "$s" ] || return 1
  GC_S4_KEY="s4cov-v2|dir=$abs|arch=$arch|sig=${s// /-}|engine=${COVERAGE_ENGINE:-}|ledger=${LEDGER_FILE:-}|brd=${BRD_FILE:-}|cap=${COVERAGE_CHECK_CAP:-}|path=${PATH:-}"
  GC_S4_KEY="${GC_S4_KEY//$'\n'/ }"
}

# gc_s4cov_get — on a hit prints the cached result (may be empty) and returns 0; else returns 1.
# Needs GC_S4_FILE and GC_S4_KEY.
gc_s4cov_get() {
  local all
  [ -n "${GC_S4_FILE:-}" ] && [ -n "${GC_S4_KEY:-}" ] && [ -f "$GC_S4_FILE" ] || return 1
  IFS= read -r -d '' all < "$GC_S4_FILE" || true
  [ "${all%%$'\n'*}" = "$GC_S4_KEY" ] || return 1
  case "$all" in *$'\n'"# s4cov-end"*) ;; *) return 1 ;; esac
  all="${all#*$'\n'}"; all="${all%# s4cov-end*}"; all="${all%$'\n'}"
  printf '%s' "$all"
  [ -n "$all" ] && printf '\n'
  return 0
}

# gc_s4cov_put <architecture-dir> <result> — stores <result> under GC_S4_KEY, but only when the
# inputs still have that key (nothing changed while the measurement ran). Never fails the run.
gc_s4cov_put() {
  local arch="$1" res="$2" before="${GC_S4_KEY:-}" tmp
  [ -n "${GC_S4_FILE:-}" ] && [ -n "$before" ] || return 0
  gc_s4cov_key "$arch" || return 0
  [ "$GC_S4_KEY" = "$before" ] || { rm -f "$GC_S4_FILE" 2>/dev/null; return 0; }
  mkdir -p "$PROJECT_DIR/.mxtk" 2>/dev/null || return 0
  tmp="$GC_S4_FILE.new.$$"
  { printf '%s\n' "$GC_S4_KEY"; [ -n "$res" ] && printf '%s\n' "$res"; printf '# s4cov-end\n'; } > "$tmp" 2>/dev/null \
    && mv -f "$tmp" "$GC_S4_FILE" 2>/dev/null || rm -f "$tmp" 2>/dev/null
  return 0
}
