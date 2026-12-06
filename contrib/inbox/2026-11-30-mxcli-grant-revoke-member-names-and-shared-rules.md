# Two access-script deltas: unqualified association members in GRANT, and REVOKE on a shared rule

**From:** company field runs (anonymised), via a company brain
**Date:** 2026-11-30
**Kind:** learning
**Field evidence:** one app, one run, mxcli v0.32.0, 2026-11-16: a qualified association in a GRANT member list failed `check` with the parse error quoted below, and `mxcli diff` showed a REVOKE of one role from a shared rule leaving the other role's rule intact (diff output only, not after an exec).
**Proposed target:** `skills/mdl-deltas-card.md` (two rows beside row 14 at :21, kind `access`; row 14 is all the card has on this today) and, through it, `skills/generated/rules-access.md` (re-render with `bin/mdl-rules.sh --render`).

---

## What changes

1. **GRANT member lists name associations unqualified.** Row P on the card says to qualify every
   association step in an *expression*. In a GRANT member list it is the other way round. Write
   `GRANT READ (…, Author) ON ENTITY ModuleA.EntityX …`, not `ModuleA.Author`. DESCRIBE prints the
   members unqualified too.
2. **`REVOKE` on a rule shared by several roles removes only that role.**
   `REVOKE ALL ON ENTITY X FROM Mod.RoleA`, on a rule that RoleA shares with RoleB, takes RoleA
   off the rule and leaves RoleB's rule as it was. A following `GRANT … WHERE […]` for RoleA adds a
   separate rule. So the revoke-then-grant pattern of row 14 is safe for the other roles on a
   shared rule. Preview it with `mxcli diff` (row 23), which is read-only and prints DESCRIBE
   before and after for each unit. That makes it usable in plan phases where exec is not allowed.

Proposed rows:

```diff
 | 14 | Narrow an existing entity grant | `revoke`, then `grant` the narrower set | `Unchanged entity access: M.E (M.Role)`; wider rights survive | access |
+| 14b | Revoke one role from a rule other roles share | `revoke … from M.RoleA` takes only RoleA off; the next `grant … where […]` adds its own rule. Preview with `mxcli diff` | — (other roles' access is kept; seen in diff output) | access |
+| P2 | Name an association in a `grant` member list | Unqualified: `(…, Author)`, as DESCRIBE prints it | `extraneous input '.' expecting {',', ')'}` at `check` | access |
```

## Field evidence

App A, mxcli v0.32.0, 2026-11-16:

- `GRANT READ (…, ModuleA.Author) ON ENTITY ModuleA.EntityX …` → `mxcli check`:
  `line 7:188 extraneous input '.' expecting {',', ')'}`. The same line with `Author` passes.
- `./mxcli diff script.mdl -p App.mpr` on `ModuleA.EntityY` and `ModuleA.EntityZ`: the
  REVOKE of one role from a shared rule left the other role's rule in the after-DESCRIBE. The
  following GRANT … WHERE showed as a new, separate rule. Seen in diff output only, not after an
  exec — confirm with an exec before the row claims more than "diff shows".

## The bad output it prevents

A first `check` failure on every access script that copies the qualified association style from
expressions. Also an agent that avoids REVOKE on shared rules, or rewrites every role's rule,
because it expects the revoke to remove the other roles' access too.
