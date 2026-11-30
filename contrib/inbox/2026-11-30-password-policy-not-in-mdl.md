# The project password policy cannot be written in MDL

**From:** company field runs (anonymised), via a company brain
**Date:** 2026-11-30
**Kind:** learning (MDL cannot express)
**Field evidence:** one app, mxcli v0.32.0, 2026-11-16: `SHOW PROJECT SECURITY` prints the password policy, `mxcli syntax security.project-security` lists no property for it; mxcli source (main, 2026-11-30) confirms there is no write path.
**Proposed target:** `skills/learned-mdl-cannot-express.md` (a new row).

---

## What changes

```diff
+| The project **password policy** (minimum length, character classes) | `SHOW PROJECT SECURITY` prints it; MDL has no property to set it (mxcli v0.32.0, still true on main 2026-11-30) | ⚠️ Studio Pro step: plan it as manual, e.g. to resolve SEC002 / Sigrid CWE-521 |
```

## Field evidence

App A, mxcli v0.32.0, 2026-11-16. `SHOW PROJECT SECURITY` prints the password policy;
`mxcli syntax security.project-security` lists no property for it.

`skills/retesting-learned-rules.md` says `mxcli syntax` is not the grammar, so the field run alone
was documentation evidence. Reading mxcli source (origin/main, 2026-11-30) closes that gap: the
MDL grammar and visitor have no password-policy property, and `PasswordPolicy` is only read
(`mdl/executor/cmd_security.go:46-52`, for SHOW) or used to validate
(`mdl/executor/cmd_security_write.go:1486`), never written.

Not yet run: an exec probe on a scratch copy (`alter project security` with a password-policy
property, then `SHOW PROJECT SECURITY`). From the source it should fail at parse time.

## The bad output it prevents

A plan that promises a scripted SEC002 / CWE-521 fix and then stalls at build time.
