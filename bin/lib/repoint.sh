# repoint.sh — find and rewrite a project's references to a DIFFERENT toolkit checkout (#996 D2).
# Source, do not execute.
#
# WHY. A project's CLAUDE.local.md and .claude/settings*.json carry the absolute toolkit root
# (the "Toolkit root" row; hook commands and allow rules). init-project.sh re-run from another
# clone keeps every one of them on the old root ("Skip: CLAUDE.local.md already exists"), so the
# session reads skills from, and runs hooks out of, a checkout nobody updates. Nothing said so.
#
# CONTRACT. The OLD root is read from the CLAUDE.local.md "| Toolkit root | `<path>` |" row —
# the one place init/sync write it — never guessed from hook text (a project's own bin/exec.sh
# looks just like the toolkit's). Rewriting replaces that exact path, at a path boundary (the
# next character is not a name character, so /a/tk never touches /a/tk2), in CLAUDE.local.md,
# .claude/settings.json and .claude/settings.local.json. Nothing else in those files changes.
# Needs $PY (portable.sh) only when it rewrites.
#
#   mxtk_toolkit_root_in_project <project>        -> prints the recorded root; 1 if none
#   mxtk_repoint_check <project> <new-root>       -> prints the old root if it differs; 0 = differs
#   mxtk_repoint_apply <project> <old> <new>      -> rewrites, prints one "Repointed:" line per file

mxtk_toolkit_root_in_project() {
  [ -f "$1/CLAUDE.local.md" ] || return 1
  _rp="$(sed -n 's/^|[[:space:]]*Toolkit root[[:space:]]*|[[:space:]]*`\([^`]*\)`.*/\1/p' "$1/CLAUDE.local.md" | head -1)"
  [ -n "$_rp" ] || return 1
  printf '%s\n' "$_rp"
}

mxtk_repoint_check() {
  _rp_old="$(mxtk_toolkit_root_in_project "$1")" || return 1
  [ "$_rp_old" != "$2" ] || return 1
  printf '%s\n' "$_rp_old"
}

_RP_PYSRC=""
IFS= read -r -d '' _RP_PYSRC <<'PY' || true
import re, sys
f, old, new = sys.argv[1:4]
data = open(f, 'rb').read().decode('utf-8')
# JSON files may hold the path with escaped backslashes (Windows); match the raw and the escaped form.
pairs = [(old, new)]
if '\\' in old:
    pairs.append((old.replace('\\', '\\\\'), new.replace('\\', '\\\\')))
n = 0
for o, w in pairs:
    pat = re.compile(r'(?<![A-Za-z0-9_.-])' + re.escape(o) + r'(?![A-Za-z0-9_.-])')
    data, k = pat.subn(lambda m: w, data)
    n += k
if n:
    open(f, 'wb').write(data.encode('utf-8'))
print(n)
PY

mxtk_repoint_apply() {
  _rp_proj="$1"; _rp_o="$2"; _rp_n="$3"
  for _rp_f in "$_rp_proj/CLAUDE.local.md" "$_rp_proj/.claude/settings.json" "$_rp_proj/.claude/settings.local.json"; do
    [ -f "$_rp_f" ] || continue
    _rp_n_hits="$("$PY" -c "$_RP_PYSRC" "$_rp_f" "$_rp_o" "$_rp_n")"
    [ "${_rp_n_hits:-0}" -gt 0 ] && echo "Repointed: ${_rp_f#$_rp_proj/} ($_rp_n_hits reference(s): $_rp_o -> $_rp_n)"
  done
}
