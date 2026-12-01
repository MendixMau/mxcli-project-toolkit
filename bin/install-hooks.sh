#!/usr/bin/env bash
# install-hooks.sh — install the repo's guards as pre-commit/pre-push hooks.
# Run once per clone: bin/install-hooks.sh
#
# When the pre-commit framework is installed, its versioned config is the source
# of truth. Without it, install equivalent plain Git hooks so contributors do
# not need a new dependency just to keep the existing guards.
set -eu
root="$(git rev-parse --show-toplevel)"
hooks="$(git -C "$root" rev-parse --git-path hooks)"
case "$hooks" in /*) ;; *) hooks="$root/$hooks" ;; esac

if command -v pre-commit >/dev/null 2>&1 && [ -f "$root/.pre-commit-config.yaml" ]; then
  (cd "$root" && pre-commit install --install-hooks --hook-type pre-commit --hook-type pre-push)
  echo "✅ pre-commit and pre-push hooks installed with pre-commit"
else
  mkdir -p "$hooks"
  for stage in pre-commit pre-push; do
    hook="$hooks/$stage"
    cat > "$hook" <<'HOOK'
#!/usr/bin/env bash
root="$(git rev-parse --show-toplevel)"
"$root/bin/check-no-client-data.sh" || exit 1
if [ -x "$root/bin/check-docs-numbering.sh" ]; then
  "$root/bin/check-docs-numbering.sh" || exit 1
fi
exit 0
HOOK
    chmod +x "$hook"
    echo "✅ $stage hook installed -> $hook"
  done
  echo "   (install pre-commit and re-run this script to use .pre-commit-config.yaml)"
fi

if [ ! -f "$root/.leakguard-deny" ]; then
  echo
  echo "⚠️  No .leakguard-deny in this clone — name checks require LEAKGUARD_DENY or"
  echo "   LEAKGUARD_ALLOW_NO_DENYLIST=1; see the header of bin/check-no-client-data.sh."
fi
