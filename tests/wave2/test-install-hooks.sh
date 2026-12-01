#!/usr/bin/env bash
# Usage: bash test-install-hooks.sh [path-to-install-hooks.sh]
set -u
INSTALLER="${1:-$(cd "$(dirname "$0")/../.." && pwd)/bin/install-hooks.sh}"
WORK="$(mktemp -d "${TMPDIR:-/tmp}/install-hooks.XXXXXX")" || exit 1
trap 'rm -rf "$WORK"' EXIT
FAIL=0
check() {
  if [ "$1" -eq 0 ]; then echo "  ok    $2"; else echo "  FAIL  $2"; FAIL=$((FAIL + 1)); fi
}

# Framework path: delegate hook management to pre-commit and install both stages.
R="$WORK/framework"
mkdir -p "$R/bin" "$R/fakebin"
cp "$INSTALLER" "$R/bin/install-hooks.sh"
: > "$R/.pre-commit-config.yaml"
: > "$R/.leakguard-deny"
git -C "$R" init -q
cat > "$R/fakebin/pre-commit" <<'STUB'
#!/usr/bin/env bash
printf '%s\n' "$*" >> "$PRECOMMIT_CALLS"
STUB
chmod +x "$R/fakebin/pre-commit"
PRECOMMIT_CALLS="$R/calls" PATH="$R/fakebin:$PATH" bash "$R/bin/install-hooks.sh" >/dev/null 2>&1
rc=$?
check "$rc" "framework installer succeeds"
grep -q -- '--hook-type pre-commit --hook-type pre-push' "$R/calls"
check "$?" "framework installs both Git hook stages"

# Fallback path: no pre-commit executable; install runnable shell hooks in .git/hooks.
R="$WORK/fallback"
mkdir -p "$R/bin" "$R/emptybin"
cp "$INSTALLER" "$R/bin/install-hooks.sh"
: > "$R/.leakguard-deny"
printf '#!/usr/bin/env bash\nexit 0\n' > "$R/bin/check-no-client-data.sh"
printf '#!/usr/bin/env bash\nexit 0\n' > "$R/bin/check-docs-numbering.sh"
chmod +x "$R/bin/check-no-client-data.sh" "$R/bin/check-docs-numbering.sh"
git -C "$R" init -q
PATH="$R/emptybin" /bin/bash "$R/bin/install-hooks.sh" >/dev/null 2>&1
rc=$?
check "$rc" "fallback installer succeeds without pre-commit"
[ -x "$R/.git/hooks/pre-commit" ] && [ -x "$R/.git/hooks/pre-push" ]
check "$?" "fallback installs executable pre-commit and pre-push hooks"

[ "$FAIL" -eq 0 ] || exit 1
echo "PASS: install-hooks framework and fallback paths"
