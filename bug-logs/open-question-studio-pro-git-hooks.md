# Open question: does Studio Pro run git hooks?

**Status:** untested (2026-12-01).

The project hooks (`project-bin/install-project-hooks.sh`) refuse an unverified model commit and
write the revision note after a commit. That only holds for commits made through a git that runs
hooks. Studio Pro commits through libgit2 (`LibGit2RepositoryProvider`, see
`skills/mpr-corruption-and-sp-load-errors.md`), and libgit2 runs no hooks by itself, so a Studio Pro
commit or push probably skips them all, plain or pre-commit. Nobody has checked.

**To settle it:** in a scratch project with the hooks installed, add a line to `.git/hooks/pre-commit`
and `.git/hooks/post-commit` that appends to a file outside the repo, commit and push from Studio Pro,
and see whether the file grew. Record the Studio Pro version and the result here.
