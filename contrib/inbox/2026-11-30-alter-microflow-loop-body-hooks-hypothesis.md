# Inside a loop body, `alter microflow` splices plain activities only; a decision, loop or return needs `replace body of`

**From:** company field runs (anonymised), via a company brain
**Date:** 2026-11-30
**Kind:** learning
**Field evidence:** a plan-phase field run (mxcli v0.33.1, Mendix 10.24, 2026-11-23) read the restriction in `mxcli syntax microflow alter`; mxcli's own `write-microflows/reference/pitfalls.md` §11 documents it. Not exercised in a build.
**Proposed target:** `skills/learned-mdl-preflight.md` → STOP row 21 (:41, the clause "`alter microflow` (v0.25+; inside loop bodies and `replace body of` v0.29+, ako/mxcli#1693)").

---

## Status after review

Was a hypothesis; now confirmed upstream. mxcli `write-microflows/reference/pitfalls.md` §11: in a
loop body only plain activities splice; a decision, loop or return is refused and the way is
`replace body of`. Row 21 today says only "inside loop bodies … v0.29+", which reads as "anything
can be inserted there".

## What changes

```diff
-and `alter microflow` (v0.25+; inside loop bodies and `replace body of` v0.29+, ako/mxcli#1693).
+and `alter microflow` (v0.25+; inside loop bodies and `replace body of` v0.29+, ako/mxcli#1693;
+inside a loop body only plain activities splice — a decision, loop or return is refused and needs
+`replace body of`, which rebuilds the whole body with new IDs (mxcli pitfalls.md §11). To add a
+type check to an existing loop, put it in a called sub-microflow that returns early for other
+types, and hook it into each loop as one `insert after` call).
```

**To retest on landing (optional, cheap):** on a scratch copy, one microflow with a `loop` and one
activity in the body; `insert after <activity>` with a `call microflow` (expect pass + exec), then
the same with an `if … end if` (expect a refusal naming `REPLACE BODY OF`). Record both outputs
and the mxcli version, so the row can carry a "seen on" version.

## Field evidence

App A, mxcli v0.33.1, Mendix 10.24, 2026-11-23, plan phase: a new item type needed handling
inside several existing per-item loops. The agent read the restriction in
`mxcli syntax microflow alter` and planned each hook as one `INSERT AFTER` call to a
sub-microflow holding the type check, so the rest of each flow keeps its IDs. No exec output
exists for this run.

## The bad output it prevents

A `replace body of` used to add one decision, which rebuilds every activity in a hot loop and turns
a one-line change into a whole-body diff a reviewer cannot read.
