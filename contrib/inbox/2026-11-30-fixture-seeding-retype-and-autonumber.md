# Two more SQL seeding traps: re-typing an existing object, and a NULL AutoNumber

**From:** company field runs (anonymised), via a company brain
**Date:** 2026-11-30
**Kind:** learning
**Field evidence:** one app, one run, Mendix 10.24, 2026-11-18, PostgreSQL seed: a user "re-typed" to a specialisation in SQL kept failing pages with a quoted `Reference … only accepts ids of type …` error until a new object was minted; a NULL AutoNumber surfaced only as `[big.js] Invalid number` in the browser console.
**Proposed target:** `skills/fixture-seeding.md`, table "Generic traps, with the exact symptom" (:173-188), two new rows.

---

## What changes

```diff
 | Specialization seeded in its own table only | `insert into hr$manager` alone: … set `submetaobjectname` on each parent row to the specialization's name |
+| Existing object "re-typed" to a specialization in SQL (`submetaobjectname` changed, a specialization row added for an existing `system$user`) | The id still encodes the old entity: `id >> 48` is its `short_id` in `mendixsystem$entityidentifier`. Pages then fail with `Reference '<Module.Assoc>' only accepts ids of type '<Module.User>' (Id … objectType=System.User entityID=<n>)`; a restart does not help. Insert a NEW object with an id minted from the specialization's `short_id` (one row per table in the chain, roles/language/timezone links copied), keep the sequence well ahead of ids the running runtime has reserved, and sign in as that object |
+| AutoNumber column left out of the insert | The column stays NULL. No server error; the browser logs `[big.js] Invalid number` (via mobx) when a page shows that object. Set every AutoNumber column in a SQL seed, from a value past the highest the app has issued |
 | Calculated attribute in the insert | `column "fullname" does not exist`: … |
```

## Field evidence

App A, Mendix 10.24, 2026-11-18, PostgreSQL seed written as a Python script.

- Re-typing: the runtime admin's id `>> 48` gave `266` = `System.User`. The seed set
  `submetaobjectname = 'ModuleA.User'` and added a `modulea$user` row; the home page
  still failed with `Reference 'ModuleB.Widget_User' only accepts ids of type
  'ModuleA.User' (Id ... objectType=System.User entityID=266)`. A new user minted as
  `(short_id_of_specialization << 48) | (seq << 7)`, with the sequence +1,000,000 ahead and the
  `system$user` columns (password hash included), `system$userroles`, language and timezone links
  copied from the admin, signed in and the page loaded.
- AutoNumber: seeded `ModuleA.EntityX` rows without their AutoNumber column raised
  `[mobx] ... Error: [big.js] Invalid number` in the console on a page showing them, nothing in the
  runtime log. An object the app created itself did not raise it. Found by tagging console errors
  per journey step.

One app, one Mendix version; the id layout is the documented one the skill already uses.

## The bad output it prevents

A seed that "fixes" a user's type and leaves every page that follows a specialization association
broken, or a page that fails only in the browser console while the runtime log stays clean.
