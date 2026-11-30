# `bin/sync-project.sh` overwrites an agent stub whose "Project-specific gotchas" were filled in

**From:** company field runs (anonymised), via a company brain
**Date:** 2026-11-30
**Kind:** bug (toolkit script) + untested patch
**Field evidence:** one app, 2026-11-18: after `bin/sync-project.sh`, `.claude/agents/gate-agent.md` read `{{PROJECT_SPECIFIC_GOTCHAS}}` where an earlier run had written five project gotchas; the cause is read from the code, not reproduced.
**Proposed target:** `bin/sync-project.sh` (`is_pure_stub()` at :119-123 and its call in section 2, "Agent stubs", at :372).

---

## What changes

`is_pure_stub()` (:119-123) calls a file a pure stub when it carries `STUB GENERATED` and **any**
`{{…}}` placeholder is left. `agents/gate-agent.md` has several (`{{MODEL_CHECK_COMMAND}}`,
`{{COMPILE_GATE_COMMAND}}`, `{{LINT_COMMAND}}`, `{{PROJECT_SPECIFIC_GOTCHAS}}`), so a stub with
the gotchas filled and one other slot still open tests pure and is replaced wholesale. The call
at :372 has no dirty-file guard.

Proposed: a stub is pure only if every placeholder of its template is still unfilled, and (as
section 1 already does for `triage.md`) a stub with uncommitted changes is never refreshed.
Untested patch — run the sync tests before merging:

```diff
 is_pure_stub() {
-  local f="$1"
+  local f="$1" src="$2" p
   grep -q "STUB GENERATED" "$f" || return 1
-  grep -q -- '{{[A-Z_]*[^}]*}}' <<<"$(sed 's/{{DOUBLE_BRACE}}//g' "$f")"
+  # Pure only while EVERY template slot is still open; one filled slot means a person worked on it.
+  for p in $(grep -o '{{[A-Z_][A-Z_]*}}' "$src" | grep -v -e '{{DOUBLE_BRACE}}' -e '{{PROJECT}}' | sort -u); do
+    grep -qF -- "$p" "$f" || return 1
+  done
+  if git -C "$(dirname "$f")" rev-parse --git-dir >/dev/null 2>&1 \
+     && [ -n "$(git -C "$(dirname "$f")" status --porcelain -- "$f" 2>/dev/null)" ]; then
+    return 1
+  fi
 }
@@
-    elif is_pure_stub "$dst"; then
+    elif is_pure_stub "$dst" "$src"; then
```

## Field evidence

App A, an unattended continuation run, 2026-11-18. After `bin/sync-project.sh`,
`.claude/agents/gate-agent.md` read `{{PROJECT_SPECIFIC_GOTCHAS}}` where the earlier run had
written five project gotchas; restored with `git checkout -- .claude/agents/gate-agent.md`. The
sync ran right after a stash and a merge of the earlier task's branch. Which slot was still open
is not recorded, so the cause above is read from the code, not reproduced.

Repro to run first: fill only `{{PROJECT_SPECIFIC_GOTCHAS}}` in a scaffolded `gate-agent.md`,
commit, run `bin/sync-project.sh`, check `git diff .claude/agents/`.

## The bad output it prevents

A gate agent that silently loses the project's known traps after a toolkit sync, and repeats the
failures those gotchas were written to stop.
