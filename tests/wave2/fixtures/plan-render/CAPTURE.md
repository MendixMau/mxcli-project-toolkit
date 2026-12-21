# plan-render fixtures: captured, not hand-written

These files were captured verbatim on 2026-12-16 from two fork field builds, by the
fork's own `bin/plan-render.sh` work (PR reference and head redacted). They were
copied from there unedited, except for one redaction. Upstream changes:

- the fork's model-engine name and version, its scripting route and its fork-only skill names are redacted
  to `<model engine>`, `<engine scripting>` and `skills/<fork>-*.md` (upstream is public). Every row id, `claims:`
  pointer and ledger table cell the fixture asserts on is verbatim;
- each case's `docs/progress/TEST-PLAN.md` is left out, because the upstream prototype renders only the ledger
  half (#956, owner decision 2026-12-16);
- the BRD sits in `<case>/brd/`, because the repo ignores `analysis/`. The fixture copies it to
  `analysis/idea/knowledge-base/brd/`.

| Case | Source build | Files | What it exercises |
|---|---|---|---|
| `single-brd` | Booking lean A/B build (requirements-driven, 1 BRD, 20 use cases) | plan, `architecture/coverage-ledger.md`, BRD F001 | `Row NN` + plain `claims:` blocks; single-file ledger; 50 wildcard claims, 0 exact; hand rows naming `CR-02` with no "row" word |
| `per-brd-dirs` | booking-requests build (5 BRDs) | plan, `architecture/modules/*/coverage-ledger/F00n-*.md`, BRDs F001-F005 | claims between one-row tables, BRD-prefixed pointers, per-BRD ledger files, a few exact pointers |

Expected from the upstream prototype, asserted by `tests/wave2/test-plan-render.sh`. These match the fork's
field numbers.

**What the numbers mean (review of #962).** The "hand" Table 1 in `single-brd` and `per-brd-dirs` was itself produced
by each build's own throwaway generator from the same `claims:` (its header says "Generated from
architecture/build-plan.md claims"). So 50/50 and 72/72 show that this prototype agrees with those generators, not
that it reproduces a ledger a person wrote. The compare also measures recall only: it does not count pairs that the
prototype generates and the hand table lacks.

- `single-brd`: compare 50 of 50 hand (pointer, row) pairs; on the rendered copy the engine reports UNCLAIMED 0
  (579 claimed, 0 by an exact pointer).
- `per-brd-dirs`: 8 + 23 + 18 + 8 + 15 = 72 of 72 pairs over 5 files; the engine reports UNCLAIMED 0 in each.
- A third field case, a 6-module migration whose plan has no `claims:`, read "not comparable". It is **not committed**,
  because its capture may carry client names. The fixture checks the same shape synthetically: the `single-brd` plan
  with its `claims:` removed.

Redaction: identifiers redacted to an invented domain (2026-12-21); structure and counts are the original capture's.
