# SQL seeding: associations stored in a junction table, the id layout, and a restart after seeding

**From:** company field runs (anonymised), via a company brain
**Date:** 2026-11-30
**Kind:** learning
**Field evidence:** one app, one run, Mendix 11.12.2, 2026-11-16: specialisations seeded with their junction-table associations were read correctly by live anonymous-access probes after an app restart.
**Proposed target:** `skills/fixture-seeding.md` — the "Which association hangs a child on a page?" row (:77, which says to seed the association "in the table where it is stored" but not how to tell), and a new row beside "Specialization seeded in its own table only" in "Generic traps, with the exact symptom".

---

## What changes

The skill already says to insert one row per table in the inheritance chain, with one id minted
from the specialisation's `short_id` and `submetaobjectname` set on the parent rows, and (:77) to
seed an association where it is stored. It does not say how to tell a junction-table association
from a column one. Add:

```diff
+| Association seeded as a column when it is stored in a junction table | the link is missing at runtime. Read the association's `storage_format` first: `2` means a junction table, so insert the (parent id, child id) pair there, not a column on either entity table. The object id is `short_id << 48 \| seq << 7`, using the specialisation's `short_id`. Restart the app after seeding so the runtime does not serve what it cached. Keep seeds idempotent: fixed sequences, delete then insert |
```

## Field evidence

App A, Mendix 11.12.2, 2026-11-16. Specialisations of `ModuleA.EntityX` were seeded this way, with
junction-table associations, for anonymous-access probes. After a restart, live probes (signed out,
reading what the anonymous role can retrieve) read the seeded rows correctly. The seed was an
idempotent SQL file (fixed sequences, delete-then-insert) kept with the app's e2e tests. Seen on
one app only.

The "restart after seeding" clause is what that run did; whether it is needed in every case
(runtime caching) is a hypothesis, not isolated.

## The bad output it prevents

Seeded links that the runtime never sees: an empty association reads as an access-rule or
datasource defect.
